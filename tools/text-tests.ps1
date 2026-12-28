# Settings, translations and icons. Part of smoke-test.ps1, group 'texts'.
# Everything here is plain ASCII: accents are built from [char] codes.

function Save-TextTestState {
    # Everything these checks change, so each one can put it back as it was.
    $settings = @{}
    foreach ($key in $Settings.Keys) { $settings[$key] = $Settings[$key] }
    @{ Settings = $settings; File = $Toolbox.SettingsFile; Language = $TextState.Language; Table = $TextState.Table }
}

function Restore-TextTestState {
    param($State)
    $Toolbox.SettingsFile = $State.File
    $Settings.Clear()
    foreach ($key in $State.Settings.Keys) { $Settings[$key] = $State.Settings[$key] }
    $TextState.Language = $State.Language
    $TextState.Table = $State.Table
}

function Get-DefaultSettings {
    $out = @{}
    foreach ($key in $SettingRules.Keys) { $out[$key] = $SettingRules[$key].Default }
    $out
}

function Assert-SettingsEqual {
    # Every setting must equal the value in $Expect, or its default when $Expect has no key for it.
    param([hashtable] $Expect)
    foreach ($key in $SettingRules.Keys) {
        $want = if ($Expect.ContainsKey($key)) { $Expect[$key] } else { $SettingRules[$key].Default }
        if ("$($Settings[$key])" -cne "$want") { throw "$key is '$($Settings[$key])', wanted '$want'" }
    }
}

function Write-SettingsText {
    # Puts $Text in a new settings file under the test folder and points SettingsFile at it.
    param([string] $Text)
    $path = Join-Path $testDir ('settings-' + [guid]::NewGuid().ToString('N') + '.json')
    [IO.File]::WriteAllText($path, $Text, (New-Object Text.UTF8Encoding($false)))
    $Toolbox.SettingsFile = $path
    $path
}

function New-BuildCopy {
    # A copy of the project with one extra file in catalog\ (text, or raw bytes for an icon). -> the folder
    param([string] $File, [string] $Json, [byte[]] $Bytes)
    $copy = Join-Path $testDir ('build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $copy 'tools') -Force | Out-Null
    foreach ($item in 'build.ps1', 'src', 'catalog', 'payloads') { Copy-Item (Join-Path $root $item) $copy -Recurse }
    Copy-Item (Join-Path $root 'tools\release-lib.ps1') (Join-Path $copy 'tools')
    Copy-Item (Join-Path $root 'toolbox.config.example.json') (Join-Path $copy 'toolbox.config.json')
    $target = Join-Path $copy "catalog\$File"
    if ($null -ne $Bytes) { [IO.File]::WriteAllBytes($target, $Bytes) }
    else { [IO.File]::WriteAllText($target, $Json, (New-Object Text.UTF8Encoding($false))) }
    $copy
}

function Invoke-BuildCopy {
    # Builds a copy of the project with one extra catalog file. -> the output and the exit code.
    param([string] $File, [string] $Json)
    $copy = New-BuildCopy $File $Json
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'   # the child writes to stderr
    try { $out = & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copy 'build.ps1') 2>&1 | Out-String }
    finally { $ErrorActionPreference = $saved }
    @($out, $LASTEXITCODE)
}

function Invoke-BuildCopies {
    # Several copies, at most two child builds at the same time. Each case has File and
    # Json or Bytes. -> a list, in the same order, of @(output, exit code).
    param([object[]] $Cases)
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $running = @()
    $done = @{}
    for ($index = 0; $index -lt @($Cases).Count; $index++) {
        while ($true) {
            $busy = @($running | Where-Object { -not $_.Proc.HasExited })
            if ($busy.Count -lt 2) { break }
            $busy[0].Proc.WaitForExit()
        }
        $case = $Cases[$index]
        $copy = New-BuildCopy $case.File $case.Json $case.Bytes
        $base = Join-Path $testDir ('build-out-' + [guid]::NewGuid().ToString('N'))
        $proc = Start-Process -FilePath $shell -NoNewWindow -PassThru `
            -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $copy 'build.ps1')) `
            -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err"
        [void]$proc.Handle   # without this ExitCode stays empty on PS 5.1
        $running += @{ Proc = $proc; Base = $base; Index = $index }
    }
    foreach ($job in $running) {
        $job.Proc.WaitForExit()
        $text = [IO.File]::ReadAllText("$($job.Base).out") + [IO.File]::ReadAllText("$($job.Base).err")
        $done[$job.Index] = @($text, $job.Proc.ExitCode)
    }
    @(0..(@($Cases).Count - 1) | ForEach-Object { , $done[$_] })
}

function Assert-StateIs {
    # Compares a state with the wanted one; $null means no state at all.
    param($Got, $Want, [string] $Label)
    if ("$Got" -cne "$Want") { throw "${Label}: got '$Got', wanted '$Want'" }
}

Check 'texts: the manifest carries the Slovak table' {
    $Toolbox.Manifest.texts.sk -is [hashtable] -and @($Toolbox.Manifest.texts.sk['app|apps']).Count -eq 3
}

Check 'texts: every catalog entry has its Slovak description, and every tweak and script a name' {
    $missing = @()
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($item in @($Toolbox.Manifest[$kind])) {
            $block = $item['sk']
            if ($block -isnot [hashtable] -or -not $block['description']) { $missing += "$kind/$($item['id'])" }
            if ($kind -ne 'apps' -and ($block -isnot [hashtable] -or -not $block['name'])) { $missing += "$kind/$($item['id']) name" }
        }
    }
    if ($missing) { throw "no Slovak text: $($missing -join ', ')" }
    $true
}

Check 'texts: Get-ItemText gives the Slovak text after sk and the English after en' {
    $state = Save-TextTestState
    try {
        # "Zobrazit pripony suborov" with its real accents
        $tweak = @($Toolbox.Manifest.tweaks | Where-Object { $_['id'] -eq 'show-file-extensions' })[0]
        $slovak = 'Zobrazi' + [char]0x0165 + ' pr' + [char]0x00ED + 'pony s' + [char]0x00FA + 'borov'
        Set-TextLanguage 'sk'
        if ((Get-ItemText $tweak 'name') -cne $slovak) { throw "sk name was '$(Get-ItemText $tweak 'name')'" }
        Set-TextLanguage 'en'
        if ((Get-ItemText $tweak 'name') -cne 'Show file extensions') { throw "en name was '$(Get-ItemText $tweak 'name')'" }

        foreach ($kind in 'apps', 'tweaks', 'scripts') {
            $fields = if ($kind -eq 'apps') { 'description' } else { 'name', 'description' }
            foreach ($item in @($Toolbox.Manifest[$kind])) {
                foreach ($field in $fields) {
                    Set-TextLanguage 'sk'
                    if ((Get-ItemText $item $field) -cne [string]$item['sk'][$field]) { throw "$kind/$($item['id']) ${field}: not the Slovak text" }
                    Set-TextLanguage 'en'
                    if ((Get-ItemText $item $field) -cne [string](Get-ItemProp $item $field '')) { throw "$kind/$($item['id']) ${field}: not the English text" }
                }
            }
        }
        Set-TextLanguage 'sk'
        if ((Get-ItemText @{ name = 'Plain'; sk = @{ description = 'x' } } 'name') -cne 'Plain' -or
            (Get-ItemText @{ name = 'Plain' } 'name') -cne 'Plain') { throw 'a missing translation did not fall back to English' }

        function Get-UICulture { [Globalization.CultureInfo]$culture }
        foreach ($case in @('sk-SK', 'sk'), @('cs-CZ', 'sk'), @('en-GB', 'en'), @('de-DE', 'en')) {
            $culture = $case[0]
            if ((Resolve-Language 'system') -cne $case[1]) { throw "Windows in $culture gave $(Resolve-Language 'system')" }
        }
    } finally { Restore-TextTestState $state }
    $true
}

Check 'texts: shipped sources and built files are plain ASCII' {
    $paths = @(Get-ChildItem (Join-Path $root 'src') -Filter *.ps1 | ForEach-Object { $_.FullName })
    $paths += Join-Path $dist 'manifest.json'
    $paths += Join-Path $dist 'toolbox.ps1'
    $strict = [Text.Encoding]::GetEncoding('us-ascii', [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
    $bad = @()
    foreach ($path in $paths) {
        try { [void]$strict.GetString([IO.File]::ReadAllBytes($path)) } catch { $bad += Split-Path $path -Leaf }
    }
    if ($bad) { throw "not plain ASCII: $($bad -join ', ')" }
    $true
}

Check 'texts: Get-Text returns unknown keys, formats arguments and uses translations' {
    $state = Save-TextTestState
    try {
        function Get-TextFromCaller { param([string] $Text) Get-Text 'Hello {0}' $Text }
        $TextState.Table = @{}
        if ((Get-Text 'Not a real key') -cne 'Not a real key') { throw 'an unknown key was not returned as it is' }
        if ((Get-Text 'Installed {0} of {1}' 3 10) -cne 'Installed 3 of 10') { throw 'arguments were not formatted' }
        if ((Get-Text '{0} selected' 0) -cne '0 selected') { throw 'a single 0 was not formatted' }
        if ((Get-TextFromCaller 'Eva') -cne 'Hello Eva') { throw 'a caller with its own $Text parameter broke Get-Text' }

        $TextState.Table = @{ 'Hello {0}' = ('Ahoj ' + [char]0x00E1 + ' {0}') }
        if ((Get-Text 'Hello {0}' 'Eva') -cne ('Ahoj ' + [char]0x00E1 + ' Eva')) { throw 'the translation was not used' }
        if ((Get-TextFromCaller 'Eva') -cne ('Ahoj ' + [char]0x00E1 + ' Eva')) { throw 'the translation was not used from a caller' }

        $TextState.Table = @{ 'Hello {0}' = 42 }
        if ((Get-Text 'Hello {0}' 'Eva') -cne 'Hello Eva') { throw 'a translation that is not a string was used' }
    } finally { Restore-TextTestState $state }
    $true
}

Check 'texts: Get-PluralText in Slovak and English, and the fallback' {
    $state = Save-TextTestState
    try {
        $one  = 'aplik' + [char]0x00E1 + 'cia'
        $few  = 'aplik' + [char]0x00E1 + 'cie'
        $many = 'aplik' + [char]0x00E1 + 'ci' + [char]0x00ED
        $slovak = @{ 0 = $many; 1 = $one; 2 = $few; 4 = $few; 5 = $many; 22 = $many }
        Set-TextLanguage 'sk'
        foreach ($count in 0, 1, 2, 4, 5, 22) {
            $got = Get-PluralText $count 'app' 'apps'
            if ($got -cne "$count $($slovak[$count])") { throw "sk: $count gave '$got'" }
        }
        Set-TextLanguage 'en'
        foreach ($count in 0, 1, 2, 4, 5, 22) {
            $word = if ($count -eq 1) { 'app' } else { 'apps' }
            $got = Get-PluralText $count 'app' 'apps'
            if ($got -cne "$count $word") { throw "en: $count gave '$got'" }
        }
        $TextState.Table = @{}
        if ((Get-PluralText 3 'zz' 'zzs') -cne '3 zzs') { throw 'a missing key did not fall back to English' }
        if ((Get-PluralText 1 'zz' 'zzs') -cne '1 zz') { throw 'a missing key did not fall back to English (one)' }
    } finally { Restore-TextTestState $state }
    $true
}

Check 'settings: a missing file gives the defaults' {
    $state = Save-TextTestState
    try {
        $Toolbox.SettingsFile = Join-Path $testDir ('missing-' + [guid]::NewGuid().ToString('N') + '.json')
        Read-Settings
        Assert-SettingsEqual @{}
    } finally { Restore-TextTestState $state }
    $true
}

Check 'settings: a garbage file gives the defaults' {
    $state = Save-TextTestState
    try {
        Write-SettingsText 'this is { not json at all' | Out-Null
        Read-Settings
        Assert-SettingsEqual @{}
    } finally { Restore-TextTestState $state }
    $true
}

Check 'settings: a file over 64 KB is ignored' {
    $state = Save-TextTestState
    try {
        Write-SettingsText ('{"schema":1,"theme":"dark","pad":"' + ('x' * 70000) + '"}') | Out-Null
        Read-Settings
        Assert-SettingsEqual @{}
    } finally { Restore-TextTestState $state }
    $true
}

Check 'settings: wrong types, out-of-range and unlisted values fall back one by one' {
    $state = Save-TextTestState
    try {
        Write-SettingsText '{"schema":1,"theme":"DARK","language":"fr","start":"tweaks","compact":"yes","navOpen":1,"maximized":true,"width":100,"height":900}' | Out-Null
        Read-Settings
        # the valid ones survive, the rest take their defaults
        Assert-SettingsEqual @{ start = 'tweaks'; maximized = $true; height = 900 }
    } finally { Restore-TextTestState $state }
    $true
}

Check 'settings: Set-Setting saves and Read-Settings reads it back' {
    $state = Save-TextTestState
    try {
        $path = Write-SettingsText ''
        Remove-Item -LiteralPath $path -Force
        Read-Settings
        if (-not (Set-Setting 'theme' 'dark')) { throw 'the theme was not saved' }
        if (-not (Set-Setting 'width' 1100))   { throw 'the width was not saved' }
        if (-not (Set-Setting 'compact' $true)) { throw 'compact was not saved' }
        $Settings.theme = 'light'
        Read-Settings
        Assert-SettingsEqual @{ theme = 'dark'; width = 1100; compact = $true }
    } finally {
        if ($Toolbox.SettingsFile -and (Test-Path -LiteralPath $Toolbox.SettingsFile)) { Remove-Item -LiteralPath $Toolbox.SettingsFile -Force }
        Restore-TextTestState $state
    }
    $true
}

Check 'settings: an invalid value throws and changes nothing' {
    $state = Save-TextTestState
    try {
        $path = Write-SettingsText ''
        Remove-Item -LiteralPath $path -Force
        Read-Settings
        Set-Setting 'theme' 'light' | Out-Null
        $before = [IO.File]::ReadAllText($path)
        Assert-Fails { Set-Setting 'theme' 'purple' } 'cannot be'
        Assert-Fails { Set-Setting 'width' 99999 } 'cannot be'
        Assert-Fails { Set-Setting 'nope' 1 } 'cannot be'
        if ($Settings.theme -cne 'light') { throw "theme changed to '$($Settings.theme)'" }
        if ($Settings.width -ne 1280)     { throw "width changed to '$($Settings.width)'" }
        if ([IO.File]::ReadAllText($path) -cne $before) { throw 'the settings file changed' }
    } finally {
        if ($Toolbox.SettingsFile -and (Test-Path -LiteralPath $Toolbox.SettingsFile)) { Remove-Item -LiteralPath $Toolbox.SettingsFile -Force }
        Restore-TextTestState $state
    }
    $true
}

Check 'settings: an unwritable path returns false and does not throw' {
    $state = Save-TextTestState
    $blocker = Join-Path $testDir ('blocker-' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        # the parent of the settings file is a plain file, so nothing can be written there
        [IO.File]::WriteAllText($blocker, 'not a folder')
        $Toolbox.SettingsFile = Join-Path $blocker 'settings.json'
        Read-Settings
        $result = Set-Setting 'compact' $true
        if ($result -ne $false) { throw "expected `$false, got '$result'" }
        if ($Settings.compact -ne $true) { throw 'the value was not kept in memory' }
    } finally {
        Remove-Item -LiteralPath $blocker -Force -ErrorAction SilentlyContinue
        Restore-TextTestState $state
    }
    $true
}

Check 'state: a registry tweak is on, off or partly, and a missing key or a wrong type is not on' {
    $key = "HKCU:\Software\ToolboxTest-$([guid]::NewGuid().ToString('N'))"
    try {
        Set-RegValue $key 'Number' 'DWord' 1
        Set-RegValue $key 'Text' 'String' 'x'
        Set-RegValue $key 'Wrong' 'String' '1'
        $num = @{ path = $key; name = 'Number'; type = 'DWord'; value = 1 }
        $text = @{ path = $key; name = 'Text'; type = 'String'; value = 'x' }
        $otherText = @{ path = $key; name = 'Text'; type = 'String'; value = 'y' }
        $otherNum = @{ path = $key; name = 'Number'; type = 'DWord'; value = 2 }
        $wrongType = @{ path = $key; name = 'Wrong'; type = 'DWord'; value = 1 }
        $missingKey = @{ path = "$key\Missing"; name = 'Number'; type = 'DWord'; value = 1 }
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($num, $text) }) 'on' 'all match'
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($otherNum, $otherText) }) 'off' 'none match'
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($num, $otherText) }) 'partly' 'some match'
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($missingKey) }) 'off' 'missing key'
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($wrongType) }) 'off' 'right number, wrong type'
    } finally { Remove-Item -LiteralPath $key -Recurse -Force -ErrorAction SilentlyContinue }
    $true
}

Check 'state: an unnamed default value, a DWord above 0x7FFFFFFF and a tweak with nothing to check' {
    $key = "HKCU:\Software\ToolboxTest-$([guid]::NewGuid().ToString('N'))"
    try {
        Set-RegValue $key 'Other' 'DWord' 0
        $default = @{ path = $key; name = ''; type = 'String'; value = '' }
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($default) }) 'off' 'default value missing'
        Set-RegValue $key '' 'String' ''
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($default) }) 'on' 'default value empty'
        Set-RegValue $key 'High' 'DWord' 4294967295
        $high = @{ path = $key; name = 'High'; type = 'DWord'; value = 4294967295 }
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($high) }) 'on' 'DWord 0xFFFFFFFF'
        Set-RegValue $key 'High' 'DWord' 2147483648
        $high.value = 2147483648
        Assert-StateIs (Get-TweakState @{ id = 't'; registry = @($high) }) 'on' 'DWord 0x80000000'
    } finally { Remove-Item -LiteralPath $key -Recurse -Force -ErrorAction SilentlyContinue }
    Assert-StateIs (Get-TweakState @{ id = 't' }) $null 'no registry, services, tasks or detect'
    Assert-StateIs (Get-TweakState @{ id = 't'; registry = @() }) $null 'empty registry list'
    $true
}

Check 'state: a read error gives no state and no exception' {
    function Get-RegSnapshot { throw 'read failed' }
    $tweak = @{ id = 't'; registry = @(@{ path = 'HKCU:\Software'; name = 'x'; type = 'DWord'; value = 1 }) }
    Assert-StateIs (Get-TweakState $tweak) $null 'read error'
    $true
}

Check 'state: services, tasks, hibernation and power plan with stand-ins' {
    # The stand-ins read these variables from the caller, so each case only sets them.
    function Get-ServiceState {
        param([string] $Name)
        if ($Name -eq 'Gone') { return $null }
        @{ kind = 'service'; name = $Name; startup = $stubStartup; running = $false; delayed = $false }
    }
    function Get-TaskState {
        param([string] $Name)
        if ($Name -eq 'Gone\Task') { return $null }
        @{ kind = 'task'; name = $Name; enabled = $stubEnabled }
    }
    function Get-HibernationState { @{ kind = 'hibernation'; enabled = $stubHibernation } }
    function Get-PowerPlanState { @{ kind = 'powerplan'; active = $stubPlan; owned = $false } }
    $listed = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
    $unlisted = '381b4222-f694-41f0-9685-ff5bb260df2e'

    $stubStartup = 'Disabled'
    Assert-StateIs (Get-TweakState @{ id = 't'; services = @(@{ name = 'SvcA'; startup = 'Disabled' }) }) 'on' 'service matches'
    $stubStartup = 'Manual'
    Assert-StateIs (Get-TweakState @{ id = 't'; services = @(@{ name = 'SvcA'; startup = 'Disabled' }) }) 'off' 'service does not match'
    Assert-StateIs (Get-TweakState @{ id = 't'; services = @(@{ name = 'Gone'; startup = 'Disabled' }, @{ name = 'SvcA'; startup = 'Disabled' }) }) 'off' 'missing service is ignored, not counted as on'
    Assert-StateIs (Get-TweakState @{ id = 't'; services = @(@{ name = 'Gone'; startup = 'Disabled' }) }) $null 'only a missing service'
    $stubStartup = 'Disabled'
    Assert-StateIs (Get-TweakState @{ id = 't'; services = @(@{ name = 'Gone'; startup = 'Disabled' }, @{ name = 'SvcA'; startup = 'Disabled' }) }) 'on' 'missing service ignored'

    $stubEnabled = $false
    Assert-StateIs (Get-TweakState @{ id = 't'; tasks = @('\Team\Task') }) 'on' 'task disabled'
    $stubEnabled = $true
    Assert-StateIs (Get-TweakState @{ id = 't'; tasks = @('\Team\Task') }) 'off' 'task enabled'
    Assert-StateIs (Get-TweakState @{ id = 't'; tasks = @('Gone\Task') }) $null 'only a missing task'

    $stubHibernation = $false
    Assert-StateIs (Get-TweakState @{ id = 't'; detect = @{ hibernation = $false } }) 'on' 'hibernation off, wanted off'
    $stubHibernation = $true
    Assert-StateIs (Get-TweakState @{ id = 't'; detect = @{ hibernation = $false } }) 'off' 'hibernation on, wanted off'

    $stubPlan = $listed
    Assert-StateIs (Get-TweakState @{ id = 't'; detect = @{ powerplan = @($listed, '5f66e6c6-3982-4520-8794-a7df2b601915') } }) 'on' 'listed power plan'
    $stubPlan = $unlisted
    Assert-StateIs (Get-TweakState @{ id = 't'; detect = @{ powerplan = @($listed, '5f66e6c6-3982-4520-8794-a7df2b601915') } }) 'off' 'unlisted power plan'
    $true
}

Check 'state: every catalog tweak gives on, off, partly or nothing, and nothing is written' {
    # Writes throw and are also recorded, because Get-TweakState would hide the throw.
    $writes = New-Object System.Collections.ArrayList
    function Set-RegValue { [void]$writes.Add('Set-RegValue'); throw 'writes are not allowed' }
    function Set-ServiceState { [void]$writes.Add('Set-ServiceState'); throw 'writes are not allowed' }
    function New-Item { [void]$writes.Add('New-Item'); throw 'writes are not allowed' }
    function Set-ItemProperty { [void]$writes.Add('Set-ItemProperty'); throw 'writes are not allowed' }
    function Remove-Item { [void]$writes.Add('Remove-Item'); throw 'writes are not allowed' }
    function Get-ServiceState { param([string] $Name) @{ kind = 'service'; name = $Name; startup = 'Manual'; running = $false; delayed = $false } }
    function Get-TaskState { param([string] $Name) @{ kind = 'task'; name = $Name; enabled = $true } }
    function Get-PowerPlanState { @{ kind = 'powerplan'; active = '381b4222-f694-41f0-9685-ff5bb260df2e'; owned = $false } }
    $count = 0
    foreach ($tweak in @($Toolbox.Manifest.tweaks)) {
        $state = Get-TweakState $tweak
        if ($null -ne $state -and $state -cnotin 'on', 'off', 'partly') { throw "$($tweak['id']): '$state' is not one of the four outcomes" }
        $count++
    }
    if ($writes.Count) { throw "writes were attempted: $($writes -join ', ')" }
    if ($count -lt 1) { throw 'no tweaks were checked' }
    $true
}

Check 'state: every tweak and script has risk and restart, and every tweak has both state texts in both languages' {
    $risks = 'low', 'advanced', 'high'
    $restarts = 'no', 'explorer', 'signout', 'yes'
    foreach ($tweak in @($Toolbox.Manifest.tweaks)) {
        $id = $tweak['id']
        if ($tweak['risk'] -cnotin $risks) { throw "tweak ${id}: risk '$($tweak['risk'])'" }
        if ($tweak['restart'] -cnotin $restarts) { throw "tweak ${id}: restart '$($tweak['restart'])'" }
        foreach ($block in $tweak['states'], $tweak['sk']['states']) {
            foreach ($key in 'off', 'on') {
                if ($block -isnot [hashtable] -or $block[$key] -isnot [string] -or -not $block[$key].Trim()) { throw "tweak ${id}: no '$key' state text" }
            }
        }
    }
    foreach ($script in @($Toolbox.Manifest.scripts)) {
        $id = $script['id']
        if ($script['risk'] -cnotin $risks) { throw "script ${id}: risk '$($script['risk'])'" }
        if ($script['restart'] -cnotin $restarts) { throw "script ${id}: restart '$($script['restart'])'" }
        if ($script['reversible'] -cnotin 'no', 'partly', 'unneeded') { throw "script ${id}: reversible '$($script['reversible'])'" }
    }
    $true
}

Check 'state: every icon is named after an app and is a PNG between 32 and 96 pixels' {
    Add-Type -AssemblyName System.Drawing
    $ids = @($Toolbox.Manifest.apps | ForEach-Object { $_['id'] })
    $icons = $Toolbox.Manifest.icons
    if (-not $icons -or $icons.Count -lt 1) { throw 'the manifest has no icons' }
    foreach ($key in @($icons.Keys)) {
        if ($ids -cnotcontains $key) { throw "icon '$key' is not an app id" }
        $bytes = [Convert]::FromBase64String([string]$icons[$key])
        if ($bytes.Length -gt 24KB) { throw "icon '$key' is $($bytes.Length) bytes" }
        if ([BitConverter]::ToString($bytes, 0, 8) -ne '89-50-4E-47-0D-0A-1A-0A') { throw "icon '$key' is not a PNG" }
        $stream = New-Object IO.MemoryStream (, $bytes)
        try {
            $image = [Drawing.Image]::FromStream($stream)
            try {
                if ($image.Width -lt 32 -or $image.Width -gt 96 -or $image.Height -lt 32 -or $image.Height -gt 96) {
                    throw "icon '$key' is $($image.Width) x $($image.Height)"
                }
            } finally { $image.Dispose() }
        } finally { $stream.Dispose() }
    }
    $true
}

Check 'build: catalog entries without risk, restart, states or reversible stop the build' {
    $valid = '[{"id":"zz-ok","name":"ZZ","risk":"low","restart":"no","states":{"off":"Off","on":"On"},"registry":[{"path":"HKCU:\\Software\\ZZ","name":"A","type":"DWord","value":1}]}]'
    $cases = @(
        @{ Name = 'control: a complete entry builds';  File = 'tweaks\zz-ok.json';       Json = $valid; Want = @() },
        @{ Name = 'tweak without risk';                 File = 'tweaks\zz-risk.json';     Json = '[{"id":"zz-norisk","name":"ZZ","restart":"no","states":{"off":"Off","on":"On"}}]'; Want = @("'zz-norisk'", "needs a 'risk'") },
        @{ Name = 'tweak with a bad restart';           File = 'tweaks\zz-restart.json';  Json = '[{"id":"zz-badrestart","name":"ZZ","risk":"low","restart":"reboot","states":{"off":"Off","on":"On"}}]'; Want = @("'zz-badrestart'", "needs a 'restart' of no, explorer, signout or yes") },
        @{ Name = 'tweak without states';               File = 'tweaks\zz-states.json';   Json = '[{"id":"zz-nostates","name":"ZZ","risk":"low","restart":"no"}]'; Want = @("'zz-nostates'", "needs the texts 'off' and 'on'") },
        @{ Name = 'Slovak states missing one text';     File = 'tweaks\zz-sk.json';       Json = '[{"id":"zz-skstates","name":"ZZ","risk":"low","restart":"no","states":{"off":"Off","on":"On"},"sk":{"name":"ZZ","states":{"off":"Vypnute"}}}]'; Want = @("'zz-skstates'", "needs the texts 'off' and 'on'") },
        @{ Name = 'script without reversible';          File = 'scripts\zz-rev.json';     Json = '[{"id":"zz-noreversible","name":"ZZ","risk":"low","restart":"no","run":"payloads/clean-temp.ps1"}]'; Want = @("'zz-noreversible'", "needs a 'reversible' of no, partly or unneeded") }
    )
    $results = Invoke-BuildCopies $cases
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $case = $cases[$i]; $out = $results[$i][0]; $code = $results[$i][1]
        if (-not $case.Want.Count) {
            if ($code -ne 0) { throw "$($case.Name): exit $code, $out" }
            continue
        }
        # the message may wrap, so compare without white space
        $flat = $out -replace '\s+', ''
        if ($code -eq 0) { throw "$($case.Name): the build did not stop" }
        foreach ($fragment in $case.Want) {
            if (-not $flat.Contains(($fragment -replace '\s+', ''))) { throw "$($case.Name): no '$fragment' in $out" }
        }
    }
    $true
}

Check 'build: icons that are no app id, not a PNG or over 24 KB stop the build' {
    Add-Type -AssemblyName System.Drawing
    $bitmap = New-Object Drawing.Bitmap 32, 32
    $stream = New-Object IO.MemoryStream
    try {
        $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
        $png = $stream.ToArray()
    } finally { $bitmap.Dispose(); $stream.Dispose() }
    $big = New-Object byte[] ($png.Length + 25000)
    [Array]::Copy($png, $big, $png.Length)
    $cases = @(
        @{ Name = 'control: a PNG for an app builds'; File = 'icons\git.png';      Bytes = $png; Want = @() },
        @{ Name = 'icon with no app id';              File = 'icons\zz-no-app.png'; Bytes = $png; Want = @("zz-no-app.png", "there is no app with this id") },
        @{ Name = 'icon that is not a PNG';           File = 'icons\git.png';      Bytes = [Text.Encoding]::ASCII.GetBytes('not a png file'); Want = @("git.png", "not a PNG of at most 24 KB") },
        @{ Name = 'icon over 24 KB';                  File = 'icons\git.png';      Bytes = $big; Want = @("git.png", "not a PNG of at most 24 KB") }
    )
    $results = Invoke-BuildCopies $cases
    for ($i = 0; $i -lt $cases.Count; $i++) {
        $case = $cases[$i]; $out = $results[$i][0]; $code = $results[$i][1]
        $flat = $out -replace '\s+', ''
        if (-not $case.Want.Count) {
            if ($code -ne 0) { throw "$($case.Name): exit $code, $out" }
            continue
        }
        if ($code -eq 0) { throw "$($case.Name): the build did not stop" }
        foreach ($fragment in $case.Want) {
            if (-not $flat.Contains(($fragment -replace '\s+', ''))) { throw "$($case.Name): no '$fragment' in $out" }
        }
    }
    $true
}

Check 'texts: the build stops on a bad sk block' {
    $cases = @(
        @{ Name = 'sk is not an object';  File = 'apps\zz-sk.json';    Json = '[{"id":"s1","name":"S1","install":[],"sk":"Slovak"}]';                   Want = 'thatisnotanobject' },
        @{ Name = 'unknown sk key';       File = 'tweaks\zz-sk.json';  Json = '[{"id":"s2","name":"S2","sk":{"title":"x"}}]';                          Want = 'unknownkey' },
        @{ Name = 'empty sk value';       File = 'scripts\zz-sk.json'; Json = '[{"id":"s3","name":"S3","run":"payloads/x.ps1","sk":{"name":"  "}}]';    Want = 'emptyornon-string' },
        @{ Name = 'non-string sk value';  File = 'apps\zz-sk2.json';   Json = '[{"id":"s4","name":"S4","install":[],"sk":{"description":3}}]';          Want = 'emptyornon-string' }
    )
    foreach ($case in $cases) {
        $result = Invoke-BuildCopy $case.File $case.Json
        $out = $result[0]; $code = $result[1]
        # the message may wrap, so compare without white space
        if ($code -eq 0 -or ($out -replace '\s+', '').IndexOf($case.Want) -lt 0) { throw "$($case.Name): exit $code, $out" }
    }
    $true
}

Check 'texts: the build stops on a bad texts file' {
    $cases = @(
        @{ Name = 'array of two forms';   Json = '{"app|apps":["a","b"]}';        Want = 'mustbeexactlythreenon-emptystrings' },
        @{ Name = 'array with a blank';   Json = '{"app|apps":["a"," ","c"]}';    Want = 'mustbeexactlythreenon-emptystrings' },
        @{ Name = 'array with a number';  Json = '{"app|apps":["a",2,"c"]}';      Want = 'mustbeexactlythreenon-emptystrings' },
        @{ Name = 'array without a pipe'; Json = '{"app":["a","b","c"]}';          Want = 'itskeymustbe' },
        @{ Name = 'number';               Json = '{"Installed {0}":5}';           Want = 'mustbeanon-emptystringoranarray' },
        @{ Name = 'empty string';         Json = '{"Done":"   "}';                Want = 'isempty' }
    )
    foreach ($case in $cases) {
        $result = Invoke-BuildCopy 'texts\zz.json' $case.Json
        $out = $result[0]; $code = $result[1]
        if ($code -eq 0 -or ($out -replace '\s+', '').IndexOf($case.Want) -lt 0) { throw "$($case.Name): exit $code, $out" }
    }
    $true
}
