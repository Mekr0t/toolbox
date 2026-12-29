# Loaded by smoke-test.ps1 after release-tests.ps1, whose helpers it uses. A
# small web server on 127.0.0.1 with a release built for the test, which can be
# switched off or made to misbehave. Nothing is shown, installed or elevated;
# the folder permissions, which need elevation, are recorded instead of set.

$CheckGroup = 'offline'
if ($CheckGroup -notin $Group) { return }

function Start-OfflineSite {
    <#  Mode: ok, drop (no answer), error (500), missing (404), slow, or stall and
        cut after the first bytes. Bad holds
        served paths with another content, Broken paths that answer 500. #>
    param([string] $Folder)
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $options = [hashtable]::Synchronized(@{ Mode = 'ok'; Bad = @{}; Broken = @{}; Delay = 0
        Asked = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList)) })
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($listener, $folder, $options)
        while ($true) {
            try { $client = $listener.AcceptTcpClient() } catch { return }
            try {
                $stream = $client.GetStream()
                $stream.ReadTimeout = 5000
                $reader = New-Object IO.StreamReader($stream)
                $request = $reader.ReadLine()
                while ($reader.ReadLine()) { }
                $rel = $request.Split(' ')[1].Split('?')[0].Trim('/')
                [void]$options.Asked.Add($rel)
                if ($options.Mode -eq 'drop') { continue }
                if ($options.Mode -eq 'slow') { Start-Sleep -Seconds $options.Delay }
                $status = '200 OK'
                $file = [IO.Path]::Combine($folder, $rel.Replace('/', '\'))
                $body = if ($options.Bad[$rel]) { [Text.Encoding]::UTF8.GetBytes($options.Bad[$rel]) } elseif ([IO.File]::Exists($file)) { [IO.File]::ReadAllBytes($file) }
                if ($options.Mode -eq 'error' -or $options.Broken[$rel]) { $status = '500 Broken'; $body = [byte[]]@(120) }
                elseif ($options.Mode -eq 'missing' -or -not $body) { $status = '404 Not Found'; $body = [byte[]]@(120) }
                $head = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 $status`r`nContent-Type: text/plain; charset=utf-8`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n")
                $stream.Write($head, 0, $head.Length)
                if ($options.Mode -in 'stall', 'cut') { $stream.Write($body, 0, 3); $stream.Flush(); if ($options.Mode -eq 'stall') { Start-Sleep -Seconds $options.Delay }; continue }
                $stream.Write($body, 0, $body.Length)
            } catch { } finally { $client.Close() }
        }
    }).AddArgument($listener).AddArgument($Folder).AddArgument($options)
    [void]$ps.BeginInvoke()
    @{ Url = "http://127.0.0.1:$($listener.LocalEndpoint.Port)"; Listener = $listener; Shell = $ps; Options = $options }
}

function Set-Site {
    # Back to normal, then what the check wants.
    param([string] $Mode = 'ok', [hashtable] $Bad = @{}, [hashtable] $Broken = @{})
    $o = $site.Options
    $o.Mode = $Mode; $o.Bad = $Bad; $o.Broken = $Broken; $o.Delay = 0; $o.Asked.Clear()
}

. (Get-PreflightCode 'New-ToolboxAcl', 'Test-ToolboxAcl', 'Assert-NotReparsePoint', 'Test-ToolboxFile')
$locked = New-Object Collections.ArrayList
function Test-FolderProtected { param($Path) $true }
function Set-FolderAcl { param($Path, $Acl) }
function Reset-FileAcl { param($Path) if ($null -ne $locked) { [void]$locked.Add($Path) } }

$script:work = Join-Path $testDir 'offline'
$script:web = Join-Path $work 'web'
New-Item -ItemType Directory -Path (Join-Path $web 'r') -Force | Out-Null
$script:site = Start-OfflineSite $web

function New-OfflineSandbox {
    # What a started release has in $Toolbox, with a data folder of its own.
    param([switch] $Saved)
    Set-Site
    $copy = New-Sandbox
    $Toolbox = $copy
    $copy = Get-BuiltState (Join-Path $web 'r\9.9.9\toolbox.ps1') $site.Url
    $copy.Version = '9.9.9'
    $copy.WebError = ''
    $copy.Offline = $null
    $copy.Remove('NoCatalog')
    if ($Saved) { Set-Site; $Toolbox = $copy; [void](Save-OfflineCopy); Set-Site }
    $copy
}

function Get-SavedFolder { Join-Path $Toolbox.DataDir "offline\$($Toolbox.SelfHash.Substring(0, 16))" }
function Set-SavedText { param([string] $Name, [string] $Text) [IO.File]::WriteAllText((Get-OfflinePath $Name), $Text) }

function Invoke-SavedCopy {
    # The saved script as a user starts it, with a data folder of its own.
    param([hashtable] $Vars, [string] $File = (Join-Path $Toolbox.DataDir 'offline\toolbox.ps1'))
    $saved = @(Get-ChildItem Env:TOOLBOX_*)
    $data = $env:ProgramData
    try {
        foreach ($item in $saved) { Remove-Item -LiteralPath "Env:$($item.Name)" }
        $env:ProgramData = Split-Path -Parent $Toolbox.DataDir
        foreach ($name in $Vars.Keys) { Set-Item "env:$name" $Vars[$name] }
        $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $File 2>&1 | Out-String
        [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
    } finally {
        $env:ProgramData = $data
        Get-ChildItem Env:TOOLBOX_* | Remove-Item
        foreach ($item in $saved) { Set-Item -LiteralPath "Env:$($item.Name)" -Value $item.Value }
    }
}

try {
Build-TestRelease -Out (Join-Path $web 'r\9.9.9') -Version '9.9.9' -Url $site.Url

# --- the copy ----------------------------------------------------------------

Check 'offline: the copy is complete, checked, and fetched only once' {
    $Toolbox = New-OfflineSandbox
    if (-not (Save-OfflineCopy)) { throw 'nothing was saved' }
    $all = @($Toolbox.Files.Keys) + 'toolbox.ps1'
    foreach ($name in $all) { if (-not (Get-OfflineText $name)) { throw "$name is not there" } }
    if ($site.Options.Asked.Count -ne $all.Count) { throw "asked $($site.Options.Asked.Count) times" }
    foreach ($name in $all) { if ($locked -notcontains (Get-OfflinePath $name)) { throw "$name was not locked" } }
    $mark = [IO.File]::ReadAllText((Get-OfflinePath 'saved.json'))
    if (($mark | ConvertFrom-Json).release -ne '9.9.9' -or (Get-OfflineDate).Date -ne [DateTime]::Today) { throw $mark }
    Set-Site
    if ((Save-OfflineCopy) -or $site.Options.Asked.Count) { throw 'a complete copy was fetched again' }
    [IO.File]::ReadAllText((Get-OfflinePath 'saved.json')) -ceq $mark -and
    [IO.File]::Exists((Join-Path $Toolbox.DataDir 'offline\toolbox.ps1'))
}

Check 'offline: an unfinished copy keeps the old one, and the next start finishes it' {
    $Toolbox = New-OfflineSandbox
    $root = Join-Path $Toolbox.DataDir 'offline'
    $old = Join-Path $root '0123456789abcdef'
    New-Item -ItemType Directory -Path $old | Out-Null
    foreach ($file in "$old\manifest.json", "$root\toolbox.ps1") { [IO.File]::WriteAllText($file, 'old') }
    # The last payload does not come.
    $last = @($Toolbox.Files.Keys | Sort-Object)[-1]
    Set-Site -Broken @{ "r/9.9.9/$last" = $true }
    Assert-Fails { Save-OfflineCopy } '500'
    if ([IO.File]::Exists((Get-OfflinePath 'saved.json'))) { throw 'marked as complete' }
    if ([IO.File]::ReadAllText("$root\toolbox.ps1") -ne 'old' -or -not (Test-Path "$old\manifest.json")) { throw 'the old copy was touched' }
    if ($Toolbox.WebError) { throw 'saving the copy is not the connection of the window' }
    Set-Site
    [void](Save-OfflineCopy)
    $asked = @($site.Options.Asked)
    ($asked -join ' ') -eq "r/9.9.9/$last r/9.9.9/toolbox.ps1" -and -not (Test-Path $old) -and [bool](Get-OfflineText 'toolbox.ps1') -and
    [IO.File]::Exists((Get-OfflinePath 'saved.json'))
}

Check 'offline: a damaged file is not used and is fetched again, alone' {
    $Toolbox = New-OfflineSandbox -Saved
    foreach ($text in '', 'x', ([IO.File]::ReadAllText((Get-OfflinePath 'payloads/clean-temp.ps1')) + '#')) {
        Set-SavedText 'payloads/clean-temp.ps1' $text
        if (Get-OfflineText 'payloads/clean-temp.ps1') { throw 'it is used' }
        $site.Options.Asked.Clear()
        if (-not (Save-OfflineCopy)) { throw 'not repaired' }
        if (($site.Options.Asked -join ' ') -ne 'r/9.9.9/payloads/clean-temp.ps1') { throw "$($site.Options.Asked)" }
        if (-not (Get-OfflineText 'payloads/clean-temp.ps1')) { throw 'still damaged' }
    }
    [IO.File]::Exists((Get-OfflinePath 'saved.json'))
}

Check 'offline: a wrong file from the server is never saved' {
    $Toolbox = New-OfflineSandbox
    foreach ($name in 'manifest.json', 'payloads/clean-temp.ps1', 'toolbox.ps1') {
        Set-Site -Bad @{ "r/9.9.9/$name" = '# other' }
        Assert-Fails { Save-OfflineCopy } 'hash mismatch'
        if ([IO.File]::Exists((Get-OfflinePath $name)) -or [IO.File]::Exists((Get-OfflinePath 'saved.json'))) { throw $name }
    }
    $true
}

Check 'offline: links are refused on the way in and out' {
    $outside = Join-Path $work 'outside'
    New-Item -ItemType Directory -Path $outside -Force | Out-Null
    foreach ($level in 'offline', 'key', 'payloads') {
        $Toolbox = New-OfflineSandbox
        $link = switch ($level) { 'offline' { Join-Path $Toolbox.DataDir 'offline' } 'key' { Get-SavedFolder } default { Join-Path (Get-SavedFolder) 'payloads' } }
        New-Item -ItemType Directory -Path (Split-Path -Parent $link) -Force | Out-Null
        New-Item -ItemType Junction -Path $link -Value $outside | Out-Null
        Assert-Fails { Save-OfflineCopy } 'link or junction'
        if (Get-ChildItem -LiteralPath $outside) { throw "$level : written through the link" }
        # Even the right file is not read through one.
        $name = if ($level -eq 'key') { 'manifest.json' } elseif ($level -eq 'offline') { 'toolbox.ps1' } else { 'payloads/clean-temp.ps1' }
        Copy-Item -LiteralPath (Join-Path $web "r\9.9.9\$name") -Destination $outside
        if (Get-OfflineText $name) { throw "$level : read through the link" }
        Get-ChildItem -LiteralPath $outside | Remove-Item
        [IO.Directory]::Delete($link)
    }
    # One in the place of another release goes, what it points to stays.
    $Toolbox = New-OfflineSandbox
    [IO.File]::WriteAllText((Join-Path $outside 'keep.txt'), 'x')
    New-Item -ItemType Directory -Path (Join-Path $Toolbox.DataDir 'offline') | Out-Null
    $link = Join-Path $Toolbox.DataDir 'offline\fedcba9876543210'
    New-Item -ItemType Junction -Path $link -Value $outside | Out-Null
    [void](Save-OfflineCopy)
    -not (Test-Path -LiteralPath $link) -and (Test-Path -LiteralPath (Join-Path $outside 'keep.txt'))
}

Check 'offline: a folder from before the lockdown is put aside, not used' {
    $Toolbox = New-OfflineSandbox
    $root = Join-Path $Toolbox.DataDir 'offline'
    New-Item -ItemType Directory -Path $root | Out-Null
    [IO.File]::WriteAllText("$root\toolbox.ps1", 'planted')
    $acls = New-Object Collections.ArrayList
    function Test-FolderProtected { param($Path) (Split-Path -Leaf $Path) -ne 'offline' }
    function Set-FolderAcl { param($Path, $Acl) if (Test-ToolboxAcl $Acl) { [void]$acls.Add((Split-Path -Leaf $Path)) } }
    [void](Save-OfflineCopy)
    $aside = @(Get-ChildItem -LiteralPath $Toolbox.DataDir -Directory -Filter 'offline.untrusted-*')
    if ($aside.Count -ne 1 -or [IO.File]::ReadAllText("$($aside[0].FullName)\toolbox.ps1") -ne 'planted') { throw 'the old folder is gone' }
    if (($acls -join ' ') -ne "offline $($Toolbox.SelfHash.Substring(0, 16)) payloads") { throw "$acls" }
    [bool](Get-OfflineText 'toolbox.ps1')
}

# --- using it ----------------------------------------------------------------

Check 'offline: the copy stands in when the server gives no answer or an error' {
    $Toolbox = New-OfflineSandbox -Saved
    foreach ($mode in 'drop', 'error', 'missing') {
        $Toolbox.WebError = ''; $Toolbox.Offline = $null
        Set-Site $mode
        foreach ($name in 'manifest.json', 'payloads/clean-temp.ps1', 'toolbox.ps1') { if (-not (Get-RemoteText $name)) { throw "$mode : $name" } }
        if (-not $Toolbox.WebError -or $Toolbox.Offline.Date.Date -ne [DateTime]::Today) { throw "$mode : not reported" }
        # Only the first file asked the server.
        if (@($site.Options.Asked | Where-Object { $_ -notlike '*manifest.json' }).Count) { throw "$mode : asked for $($site.Options.Asked)" }
    }
    # A check asks the server all the same, and clears it once it answers.
    Assert-Fails { Get-RemoteText 'manifest.json' -WebOnly } '404'
    Set-Site
    [void](Get-RemoteText 'manifest.json' -WebOnly)
    -not $Toolbox.WebError -and -not $Toolbox.Offline
}

Check 'offline: a silent server is waited for once, and not for a minute' {
    $Toolbox = New-OfflineSandbox -Saved
    Set-Site 'slow'
    $site.Options.Delay = 13
    $watch = [Diagnostics.Stopwatch]::StartNew()
    [void](Get-RemoteText 'manifest.json')
    $first = $watch.Elapsed.TotalSeconds
    foreach ($name in $Toolbox.Files.Keys) { [void](Get-RemoteText $name) }
    $rest = $watch.Elapsed.TotalSeconds - $first
    Set-Site
    Start-Sleep -Milliseconds 3500   # the server finishes its nap
    Write-Host ('        (first {0:n1} s, the other {1} files {2:n1} s)' -f $first, $Toolbox.Files.Count, $rest) -ForegroundColor DarkGray
    $first -lt 12 -and $rest -lt 5
}

Check 'offline: a download that breaks off or stalls falls back too' {
    $Toolbox = New-OfflineSandbox -Saved
    Set-Site 'cut'
    if (-not (Get-RemoteText 'manifest.json') -or -not $Toolbox.Offline -or $Toolbox.WebError -notmatch 'broke off|connection') { throw "cut: $($Toolbox.WebError)" }
    $Toolbox.WebError = ''; $Toolbox.Offline = $null
    Set-Site 'stall'
    $site.Options.Delay = 13
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $text = Get-RemoteText 'manifest.json'
    $seconds = $watch.Elapsed.TotalSeconds
    Start-Sleep -Milliseconds 3500
    Set-Site
    $text -and $Toolbox.Offline -and $seconds -lt 12
}

Check 'offline: a wrong answer never falls back to the copy' {
    $Toolbox = New-OfflineSandbox -Saved
    foreach ($name in 'manifest.json', 'payloads/clean-temp.ps1', 'toolbox.ps1') {
        Set-Site -Bad @{ "r/9.9.9/$name" = '# other' }
        Assert-Fails { Get-RemoteText $name } 'hash mismatch'
        if ($Toolbox.WebError -or $Toolbox.Offline) { throw 'taken for a missing connection' }
    }
    $true
}

Check 'offline: a damaged, foreign or absent copy leaves the error as it was' {
    $Toolbox = New-OfflineSandbox -Saved
    Set-Site 'error'
    Set-SavedText 'manifest.json' '{}'
    Assert-Fails { Get-RemoteText 'manifest.json' } '500'
    Assert-Fails { Get-RemoteText 'payloads/extra.ps1' } 'not part of this Toolbox build'
    Assert-Fails { Get-RemoteText 'payloads/../manifest.json' } 'not part of this Toolbox build'
    Assert-Fails { Get-RemoteText "$($site.Url)/r/9.9.9/payloads/clean-temp.ps1" } '500'
    # A folder base is itself a copy: a file missing there stays missing.
    $Toolbox.ContentBase = Join-Path $work 'nowhere'
    Assert-Fails { Get-RemoteText 'payloads/clean-temp.ps1' } '.'
    $Toolbox = New-OfflineSandbox
    Set-Site 'drop'
    Assert-Fails { Get-RemoteText 'manifest.json' } '.'
    $Toolbox.WebError -and -not $Toolbox.Offline
}

Check 'offline: the worker runs a payload from the copy, and not a wrong one' {
    function Start-InstallerGuard { }   # the real one writes to HKLM
    $probe = "Write-Log '  the probe ran' 'ok'`n"
    $live = Join-Path $web 'r\9.9.9\payloads\_probe.ps1'
    $run = {
        $Sync.LogQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        if (-not (Start-ToolboxPlan -Plan @(@{ Kind = 'script'; Item = @{ id = '_probe'; name = 'Probe'; run = 'payloads/_probe.ps1' } }))) { throw 'refused' }
        Wait-For { -not $Sync.Busy } 60
        $Sync.Shell.Dispose(); $Sync.Shell = $null
        $Sync.LogQueue.ToArray() -join "`n"
    }
    try {
        [IO.File]::WriteAllText($live, $probe)
        $Toolbox = New-OfflineSandbox
        $Toolbox.Files['payloads/_probe.ps1'] = Get-TextHash $probe
        [void](Save-OfflineCopy)
        Set-Site 'drop'
        $log = & $run
        if ($log -notmatch 'using the saved copy' -or $log -notmatch 'the probe ran' -or $Sync.Failed) { throw $log }
        if (-not $Toolbox.WebError) { throw 'the window does not learn about it' }
        Set-SavedText 'payloads/_probe.ps1' "Write-Log 'the probe ran, changed'"
        $log = & $run
        if ($log -match 'the probe ran' -or $Sync.Failed -ne 1) { throw $log }
        $Toolbox.WebError = ''
        Set-Site -Bad @{ 'r/9.9.9/payloads/_probe.ps1' = "Write-Log 'the probe ran, changed'" }
        Set-SavedText 'payloads/_probe.ps1' $probe
        $log = & $run
        $log -notmatch 'the probe ran' -and $log -match 'hash mismatch' -and $Sync.Failed -eq 1
    } finally { [IO.File]::Delete($live); Set-Site }
}

Check 'offline: the saved script starts by itself, in the console modes' {
    # DataDir is always ProgramData\Toolbox there.
    $Toolbox = New-OfflineSandbox
    $Toolbox.DataDir = Join-Path $Toolbox.DataDir 'Toolbox'
    New-Item -ItemType Directory -Path $Toolbox.DataDir | Out-Null
    [void](Save-OfflineCopy)
    if (-not (Test-ToolboxFile (Join-Path $Toolbox.DataDir 'offline\toolbox.ps1'))) { throw 'the relaunch would not know it' }
    Set-Site 'drop'
    $list = Invoke-SavedCopy @{ TOOLBOX_LIST = 'short' }
    if ($list.ExitCode -or $list.Output -notmatch 'Using the copy saved on \d{4}-\d\d-\d\d' -or $list.Output -notmatch 'PRESETS') { throw "$($list.ExitCode) $($list.Output)" }
    $dry = Invoke-SavedCopy @{ TOOLBOX_PRESET = 'minimal'; TOOLBOX_DRYRUN = '1'; TOOLBOX_REINSTALL = '1' }
    if ($dry.ExitCode -or $dry.Output -notmatch 'would install') { throw "$($dry.ExitCode) $($dry.Output)" }
    # With the server back it is the usual start, and a wrong answer stops it.
    Set-Site
    $web1 = Invoke-SavedCopy @{ TOOLBOX_LIST = 'short' }
    if ($web1.ExitCode -or $web1.Output -match 'Using the copy') { throw $web1.Output }
    Set-Site -Bad @{ 'r/9.9.9/manifest.json' = '{}' }
    $bad = Invoke-SavedCopy @{ TOOLBOX_LIST = 'short' }
    if ($bad.ExitCode -ne 1 -or $bad.Output -notmatch 'does not match this Toolbox build' -or $bad.Output -match 'PRESETS') { throw $bad.Output }
    # A changed copy is not used: exit 1, as without one.
    Set-Site 'drop'
    Set-SavedText 'manifest.json' '{}'
    $none = Invoke-SavedCopy @{ TOOLBOX_LIST = 'short' }
    $none.ExitCode -eq 1 -and $none.Output -match 'Toolbox failed' -and $none.Output -notmatch 'PRESETS'
}

# --- the window --------------------------------------------------------------

$net = @{ on = $true }
function Test-NetworkThere { $net.on }
function Get-PlanEnvironment { @{ Admin = $true; FreeBytes = 412GB; Drive = 'C:'; Online = $net.on; Winget = $null } }

function Step-Net {
    # The heartbeat, five seconds later.
    $Ui.NetAt = $null
    Step-Connection
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    Step-Connection
}

function New-OfflineWindow {
    # As Show-Toolbox starts it, not shown.
    $net.on = $true
    try { $Toolbox.Manifest = Get-ToolboxManifest 6>$null } catch { Set-NoCatalog $_ 6>$null }
    New-TestWindow
}

function Assert-Banner {
    param([string] $Pattern)
    $shown = $Ui.OfflineBox.Visibility -eq 'Visible'
    $text = [Windows.Automation.AutomationProperties]::GetName($Ui.OfflineText)
    if ($shown -ne [bool]$Pattern -or ($shown -and $text -notmatch $Pattern)) { throw "banner $shown '$text', wanted '$Pattern'" }
    $foot = if ($Pattern) { 'Catalog unavailable' } else { 'Catalog connected' }
    if ($Ui.FootCatalogText.Text -ne $foot) { throw "sidebar: $($Ui.FootCatalogText.Text)" }
    if ($Pattern -and ($Ui.CatalogResult.Visibility -ne 'Visible' -or $Ui.CatalogResult.Text -match '^Connected')) { throw "settings: $($Ui.CatalogResult.Text)" }
}

Check 'offline: the banner comes and goes with the connection, on every page' {
    $Toolbox = New-OfflineSandbox -Saved
    $window = New-OfflineWindow
    Step-Net
    Assert-Banner ''
    $net.on = $false
    Step-Connection
    Assert-Banner ''   # five seconds have not passed
    Step-Net
    Assert-Banner '^You are offline\. Tweaks work, installs wait'
    foreach ($page in $PageNames) { Show-Page $page; Assert-Banner '^You are offline' }
    if ($Ui.CatalogResult.Text -ne 'You are offline.') { throw $Ui.CatalogResult.Text }
    # The network is back but the server is not; "Try again" finds it.
    Set-Site 'drop'
    $net.on = $true
    Step-Net
    Assert-Banner '^127\.0\.0\.1:\d+ does not respond\. The catalog is loaded already'
    $Ui.CheckTries = 0
    $site.Options.Asked.Clear()
    Step-Net
    if ($site.Options.Asked.Count) { throw 'the server is asked without a reason' }
    Set-Site
    Invoke-Click $Ui.BtnOfflineRetry
    if ($Ui.BtnOfflineRetry.IsEnabled) { throw 'the button can be pressed twice' }
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    Assert-Banner ''
    # A run that finds the server gone tells the window too.
    $Toolbox.WebError = 'gone'
    Step-Connection
    Assert-Banner 'does not respond'
    $true
}

Check 'offline: a catalog from the copy says so with its date, in both languages' {
    $Toolbox = New-OfflineSandbox -Saved
    Set-SavedText 'saved.json' '{ "saved": "2026-12-27T10:00:00.0000000Z" }'
    Set-Site 'drop'
    $window = New-OfflineWindow
    if ($Toolbox.NoCatalog -or -not $Rows['apps'].Count) { throw 'the copy was not used' }
    Assert-Banner 'does not respond\. The catalog is a saved copy from 27 Dec 2026, you can go on'
    $net.on = $false
    Step-Net
    Assert-Banner '^You are offline\. The catalog is a saved copy from 27 Dec 2026\. Tweaks work'
    Set-WindowLanguage 'sk'
    $text = [Windows.Automation.AutomationProperties]::GetName($Ui.OfflineText)
    if ($text -notmatch '^Si offline\. .* 27\. 12\. 2026\. ') { throw $text }
    Set-WindowLanguage 'en'
    # Back online: checked by itself, and the copy is not needed any more.
    Set-Site
    $net.on = $true
    Step-Net
    Assert-Banner ''
    -not $Toolbox.Offline
}

Check 'offline: a wrong catalog on the server is named, not called offline' {
    $Toolbox = New-OfflineSandbox -Saved
    $window = New-OfflineWindow
    Set-Site -Bad @{ 'r/9.9.9/manifest.json' = '{}' }
    Invoke-Click $Ui.BtnCheckCatalog
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    Assert-Banner '^The catalog on the server does not match this Toolbox build\. It was not used'
    $Ui.CatalogResult.Text -eq 'The catalog on the server does not match this Toolbox build.'
}

Check 'offline: queries wait for the network, and the plan agrees with the banner' {
    $Toolbox = New-OfflineSandbox -Saved
    $window = New-OfflineWindow
    $asked = New-Object Collections.ArrayList
    function Start-UpdateQuery {
        param($Path, $Arguments)
        [void]$asked.Add([string]$Arguments)
        $shell = [powershell]::Create().AddScript('')
        @{ State = @{ Stop = $false; Text = ''; Error = '' }; Shell = $shell; Handle = $shell.BeginInvoke() }
    }
    $net.on = $false
    Step-Net
    $Ui.QueryDue = $true
    Show-Page 'updates'
    Step-UpdateQuery
    Open-Detail 'brave'
    Step-VersionQuery
    if ($asked.Count) { throw 'asked while offline' }
    if ($Ui.AppsEmpty.Text -ne 'Updates are checked once you are online') { throw $Ui.AppsEmpty.Text }

    $Ui.PlanEnv = @{ Online = $true; At = [DateTime]::UtcNow.AddYears(1) }   # as if just looked
    Add-GuiSteps (New-ActionSteps 'install' @($Toolbox.Manifest.apps)[0])
    Show-Page 'plan'
    $net.on = $true; Step-Net
    if (Get-PlanBlock) { throw "blocked: $(Get-PlanBlock)" }
    $net.on = $false; Step-Net
    if ((Get-PlanBlock) -ne 'offline' -or $Ui.BtnPlanRun.IsEnabled) { throw 'the plan would start' }
    $net.on = $true; Step-Net
    if (Get-PlanBlock) { throw 'the plan stays blocked' }
    # The other way: the plan looked first.
    $net.on = $false
    [void](Update-PlanEnvironment -Force)
    Step-Connection
    Assert-Banner '^You are offline'
    $net.on = $true; Step-Net

    Close-Detail
    $asked.Clear()
    Step-UpdateQuery
    # A check that failed on the way out is made again; one in progress is stopped without an error line.
    if ($asked.Count -ne 1) { throw 'not asked once the network is back' }
    $net.on = $false; Step-Net
    if ($Ui.Query -or -not $Ui.QueryDue) { throw 'the query goes on offline' }
    Clear-StoppedQueries
    $Ui.QueryDue = $false; $Ui.UpdateFailed = $true
    $net.on = $true; Step-Net
    $Ui.QueryDue -and (Get-LogText) -notmatch 'Update check failed'
}

Check 'offline: the window saves the copy by itself, quietly' {
    $Toolbox = New-OfflineSandbox
    Set-Site
    $window = New-OfflineWindow
    $wait = { Step-OfflineCopy; Wait-For { Step-OfflineCopy; -not $Ui.Copy } 60 }
    $Ui.CopyDue = $true
    & $wait
    if (-not (Get-OfflineText 'toolbox.ps1') -or (Get-LogText) -notmatch 'Saved a copy of Toolbox 9\.9\.9') { throw (Get-LogText) }
    Clear-Log
    $Ui.CopyDue = $true
    & $wait
    if ((Get-LogText).Trim()) { throw "a complete copy is worth no line: $(Get-LogText)" }
    # A failure is one dim line, and a good check makes it due again.
    $Toolbox = New-OfflineSandbox
    $window = New-OfflineWindow
    Set-Site -Broken @{ 'r/9.9.9/toolbox.ps1' = $true }
    $Ui.CopyDue = $true
    & $wait
    if ((Get-LogText) -notmatch 'No copy for use without internet was saved') { throw (Get-LogText) }
    Step-Connection
    Assert-Banner ''
    Set-Site
    Start-CatalogCheck
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    if (-not $Ui.CopyDue) { throw 'not due again' }
    foreach ($case in 'dry', 'folder', 'src') {
        $Toolbox = New-OfflineSandbox
        switch ($case) { 'dry' { $Toolbox.DryRun = $true } 'folder' { $Toolbox.ContentBase = $web } 'src' { $Toolbox.SelfHash = $null } }
        if (Test-CopyWanted) { throw $case }
    }
    $true
}

Check 'offline: without a catalog the window opens, and the catalog can come later' {
    $Toolbox = New-OfflineSandbox
    Set-Site 'drop'
    [IO.File]::WriteAllText($Toolbox.SettingsFile, '{ "start": "tweaks" }')
    $window = New-OfflineWindow
    if (-not $Toolbox.NoCatalog -or $Ui.NoCatalogBox.Visibility -ne 'Visible' -or $Ui.Tabs.Visibility -eq 'Visible' -or $Ui.BarBox.Visibility -eq 'Visible') { throw 'no page' }
    if ($Ui.NoCatalogText.Text -notmatch '^127\.0\.0\.1:\d+ does not respond and this PC has no saved copy') { throw $Ui.NoCatalogText.Text }
    foreach ($page in $NavPages) {
        if ($Ui[(Get-NavName $page)].IsEnabled -ne ($page -in 'home', 'history', 'backups', 'settings')) { throw "sidebar: $page" }
    }
    # The heartbeat and every page do without it.
    Select-ComboTag $Ui.SetLanguage 'sk'
    if ($TextState.Language -ne 'en') { throw 'there is no Slovak without the catalog' }
    [void](Sync-InstalledMarkers)
    Sync-GuiPlan
    foreach ($page in 'history', 'backups', 'settings', 'run', 'plan', 'updates', 'scripts', 'apps') {
        if ($page -in 'history', 'backups') { Show-LoadedPage $page } else { Show-Page $page }
        $plain = $page -in 'history', 'backups', 'settings', 'run'
        if (($Ui.NoCatalogBox.Visibility -eq 'Visible') -eq $plain -or ($Ui.OfflineBox.Visibility -eq 'Visible') -ne $plain) { throw "page $page" }
        Step-Connection; Step-UpdateQuery; Step-TweakQuery; Step-VersionQuery; Step-PlanCheck; Step-LocalIcons; Step-OfflineCopy
    }
    Start-GuiPlan -Parameters @{ Retry = @{ Id = 'x' } }
    if ($Ui.Running -or (Get-LogText) -notmatch 'A retry needs the catalog') { throw 'a retry would fail every step' }
    Invoke-Click $Ui.BtnCatalogLog
    if ($Ui.LogPanel.Visibility -ne 'Visible') { throw 'the log' }
    Invoke-Click $Ui.BtnCatalogLog

    Invoke-Click $Ui.BtnCatalogRetry
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    if (-not $Toolbox.NoCatalog) { throw 'it cannot be there yet' }
    Set-Site
    Invoke-Click $Ui.BtnCatalogRetry
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    if ($Toolbox.NoCatalog -or $Ui.NoCatalogBox.Visibility -eq 'Visible' -or $Ui.Tabs.Visibility -ne 'Visible') { throw 'the catalog did not open' }
    foreach ($kind in 'apps', 'tweaks', 'scripts') { if (@($Rows[$kind]).Count -ne @($Toolbox.Manifest[$kind]).Count) { throw "rows of $kind" } }
    if ((Get-CurrentPage) -ne 'tweaks' -or $TextState.Language -ne 'sk' -or $Ui.CategoryBox.Items.Count -lt 5) { throw 'start page, language or categories' }
    if (@($NavPages | Where-Object { -not $Ui[(Get-NavName $_)].IsEnabled }).Count) { throw 'the sidebar stays locked' }
    $Ui.QueryDue -and $Ui.TweaksDue -and $Ui.CopyDue -and $Ui.NeedsScan -and $Ui.OfflineBox.Visibility -ne 'Visible' -and $Ui.BarBox.Visibility -eq 'Visible'
}

Check 'offline: a catalog that arrives does not pull anybody off another page' {
    $Toolbox = New-OfflineSandbox
    Set-Site 'drop'
    $window = New-OfflineWindow
    $net.on = $false
    Step-Net
    if ($Ui.NoCatalogText.Text -notmatch '^You are offline and this PC') { throw $Ui.NoCatalogText.Text }
    Show-LoadedPage 'history'
    Set-Site
    $net.on = $true
    Start-CatalogCheck
    $Ui.Running = $true   # not during a run either
    Start-Sleep -Milliseconds 1500
    Step-CatalogCheck
    if (-not $Toolbox.NoCatalog) { throw 'the lists changed under a run' }
    $Ui.Running = $false
    Step-Net
    -not $Toolbox.NoCatalog -and (Get-CurrentPage) -eq 'history' -and $Ui.NavApps.IsEnabled
}

Check 'offline: a wrong catalog at the start is named, with a good copy too' {
    foreach ($saved in $false, $true) {
        $Toolbox = New-OfflineSandbox -Saved:$saved
        Set-Site -Bad @{ 'r/9.9.9/manifest.json' = '{}' }
        $window = New-OfflineWindow
        if (-not $Toolbox.NoCatalog -or $Ui.NoCatalogText.Text -notmatch 'does not match this Toolbox build, so it was not used') { throw $Ui.NoCatalogText.Text }
        Show-Page 'settings'
        Assert-Banner '^The catalog on the server does not match this Toolbox build\. The catalog could not be loaded'
    }
    $true
}

Check 'offline: how long the start takes with a dead server' {
    # Switched off, then silent. No window is shown, only built.
    $Toolbox = New-OfflineSandbox -Saved
    foreach ($mode in 'ok', 'drop') {
        $Toolbox.WebError = ''; $Toolbox.Offline = $null
        Set-Site $mode
        $watch = [Diagnostics.Stopwatch]::StartNew()
        $window = New-OfflineWindow
        Write-Host ("        ({0}: catalog and window built in {1:n1} s)" -f $mode, $watch.Elapsed.TotalSeconds) -ForegroundColor DarkGray
    }
    $closed = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $closed.Start(); $port = $closed.LocalEndpoint.Port; $closed.Stop()
    $Toolbox.WebError = ''; $Toolbox.Offline = $null
    $Toolbox.ContentBase = "http://127.0.0.1:$port"
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $window = New-OfflineWindow
    Write-Host ("        (port closed: {0:n1} s)" -f $watch.Elapsed.TotalSeconds) -ForegroundColor DarkGray
    [bool]$Toolbox.Offline -and $watch.Elapsed.TotalSeconds -lt 20
}

Check 'offline: banner and pages render uncut at both sizes, themes and languages' {
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { Join-Path $work 'shots' }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $script:bad = @()
    $take = {
        param([string[]] $Views, [string[]] $Languages, [string] $Name)
        foreach ($language in $Languages) {
            Set-WindowLanguage $language
            foreach ($size in @(960, 640), @(1280, 800)) {
                foreach ($view in $Views) {
                    Show-Page $view
                    if ($view -eq 'plan' -and -not $Ui.Plan) { Add-GuiSteps (New-ActionSteps 'install' @($Toolbox.Manifest.apps)[0, 1]) }
                    Update-Navigation -Width $size[0]
                    Save-WindowImage $window $size[0] $size[1] (Join-Path $Toolbox.DataDir 'probe.png')   # see window-tests.ps1
                    foreach ($theme in 'dark', 'light') {
                        Set-WindowTheme $theme
                        Save-WindowImage $window $size[0] $size[1] (Join-Path $shots ('offline-{0}-{1}-{2}-{3}-{4}x{5}.png' -f $Name, $view, $language, $theme, $size[0], $size[1]))
                        foreach ($problem in Find-LayoutProblems $window) { $script:bad += "$Name $view $language $($size[0]): $problem" }
                    }
                }
            }
        }
    }
    $Toolbox = New-OfflineSandbox -Saved
    $Toolbox.BaseUrl = 'https://tools.romansafranko.com'   # only shown from here on
    Set-SavedText 'saved.json' '{ "saved": "2026-12-27T10:00:00.0000000Z" }'
    Set-Site 'drop'
    $window = New-OfflineWindow
    $Ui.PlanEnv = @{ Admin = $true; FreeBytes = 412GB; Drive = 'C:'; Online = $true; At = [DateTime]::UtcNow.AddYears(1) }
    & $take @('apps', 'settings') @('en', 'sk') 'server'
    $net.on = $false; Step-Net
    & $take @('apps', 'updates', 'plan', 'history', 'backups') @('en', 'sk') 'net'
    $Ui.CheckResult = @{ Error = 'x does not match this Toolbox build' }; $Ui.Online = $true
    & $take @('tweaks', 'settings') @('en', 'sk') 'mismatch'

    $Toolbox = New-OfflineSandbox
    $Toolbox.BaseUrl = 'https://tools.romansafranko.com'
    $window = New-OfflineWindow
    & $take @('apps', 'history', 'settings') @('en') 'nocatalog'
    $Ui.CheckResult = @{ Error = 'x does not match this Toolbox build' }
    & $take @('apps') @('en') 'nocatalog-mismatch'
    if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
    $true
}
} finally {
    $site.Listener.Stop()
    $site.Shell.Dispose()
}
