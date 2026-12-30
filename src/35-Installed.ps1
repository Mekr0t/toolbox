# =============================================================================
#  Toolbox :: installed-app detection
# =============================================================================
# One pass over Add/Remove Programs, then every catalog app is matched against
# it. An app can override the match with a "detect" block:
#
#   "detect": { "name": "^Node" }                    regex over the ARP name
#   "detect": { "command": "wt" }                    anything on PATH
#   "detect": { "path": "%ProgramFiles%/Foo/foo.exe" }
#   "detect": { "appx": "Microsoft.WindowsTerminal" } MSIX/Store, absent from ARP
#
# Without one, the app's own name is matched as a WHOLE WORD, so "Git" does not
# report itself installed because "GitHub Desktop" is present.

function Get-InstalledIndex {
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $found = New-Object Collections.ArrayList
    # Anybody can write a value of any length to HKCU, and these are searched by
    # pattern and shown.
    $short = { param($Value) $text = '' + $Value; $text.Substring(0, [Math]::Min($text.Length, 256)) }
    foreach ($key in $keys) {
        foreach ($entry in (Get-ItemProperty -Path $key -ErrorAction SilentlyContinue)) {
            if (-not $entry.DisplayName) { continue }
            if ($entry.SystemComponent -eq 1) { continue }   # updates, redists, plumbing
            [void]$found.Add([pscustomobject]@{
                Name    = (& $short $entry.DisplayName)
                Version = (& $short $entry.DisplayVersion)
                Icon    = ('' + $entry.DisplayIcon)     # raw and untrusted
            })
        }
    }
    , $found
}

function Get-AppxIndex {
    <#  One call for the whole Appx list. Querying per package costs ~150 ms
        each, which the debloat entries turn into seconds. Nothing at all when the
        list cannot be read: that is not an empty list. #>
    try { , @(Get-AppxPackage -ErrorAction Stop) }
    catch { Write-Log "The list of Store apps could not be read: $($_.Exception.Message)" 'warn' }
}

function Test-AppInstalled {
    <#  -> Installed ($null when it cannot be told), Version and Icon: where an
        icon could be found, one source per line, best first. An -AppxIndex of
        $null is a list that could not be read, so it is not asked for again.
        Nothing is opened or checked here (the worker runs this too); the window
        does that before it reads a file. #>
    param([hashtable] $App, $Index, $AppxIndex)

    $detect = Get-ItemProp $App 'detect' $null

    $pattern = Get-ItemProp $detect 'name' $null
    if (-not $pattern) {
        $name = '' + (Get-ItemProp $App 'name' '')
        # Not \b: it needs a word character at the edge, and Notepad++ has none.
        if ($name) { $pattern = '(?<!\w)' + [regex]::Escape($name) + '(?!\w)' }
    }
    # Looked up first: it names the icon however else the app is found.
    $hit = if ($pattern) { $Index | Where-Object { $_.Name -match $pattern } | Select-Object -First 1 }
    # Too long for a path: not carried along. A line break would add a source.
    $listed = if ($hit -and $hit.Icon -and $hit.Icon.Length -le 1024) { 'file:' + ($hit.Icon -replace '[\r\n]', '') }

    $cmd = Get-ItemProp $detect 'command' $null
    $found = if ($cmd) { Get-Command $cmd -ErrorAction SilentlyContinue | Select-Object -First 1 }
    if ($found) {
        $own = if ($found.CommandType -eq 'Application') { 'file:"' + $found.Path + '"' }
        return @{ Installed = $true; Version = ''; Icon = (@($own, $listed) -ne $null) -join "`n" }
    }

    $file = Get-ItemProp $detect 'path' $null
    if ($file) {
        $file = [Environment]::ExpandEnvironmentVariables($file)
        if (Test-Path $file -ErrorAction SilentlyContinue) {
            $own = 'file:"' + $file + '"'
            return @{ Installed = $true; Version = ''; Icon = (@($own, $listed) -ne $null) -join "`n" }
        }
    }

    # Only pay for the Appx list when an entry actually asks for it, and only once.
    $appx = Get-ItemProp $detect 'appx' $null
    if ($appx) {
        if (-not $PSBoundParameters.ContainsKey('AppxIndex')) { $AppxIndex = Get-AppxIndex }
        $pkg = $AppxIndex | Where-Object { $_.Name -like $appx } | Select-Object -First 1
        if ($pkg) {
            $own = if ($pkg.InstallLocation) { 'appx:' + $pkg.InstallLocation }
            return @{ Installed = $true; Version = ('' + $pkg.Version); Icon = (@($own, $listed) -ne $null) -join "`n" }
        }
    }

    if ($hit) { return @{ Installed = $true; Version = $hit.Version; Icon = '' + $listed } }
    # Without the list a Store app may be there all the same.
    $absent = $false
    if ($appx -and $null -eq $AppxIndex) { $absent = $null }
    @{ Installed = $absent; Version = ''; Icon = '' }
}

function Get-DetectedState {
    <#  Installed or not, one value per app. $null when it cannot be told.
        Versions of installed apps are put into -Versions by app id. #>
    param([object[]] $Apps, [hashtable] $Versions)
    $index = Get-InstalledIndex
    $appx = $null
    if ($Apps | Where-Object { Get-ItemProp (Get-ItemProp $_ 'detect' $null) 'appx' $null }) { $appx = Get-AppxIndex }
    , @(foreach ($app in $Apps) {
        $state = Test-AppInstalled -App $app -Index $index -AppxIndex $appx
        if ($null -ne $Versions -and $state.Installed) { $Versions[[string]$app.id] = [string]$state.Version }
        $state.Installed
    })
}

function Test-RestartPending {
    # Windows' own markers, read only. PendingFileRenameOperations is too noisy.
    param([string[]] $Keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'))
    foreach ($key in $Keys) {
        if (Test-Path -LiteralPath $key -ErrorAction SilentlyContinue) { return $true }
    }
    $false
}

function Update-InstalledState {
    <#  Annotates every app in the manifest with 'installed', 'installedVersion'
        and, where one is known, 'iconSource'. Returns a small summary for the caller to log. #>
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $index = Get-InstalledIndex
    $apps  = @($Toolbox.Manifest.apps)
    $count = 0

    $appxIndex = $null
    if (@($apps | Where-Object { Get-ItemProp (Get-ItemProp $_ 'detect' $null) 'appx' $null }).Count) {
        $appxIndex = Get-AppxIndex
    }

    foreach ($app in $apps) {
        $state = Test-AppInstalled -App $app -Index $index -AppxIndex $appxIndex
        $app['installed']        = $state.Installed
        $app['installedVersion'] = $state.Version
        if ($state.Icon) { $app['iconSource'] = $state.Icon } else { $app.Remove('iconSource') }
        if ($state.Installed) { $count++ }
    }

    $watch.Stop()
    @{ Installed = $count; Total = $apps.Count; Ms = $watch.ElapsedMilliseconds; Entries = @($index).Count }
}
