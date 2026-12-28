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

function Invoke-BuildCopy {
    # Builds a copy of the project with one extra catalog file. -> the output and the exit code.
    param([string] $File, [string] $Json)
    $copy = Join-Path $testDir ('build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $copy 'tools') -Force | Out-Null
    foreach ($item in 'build.ps1', 'src', 'catalog', 'payloads') { Copy-Item (Join-Path $root $item) $copy -Recurse }
    Copy-Item (Join-Path $root 'tools\release-lib.ps1') (Join-Path $copy 'tools')
    Copy-Item (Join-Path $root 'toolbox.config.example.json') (Join-Path $copy 'toolbox.config.json')
    [IO.File]::WriteAllText((Join-Path $copy "catalog\$File"), $Json, (New-Object Text.UTF8Encoding($false)))
    $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'   # the child writes to stderr
    try { $out = & $shell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copy 'build.ps1') 2>&1 | Out-String }
    finally { $ErrorActionPreference = $saved }
    @($out, $LASTEXITCODE)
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
