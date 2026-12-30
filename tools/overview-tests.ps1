# The Overview: what is known and what is not, what needs attention, a fresh PC,
# the buttons, a run. Part of smoke-test.ps1, group 'overview'; uses the helpers of
# the other window tests. The hardware, restore points and saved files are made up;
# nothing runs, opens or changes: those functions are replaced.

$OverviewMocks = {
    $mock = @{ runs = 0; links = @(); files = 0 }
    function Start-ToolboxPlan { $mock.runs++; $true }
    function Open-WebLink { param($Url) $mock.links += $Url }
    function Start-VersionQuery { }
    function Start-SourceCheck { }
    function Get-PlanEnvironment { @{ Admin = $true; FreeBytes = 412GB; Drive = 'C:'; Online = $true; Winget = $null } }
    function Get-WindowsName { 'Windows 11 Pro 25H2' }
    function Get-SavedFileList { }
    function Get-RestorePointList { @{ Items = @(@{ Sequence = 7; Name = 'Toolbox'; Created = [DateTime]::Today }); Error = '' } }
    function Get-PcDrives { @(@{ Name = 'C:'; Size = 1000GB; Free = 412GB }, @{ Name = 'D:'; Size = 2000GB; Free = 88GB }) }
    function Get-PcProcessor { 'AMD Ryzen 7 7800X3D' }
    function Get-PcGraphics { 'NVIDIA GeForce RTX 4070' }
    function Get-PcMemory { 31.7GB }
}

function New-OverviewWindow {
    # As the first start: no settings file, so the default page.
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    Read-Settings
    $Settings['language'] = 'en'
    $Settings['theme'] = 'dark'
    New-ToolboxWindow
}

function Set-Known {
    # Everything was read, nothing needs attention, except what -Change says.
    param([hashtable] $Change = @{})
    $states = @{}
    foreach ($tweak in $Toolbox.Manifest.tweaks) { $states[$tweak.id] = 'off' }
    $known = @{ TweakStates = $states; Points = @{ Items = @(@{ Name = 'Toolbox'; Created = [DateTime]::Today }); Error = '' }; Files = @()
                Pc = @{ Drives = @(@{ Name = $env:SystemDrive; Size = 1000GB; Free = 412GB }); Processor = 'CPU'; Graphics = 'GPU'; Memory = 16GB } }
    foreach ($name in $Change.Keys) { $known[$name] = $Change[$name] }
    foreach ($name in $known.Keys) { $Ui[$name] = $known[$name] }
    $Ui.TweaksDue = $Ui.QueryDue = $Ui.FilesDue = $Ui.PcDue = $false
    $Ui.UpdatesKnown = $true
    Wait-Records
    Update-Overview
}

function Get-HomeTexts {
    # "[a]" is a button; "!" when it is off.
    param([string] $Part)
    @(foreach ($child in $Ui[$Part].Children) {
        $button = if ($child -is [Windows.Controls.Border]) { $child.Child } else { $child }
        $text = @(Get-PanelTexts $button | Where-Object { $_ }) -join '|'
        if ($button -is [Windows.Controls.Button]) { "[$text]" + $(if (-not $button.IsEnabled) { '!' }) } else { $text }
    }) -join '; '
}

function Get-HomeButton {
    param([string] $Tag)
    $todo = [Collections.Stack]::new()
    $todo.Push($Ui.HomePanel)
    while ($todo.Count) {
        $one = $todo.Pop()
        if ($one -is [Windows.Controls.Button] -and $one.Tag -like $Tag) { return $one }
        foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($one)) { if ($child -is [Windows.DependencyObject]) { $todo.Push($child) } }
    }
    throw "no button $Tag"
}

function Get-ShownParts {
    @('HomeSetupBox', 'HomeLoadBox', 'HomeNumbersBox', 'HomeQuick', 'HomeRecentBox' | Where-Object { $Ui[$_].Visibility -eq 'Visible' }) -join ' '
}

function Add-SomeRun {
    # A run that went well, so that this is no fresh PC.
    param([string] $Title = 'Dev machine', [DateTime] $When = [DateTime]::Today.AddDays(-3), [string[]] $Results = @('ok'), [string] $Status = 'done')
    New-FakeRun $Title $When '' @() @(foreach ($result in $Results) { @{ kind = 'script'; status = $result; item = @{ id = 's1'; name = 'Script one' } } }) $Status
}

$Dash = [string][char]0x2013

Check 'overview: it is the first page, also for old settings files, and a chosen page stays' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    foreach ($case in @($null, 'home'), @('{"schema":1,"theme":"dark"}', 'home'), @('{"schema":1,"start":"nowhere"}', 'home'), @('junk', 'home'),
                      @('{"schema":1,"start":"apps"}', 'apps'), @('{"schema":1,"start":"history"}', 'history'), @('{"schema":1,"start":"backups"}', 'backups')) {
        if ($case[0]) { [IO.File]::WriteAllText($Toolbox.SettingsFile, $case[0]) }
        $window = New-OverviewWindow
        if ($Ui.Page -ne $case[1] -or (Get-CurrentPage) -ne $case[1] -or -not $Ui[(Get-NavName $case[1])].IsChecked) { throw "$($case[0]) opens $($Ui.Page)" }
        if ($Ui.SetStart.SelectedItem.Tag -ne $case[1]) { throw "settings show $($Ui.SetStart.SelectedItem.Tag)" }
    }
    Show-Page 'home'
    foreach ($item in $Ui.SetStart.Items) { if ($SettingRules.start.Allowed -cnotcontains $item.Tag) { throw "not allowed: $($item.Tag)" } }
    if (@($Ui.SetStart.Items).Count -ne $SettingRules.start.Allowed.Count -or $NavPages -notcontains 'home') { throw 'choices' }
    if ($Ui.SearchArea.Visibility -eq 'Visible' -or $Ui.BtnHomeRefresh.Visibility -ne 'Visible' -or $Ui.PageTitle.Text -ne 'Overview') { throw 'header' }
    Show-Page 'apps'
    if ($Ui.BtnHomeRefresh.Visibility -eq 'Visible') { throw 'Refresh on another page' }
    Show-Page 'home'
    $Ui.PageSub.Text -eq "$env:COMPUTERNAME, Windows 11 Pro 25H2"
}

Check 'overview: Windows 11 is told by its build number' {
    $key = New-TestKey
    try {
        New-Item -Path $key -Force | Out-Null
        $say = {
            param($Values)
            foreach ($name in $Values.Keys) { Set-ItemProperty -LiteralPath $key -Name $name -Value $Values[$name] }
            Get-WindowsName $key
        }
        if ((Get-WindowsName $key) -ne '') { throw 'nothing there' }
        Assert-Same (& $say @{ ProductName = 'Windows 10 Home'; CurrentBuildNumber = '19045'; ReleaseId = '2009' }) 'Windows 10 Home 2009'
        Assert-Same (& $say @{ DisplayVersion = '22H2' }) 'Windows 10 Home 22H2'
        Assert-Same (& $say @{ ProductName = 'Windows 10 Pro'; CurrentBuildNumber = '26200'; DisplayVersion = '25H2' }) 'Windows 11 Pro 25H2'
        Assert-Same (& $say @{ ProductName = 'Windows Server 2025 Standard'; DisplayVersion = '24H2' }) 'Windows Server 2025 Standard 24H2'
        $true
    } finally { Remove-TestKey $key }
}

Check 'overview: every number and part says when it is not known yet, and the strip goes at the end' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun)
    foreach ($app in $Toolbox.Manifest.apps) { $app.Remove('installed') }
    $window = New-OverviewWindow
    $Ui.QueryDue = $Ui.TweaksDue = $Ui.FilesDue = $Ui.PcDue = $true
    Update-Overview
    Assert-Same (Get-HomeTexts 'HomeNumbers') "[$Dash|Installed]; [$Dash|Updates]; [$Dash|Active tweaks]; [$Dash|Backups]"
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; Looking for installed apps; Checking tweaks; Looking for updates'
    Assert-Same (Get-HomeTexts 'HomePc') 'Processor|Checking; Graphics|Checking; Memory|Checking; Drives|Checking'
    if ((Get-HomeTexts 'HomeAttention') -ne 'Checking' -or (Get-HomeTexts 'HomeRecent') -ne 'Loading' -or (Get-ShownParts) -match 'Setup') { throw 'first look' }
    if ([Windows.Automation.AutomationProperties]::GetName((Get-HomeButton 'page|updates')) -ne 'Updates: not known yet') { throw 'name' }

    # The scan of the apps.
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -in 'alpha', 'beta' }
    Update-AppList
    if (-not $Ui.HomeDue) { throw 'the scan went unnoticed' }
    Step-Overview
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; 2 installed apps; Checking tweaks; Looking for updates'
    if ((Get-HomeTexts 'HomeNumbers') -notlike "*2|Installed*$Dash|Updates*$Dash|Active*") { throw (Get-HomeTexts 'HomeNumbers') }
    # The real queries of the other pages, with made up answers.
    function Get-TweakState { param($Tweak) if ($Tweak.id -in 't1', 't4') { 'on' } else { 'off' } }
    Wait-For { Step-TweakQuery; Step-RecordQuery; Step-FileQuery; Step-Overview; -not ($Ui.TweakQuery -or $Ui.RecordQuery -or $Ui.FileQuery -or $Ui.PcQuery) }
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; 2 installed apps; System tweaks; Looking for updates'
    Assert-Same (Get-HomeTexts 'HomeNumbers') "[2|Installed]; [$Dash|Updates]; [2|Active tweaks]; [1|Backups]"
    Assert-Same (Get-HomeTexts 'HomePc') 'Processor|AMD Ryzen 7 7800X3D; Graphics|NVIDIA GeForce RTX 4070; Memory|32 GB; Drive C:|412 GB free; Drive D:|88 GB free'
    $bars = @($Ui.HomePc.Children | ForEach-Object { $_.Children[2] } | Where-Object { $_ })
    if ((Get-Colour $bars[0].Foreground) -ne (Get-Argb $Palettes.dark.Acc) -or (Get-Colour $bars[1].Foreground) -ne (Get-Argb $Palettes.dark.Amber) -or
        [Windows.Automation.AutomationProperties]::GetName($bars[1]) -ne 'Drive D:: 88 GB free of 2000 GB') { throw 'bars' }
    # The updates come last.
    $Ui.QueryDue = $false
    Set-AvailableUpdates @{}
    Step-Overview
    if ((Get-ShownParts) -ne 'HomeNumbersBox HomeQuick HomeRecentBox') { throw "left: $(Get-ShownParts)" }
    if ((Get-HomeTexts 'HomeNumbers') -notlike '*0|Updates*' -or (Get-HomeTexts 'HomeRecent') -notlike '*Dev machine*') { throw (Get-HomeTexts 'HomeNumbers') }
    (Get-HomeTexts 'HomeAttention') -notmatch 'Checking'
}

Check 'overview: what could not be read is said in words and is no zero' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun)
    $Toolbox.Manifest.apps = @($Toolbox.Manifest.apps | Where-Object { $_.category -ne 'Debloat' })
    $window = New-OverviewWindow
    Set-Known @{ TweakStates = @{ t1 = $null; t2 = $null; t3 = $null; t4 = $null }; UpdateFailed = $true; Points = @{ Items = @(); Error = 'denied' }
                 Pc = @{ Drives = $null; Processor = ''; Graphics = $null; Memory = $null } }
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; 2 installed apps; The state of tweaks could not be read; Updates could not be checked; Restore points could not be read'
    Assert-Same (Get-HomeTexts 'HomeNumbers') "[2|Installed]; [$Dash|Updates]; [$Dash|Active tweaks]; [$Dash|Backups]"
    Assert-Same (Get-HomeTexts 'HomePc') 'Processor|Unknown; Graphics|Unknown; Memory|Unknown; Drives|Unknown'
    if ((Get-HomeTexts 'HomeAttention') -ne 'Nothing else to report') { throw (Get-HomeTexts 'HomeAttention') }
    # Offline is the banner's to say: nothing waits for the updates here.
    $Ui.UpdateFailed = $false
    $Ui.UpdatesKnown = $false
    $Ui.QueryDue = $true
    $Ui.Online = $false
    Set-Known @{ UpdatesKnown = $false }
    $Ui.UpdatesKnown = $false; $Ui.QueryDue = $true
    Update-Overview
    $offline = "$(Get-ShownParts) / $(Get-HomeTexts 'HomeAttention')"
    # Hardware that never answers is given up.
    $Ui.Online = $true
    function Get-PcGraphics { Start-Sleep -Seconds 60 }
    $Ui.Pc = @{}
    $PcSeconds = 2
    $Ui.PcDue = $true
    Step-Overview
    Wait-For { Step-Overview; -not $Ui.PcQuery } 10
    if ((Get-HomeTexts 'HomePc') -notmatch 'Processor\|AMD.+Graphics\|Unknown; Memory\|Unknown') { throw (Get-HomeTexts 'HomePc') }
    $offline -eq 'HomeNumbersBox HomeQuick HomeRecentBox / Nothing else to report'
}

Check 'overview: attention lists what is true, in its order, and only that' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun 'Dev machine' ([DateTime]::Today.AddMinutes(5)) @('ok', 'failed') 'failed')
    $old = [DateTime]::Today.AddDays(-41)
    $window = New-OverviewWindow
    $point = { param($Days) @{ Items = @(@{ Name = 'x'; Created = [DateTime]::Today.AddDays(-$Days) }); Error = '' } }
    $drive = { param($Free) @{ Drives = @(@{ Name = $env:SystemDrive; Size = 500GB; Free = $Free }); Processor = 'x'; Graphics = 'x'; Memory = 1GB } }
    Set-AvailableUpdates @{ 'Test.beta' = @{ Current = '1.10'; Available = '2.0' }; 'Test.alpha' = @{ Current = '1.9'; Available = '2.0' } }
    $Ui.RestartPending.Visibility = 'Visible'
    Set-Known @{ Points = (& $point 41); Pc = (& $drive 8.5GB) }
    Assert-Same (Get-HomeTexts 'HomeAttention') (@(
        '[2 apps have a new version|Alpha, Beta]', '[Windows is waiting for a restart|Toolbox does not restart the PC by itself]'
        '[The last run failed in part|Dev machine, today 00:05]', "[Restore point is 41 days old|The latest is from $(Get-DayText $old)]"
        "[Little free space on drive $env:SystemDrive|8.5 GB free]", '[1 preinstalled app|Delta]') -join '; ')
    foreach ($tag in 'page|updates', 'restart', 'record|*', 'page|backups', 'space', 'chip|ChipPreinstalled') {
        $name = [Windows.Automation.AutomationProperties]::GetName((Get-HomeButton $tag))
        if (-not $name) { throw "no name: $tag" }
    }

    # One after the other goes away.
    Set-AvailableUpdates @{}
    $Ui.RestartPending.Visibility = 'Collapsed'
    foreach ($app in $Toolbox.Manifest.apps) { if ($app.category -eq 'Debloat') { $app.installed = $false } }
    [void](Add-SomeRun 'Later' ([DateTime]::Today.AddMinutes(9)))
    $Ui.RecordsDue = $true
    $calm = 'Everything is fine'
    foreach ($case in @(
        @(@{}, $calm), @(@{ Points = (& $point 30) }, $calm), @(@{ Points = (& $point 31) }, '[Restore point is 31 days old*'),
        @(@{ Points = @{ Items = @(); Error = '' } }, '[No restore point|The plan creates one before the first changes]'),
        @(@{ Points = @{ Items = @(); Error = 'off' } }, '[System protection is off|*]'),
        @(@{ Points = @{ Items = @(@{ Name = 'x'; Created = $null }); Error = '' } }, $calm),
        @(@{ Pc = (& $drive 10GB) }, $calm), @(@{ Pc = (& $drive 9.9GB) }, '[Little free space on drive*'))) {
        Set-Known $case[0]
        $got = Get-HomeTexts 'HomeAttention'
        if ($got.Replace('[', '(') -notlike $case[1].Replace('[', '(')) { throw "got $got, wanted $($case[1])" }
    }
    # All is well only where everything could be looked at.
    $other = 'Nothing else to report'
    foreach ($case in @(@{ Pc = @{ Drives = $null; Processor = ''; Graphics = $null; Memory = $null } }, $other),
                      @(@{ TweakStates = @{ t1 = $null; t2 = $null; t3 = $null; t4 = $null } }, $other), @(@{ TweakStates = @{} }, 'Checking')) {
        Set-Known $case[0]
        if ((Get-HomeTexts 'HomeAttention') -ne $case[1]) { throw "unknown parts: $(Get-HomeTexts 'HomeAttention'), wanted $($case[1])" }
    }
    # A list that is not whole is no number, and the page says so.
    foreach ($case in @(@{ Points = @{ Items = @(); Error = 'RPC failed' }; Files = @(@{ Path = 'x' }) }), @(@{ Files = @(); FilesError = 'denied' })) {
        Set-Known $case[0]
        if ((Get-HomeTexts 'HomeNumbers') -notlike "*$Dash|Backups*") { throw "a part of the backups: $(Get-HomeTexts 'HomeNumbers')" }
        if ($case[0].Points -and (Get-HomeTexts 'HomeLoads') -notlike '*Restore points could not be read') { throw (Get-HomeTexts 'HomeLoads') }
    }
    $Ui.FilesError = ''
    # How the last run ended.
    foreach ($case in @(@('failed'), 'failed', 'The last run failed'), @(@('running', 'pending'), 'interrupted', 'The last run was interrupted'), @(@('skipped'), 'cancelled', $calm)) {
        Get-ChildItem $Toolbox.HistoryDir | Remove-Item
        [void](Add-SomeRun "Run $($case[1])" ([DateTime]::Now) $case[0] $case[1])
        $Ui.RecordsDue = $true
        Set-Known
        if ((Get-HomeTexts 'HomeAttention') -notmatch "^\[?$($case[2])(\||$)") { throw "$($case[1]): $(Get-HomeTexts 'HomeAttention')" }
    }
    $true
}

Check 'overview: a fresh PC gets presets, own ones first, and a card only fills the plan' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    $window = New-OverviewWindow
    $names = 'One', 'Two', 'Three', 'Four'
    $Toolbox.Manifest.presets = @(foreach ($name in $names) { @{ id = $name.ToLower(); name = $name; icon = 'code'; apps = @('gamma'); tweaks = @('t2'); scripts = @() } })
    # Not before it is known that nothing is there.
    if ((Get-ShownParts) -match 'Setup') { throw 'too early' }
    Set-Known
    if ((Get-ShownParts) -ne 'HomeSetupBox') { throw (Get-ShownParts) }
    Assert-Same (Get-HomeTexts 'HomeCards') '[One|1 app, 1 tweak]; [Two|1 app, 1 tweak]; [Three|1 app, 1 tweak]; [All presets|1 more]'
    [void](New-OwnPreset 'Kitchen' 'gamma')
    Update-Overview
    Assert-Same (Get-HomeTexts 'HomeCards') '[Kitchen|Yours, 1 app]; [One|1 app, 1 tweak]; [Two|1 app, 1 tweak]; [All presets|2 more]'
    $first = Get-HomeButton 'preset|one'
    Update-Overview
    if (-not [object]::ReferenceEquals($first, (Get-HomeButton 'preset|one'))) { throw 'made again for nothing' }
    Invoke-Click $first
    if ($Ui.Page -ne 'plan' -or (Get-StepText $Ui.Plan) -notmatch 'install:gamma tweak:t2' -or $mock.runs) { throw "$($Ui.Page): $(Get-StepText $Ui.Plan)" }
    Set-GuiPlan
    Show-Page 'home'
    Invoke-Click (Get-HomeButton 'page|presets')
    if ($Ui.Page -ne 'presets') { throw 'All presets' }

    # Five catalog apps, any history, or no presets: the usual page. Preinstalled ones do not count.
    Show-Page 'home'
    $extra = @(foreach ($n in 1..3) { $app = New-TestApp "x$n"; $app.installed = $true; $app })
    $Toolbox.Manifest.apps += $extra
    Update-Overview
    if ((Get-ShownParts) -match 'Setup') { throw 'five apps' }
    $extra[0].installed = $false
    Update-Overview
    if ((Get-ShownParts) -notmatch 'Setup') { throw 'four apps' }
    $presets = $Toolbox.Manifest.presets
    $Toolbox.Manifest.presets = @()
    Update-Overview
    if ((Get-ShownParts) -match 'Setup') { throw 'nothing to offer' }
    $Toolbox.Manifest.presets = $presets
    [void](Add-SomeRun)
    $Ui.RecordsDue = $true
    Wait-Records
    Update-Overview
    (Get-ShownParts) -eq 'HomeNumbersBox HomeQuick HomeRecentBox'
}

Check 'overview: numbers, lines and actions lead to the right place and start nothing' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    $Toolbox.Manifest.scripts += @{ id = 'restore-point'; name = 'Create a restore point'; category = 'Backup'; risk = 'low'; restart = 'no'; reversible = 'unneeded'; run = 'payloads/one.ps1' },
                                 @{ id = 'clean-temp'; name = 'Clean temp folders'; category = 'Maintenance'; risk = 'low'; restart = 'no'; reversible = 'no'; run = 'payloads/one.ps1' }
    $failed = Add-SomeRun 'Broken' ([DateTime]::Today.AddMinutes(5)) @('failed') 'failed'
    foreach ($n in 1..3) { [void](Add-SomeRun "Older $n" ([DateTime]::Today.AddDays(-$n - 40))) }
    $window = New-OverviewWindow
    Set-AvailableUpdates @{ 'Test.beta' = @{ Current = '1.10'; Available = '2.0' } }
    $Ui.RestartPending.Visibility = 'Visible'
    Set-Known @{ Pc = @{ Drives = @(@{ Name = $env:SystemDrive; Size = 500GB; Free = 1GB }) } }
    Assert-Same (Get-HomeTexts 'HomeQuick') '[Update 1 app]; [Create a restore point]; [Use a preset]'
    Assert-Same (Get-HomeTexts 'HomeRecent') "[today 00:05|Broken]; [$(Get-DayText ([DateTime]::Today.AddDays(-41)))|Older 1]; [$(Get-DayText ([DateTime]::Today.AddDays(-42)))|Older 2]"
    $go = { param($Tag) Show-Page 'home'; $Ui.SearchBox.Text = 'zzz'; Invoke-Click (Get-HomeButton $Tag); $Ui.Page }
    if ((& $go 'chip|ChipInstalled') -ne 'apps' -or (Get-ShownIds) -ne 'alpha beta') { throw "installed: $(Get-ShownIds)" }
    if ((& $go 'chip|ChipPreinstalled') -ne 'apps' -or (Get-ShownIds) -ne 'delta echo') { throw "preinstalled: $(Get-ShownIds)" }
    if ((& $go 'chip|ChipTweakActive') -ne 'tweaks' -or $Ui.TweakFilter -ne 'active' -or $Ui.SearchBox.Text) { throw 'active tweaks' }
    if ((& $go 'page|updates') -ne 'updates' -or (& $go 'page|backups') -ne 'backups' -or (& $go 'page|presets') -ne 'presets') { throw 'pages' }
    if ((& $go 'space') -ne 'scripts' -or -not (Get-ListRow 'clean-temp' 'scripts').Toggle.IsChecked) { throw 'space' }
    if ((& $go 'restart') -ne 'home' -or "$($mock.links)" -ne 'ms-settings:windowsupdate') { throw "restart: $($mock.links)" }
    $Ui.Run = @{ Restart = @('Beta'); From = 'plan'; Rows = @() ; Over = $true; Summary = @{} }
    function Update-RunPage { }
    if ((& $go 'restart') -ne 'run' -or $mock.links.Count -ne 1) { throw 'the run knows of the restart' }
    $Ui.Run = $null
    if ((& $go "record|$($failed.id)") -ne 'history' -or -not $Ui.HistoryRows[$failed.id].Toggle.IsChecked) { throw 'the row of the run' }
    if ((& $go 'page|history') -ne 'history') { throw 'show all' }

    if ((& $go 'update') -ne 'plan' -or (Get-StepText $Ui.Plan) -ne 'update:beta') { throw "update: $(Get-StepText $Ui.Plan)" }
    if ((& $go 'point') -ne 'plan' -or (Get-StepText $Ui.Plan) -notmatch 'script:restore-point' -or $Ui.Plan.Count -ne 2) { throw "point: $(Get-StepText $Ui.Plan)" }
    # Once more: still in the plan, once.
    if ((& $go 'point') -ne 'plan' -or $Ui.Plan.Count -ne 2) { throw 'taken out or added twice' }
    $mock.runs -eq 0 -and -not $Ui.Running
}

Check 'overview: refresh reads everything again and keeps what is being read' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun)
    $window = New-OverviewWindow
    Set-Known
    $files = @{ Handle = @{ IsCompleted = $false } }
    $Ui.FileQuery = $files
    $Ui.RecordsDue = $Ui.NeedsScan = $false
    Invoke-Click $Ui.BtnHomeRefresh
    foreach ($name in 'NeedsScan', 'RecordsDue', 'QueryDue', 'TweaksDue', 'PcDue') { if (-not $Ui[$name]) { throw "$name is not due" } }
    if ($Ui.FilesDue) { throw 'asked twice' }
    $Ui.FileQuery = $null
    if ((Get-HomeTexts 'HomeLoads') -notmatch 'Checking tweaks; Looking for updates$' -or (Get-HomeTexts 'HomeNumbers') -notlike "*$Dash|Updates*$Dash|Active*") { throw 'nothing to see' }
    # The keyboard stays on a number whose text changes.
    $probe = New-HiddenHost $window
    try {
        [void](Get-HomeButton 'page|updates').Focus()
        $Ui.QueryDue = $false
        Set-AvailableUpdates @{ 'Test.beta' = @{ Current = '1.10'; Available = '2.0' } }
        Step-Overview
        $focused = [Windows.Input.Keyboard]::FocusedElement
        $focused.Tag -eq 'page|updates' -and [Windows.Automation.AutomationProperties]::GetName($focused) -eq 'Updates: 1'
    } finally { $probe.Source.Dispose() }
}

Check 'overview: a run stops the reading, locks the actions, and everything is read after it' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun)
    $window = New-OverviewWindow
    Set-Known
    function Get-PcGraphics { Start-Sleep -Seconds 60 }
    $Ui.PcDue = $true
    Step-Overview
    if (-not $Ui.PcQuery) { throw 'not started' }
    $Ui.Pc = @{ Processor = 'CPU' }
    Start-GuiPlan -Parameters @{ Plan = @() }
    if ($Ui.PcQuery -or -not $Ui.PcDue -or $Ui.Page -ne 'run') { throw 'the query goes on' }
    Show-Page 'home'
    if ((Get-HomeTexts 'HomeLoads') -ne 'A run is in progress.|[Show progress]' -and (Get-HomeTexts 'HomeLoads') -notmatch '^A run is in progress\.\|Show progress') { throw (Get-HomeTexts 'HomeLoads') }
    if ((Get-HomeTexts 'HomeNumbers') -notlike '*2|Installed*0|Updates*0|Active*' -or $Ui.BtnHomeRefresh.IsEnabled) { throw (Get-HomeTexts 'HomeNumbers') }
    if ((Get-HomeTexts 'HomeQuick') -ne '[Use a preset]' -or (Get-HomeTexts 'HomePc') -notmatch 'CPU; Graphics\|Unknown') { throw 'known before' }
    foreach ($tag in 'update', 'point', 'preset|p') { Invoke-OverviewCommand $tag }
    Request-OverviewRefresh
    if ($Ui.Plan -or $Ui.TweaksDue) { throw 'locked actions' }
    foreach ($n in 1..3) { Step-Overview; Step-FileQuery }
    if ($Ui.PcQuery -or $Ui.FileQuery) { throw 'read beside a run' }
    Invoke-Click (Get-HomeButton 'page|run')
    if ($Ui.Page -ne 'run') { throw 'no way back to the run' }
    Show-Page 'home'
    $Ui.Running = $false
    Update-HistoryList
    Update-PlanViews
    Step-Overview
    if (-not $Ui.PcQuery -or -not $Ui.FilesDue -or -not $Ui.BtnHomeRefresh.IsEnabled) { throw 'nothing after the run' }
    # Closing stops it for good.
    Register-QueryShutdown $window
    $window.Close()
    Step-Overview
    -not $Ui.PcQuery -and -not $Ui.PcDue
}

Check 'overview: records are read for it without the slow look at the PC' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    $op = Add-SomeRun
    $window = New-OverviewWindow
    Update-HistoryList
    $Ui.FilesDue = $false
    Wait-Records
    if (-not $Ui.Records[$op.id] -or $Ui.Records[$op.id].Key -or -not $Ui.RecordsLook) { throw 'looked' }
    $record = $Ui.Records[$op.id]
    Show-Page 'history'
    Wait-Records
    # Not read twice, only looked at now.
    [object]::ReferenceEquals($record, $Ui.Records[$op.id]) -and [bool]$record.Key
}

Check 'overview: without a catalog its place is taken, and the catalog brings it' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    $catalog = $Toolbox.Manifest
    try { throw 'no answer' } catch { Set-NoCatalog $_ 6>$null }
    $window = New-OverviewWindow
    if ($Ui.Page -ne 'home' -or $Ui.NoCatalogBox.Visibility -ne 'Visible' -or $Ui.Tabs.Visibility -eq 'Visible' -or -not $Ui.NavHome.IsChecked) { throw 'the page' }
    if (-not $Ui.NavHome.IsEnabled -or $Ui.NavApps.IsEnabled) { throw 'sidebar' }
    $Ui.PcDue = $Ui.FilesDue = $Ui.RecordsDue = $true
    Step-Overview; Step-FileQuery; Step-RecordQuery
    if ($Ui.PcQuery -or $Ui.FileQuery -or $Ui.RecordQuery) { throw 'read for nothing' }
    Show-Page 'settings'
    if ($Ui.NoCatalogBox.Visibility -eq 'Visible') { throw 'settings' }
    $Ui.NavHome.IsChecked = $true
    if ($Ui.NoCatalogBox.Visibility -ne 'Visible') { throw 'back' }
    Open-Catalog $catalog
    Step-Overview
    $Ui.Page -eq 'home' -and $Ui.Tabs.Visibility -eq 'Visible' -and (Get-HomeTexts 'HomeNumbers') -like "*2|Installed*$Dash|Updates*"
}

Check 'overview: it renders uncut in every state, size, theme and language' {
    $Toolbox = New-ShownWindow
    . $OverviewMocks
    $env:COMPUTERNAME, $computer = 'DESKTOP-ROMAN', $env:COMPUTERNAME
    try {
        $have = 0
        foreach ($app in $Toolbox.Manifest.apps) { $app.installed = -not (Test-Debloat $app) -and $have++ -lt 25; $app.installedVersion = '1.0' }
        $runs = {
            [void](Add-SomeRun 'Gaming rig' ([DateTime]'2026-12-20 19:05'))
            [void](Add-SomeRun 'Install 1 app, Update 2 apps, Apply 14 tweaks, Run 3 scripts' ([DateTime]::Today.AddDays(-1).AddHours(18)) @('ok', 'failed') 'failed')
            [void](Add-SomeRun 'Fresh install' ([DateTime]::Today.AddMinutes(1)))
        }
        & $runs
        $window = New-OverviewWindow
        $n = 0
        $states = @{}
        foreach ($tweak in $Toolbox.Manifest.tweaks) { $states[$tweak.id] = @('on', 'off', 'off')[$n++ % 3] }
        $files = @(1..3 | ForEach-Object { @{ Kind = 'apps'; Path = "x$_"; Computer = 'x'; State = 'ok'; Created = [DateTime]::Today } })
        $drives = @(@{ Name = 'C:'; Size = 930GB; Free = 412GB }, @{ Name = 'D:'; Size = 1860GB; Free = 88GB })
        $pc = @{ Drives = $drives; Processor = 'AMD Ryzen 7 7800X3D'; Graphics = 'NVIDIA GeForce RTX 4070'; Memory = 31.7GB }
        $long = @{ Drives = @(@{ Name = 'C:'; Size = 930GB; Free = 3GB }, @{ Name = 'D:'; Size = 18600GB; Free = 12345GB }); Memory = 64GB
                   Processor = 'Intel Core Ultra 9 285K with a name that goes on and on'; Graphics = "AMD Radeon 780M Graphics`nNVIDIA GeForce RTX 5070 Laptop GPU" }
        $aged = @{ Items = @(@{ Name = 'x'; Created = [DateTime]::Today.AddDays(-41) }, @{ Name = 'y'; Created = $null }, @{ Name = 'z'; Created = $null }); Error = '' }
        $updates = @{ 'Git.Git' = @{ Current = '1'; Available = '2' }; '7zip.7zip' = @{ Current = '1'; Available = '2' }; 'Brave.Brave' = @{ Current = '1'; Available = '2' } }
        $full = {
            Set-AvailableUpdates $updates
            $Ui.RestartPending.Visibility = 'Visible'
            Set-Known @{ TweakStates = $states; Points = $aged; Files = $files; Pc = $pc }
        }
        $extra = { param($On) foreach ($app in @($Toolbox.Manifest.apps | Where-Object { Test-Debloat $_ } | Select-Object -First 4)) { $app.installed = $On } }
        $views = [ordered]@{
            full    = $full
            all     = { & $extra $true; & $full; Set-Known @{ TweakStates = $states; Points = @{ Items = @(); Error = 'off' }; Files = $files; Pc = $long } }
            loading = { & $full; $Ui.QueryDue = $Ui.TweaksDue = $true; Update-Overview }
            failed  = { & $full; $Ui.UpdateFailed = $true; Update-Overview }
            unread  = { & $full; foreach ($app in $Toolbox.Manifest.apps) { if (Test-Debloat $app) { $app.wasHere = $app.installed; $app.installed = $null } }; Update-AppList; Update-Overview }
            calm    = { [void](Add-SomeRun 'Dev machine' ([DateTime]::Now)); $Ui.RecordsDue = $true; Set-Known @{ TweakStates = $states; Files = $files; Pc = $pc } }
            offline = { & $full; $Ui.Online = $false; Update-CatalogStatus; Update-Overview }
            run     = { & $full; $Ui.Running = $true; $Ui.Run = @{ Rows = @() }; Update-PlanViews; Update-Overview }
            fresh   = {
                Get-ChildItem $Toolbox.HistoryDir | Remove-Item
                foreach ($app in $Toolbox.Manifest.apps) { $app.wasHere = $app.installed; $app.installed = $false }
                & $extra $true
                $Ui.RecordsDue = $true
                Set-Known @{ Points = @{ Items = @(); Error = '' }; Pc = @{ Drives = @(@{ Name = 'C:'; Size = 930GB; Free = 884GB }); Processor = $pc.Processor; Graphics = $pc.Graphics; Memory = $pc.Memory } }
            }
        }
        $reset = {
            foreach ($app in $Toolbox.Manifest.apps) { if ($app.ContainsKey('wasHere')) { $app.installed = $app.wasHere; $app.Remove('wasHere') } }
            & $extra $false
            Get-ChildItem $Toolbox.HistoryDir | Remove-Item
            & $runs
            $Ui.Running = $false; $Ui.Run = $null; $Ui.UpdateFailed = $false; $Ui.Online = $true; $Ui.QueryDue = $Ui.TweaksDue = $false; $Ui.RecordsDue = $true
            $Ui.RestartPending.Visibility = 'Collapsed'
            Set-AvailableUpdates @{}
            Update-CatalogStatus
            Update-PlanViews
        }
        $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
        New-Item -ItemType Directory -Path $shots -Force | Out-Null
        $bad = @()
        $navigate = ${function:Update-Navigation}
        foreach ($language in 'en', 'sk') {
            Set-WindowLanguage $language
            foreach ($shape in @(1280, 800, $false), @(960, 640, $false), @(960, 640, $true)) {
                # A hidden window is laid out wider in between, which would close the open sidebar.
                function Update-Navigation { & $navigate -Width $shape[0] }
                foreach ($view in $views.Keys) {
                    if ($shape[2] -and $view -notin 'full', 'all', 'fresh') { continue }
                    & $reset
                    Show-Page 'home'
                    [void](& $views[$view])
                    Update-Navigation
                    $Ui.NavPeek = $shape[2]
                    Update-Navigation
                    # Laid out before the colours change, see the pages test in window-tests.ps1.
                    Save-WindowImage $window $shape[0] $shape[1] (Join-Path $Toolbox.DataDir 'probe.png')
                    foreach ($theme in $(if ($shape[2]) { 'dark' } else { 'dark', 'light' })) {
                        Set-WindowTheme $theme
                        $peek = if ($shape[2]) { '-peek' }
                        $file = Join-Path $shots ('overview-{0}-{1}-{2}-{3}x{4}{5}.png' -f $view, $language, $theme, $shape[0], $shape[1], $peek)
                        Save-WindowImage $window $shape[0] $shape[1] $file
                        foreach ($problem in Find-LayoutProblems $window) { $bad += "$view $language $theme $($shape[0])${peek}: $problem" }
                    }
                    if ([Windows.Controls.Grid]::GetColumn($Ui.HomePcBox) -ne [int](-not $shape[2])) { $bad += "columns at $($shape[0])$peek" }
                    # The lower half too.
                    if ($shape[0] -eq 960) {
                        $Ui.HomeScroll.ScrollToBottom()
                        Save-WindowImage $window $shape[0] $shape[1] ($file -replace '\.png$', '-end.png')
                        foreach ($problem in Find-LayoutProblems $window) { $bad += "$view $language end$($peek): $problem" }
                        $Ui.HomeScroll.ScrollToTop()
                    }
                }
            }
        }
        $Toolbox.BaseUrl = 'https://tools.example.com'
        try { throw 'no answer' } catch { Set-NoCatalog $_ 6>$null }
        function Update-Navigation { & $navigate -Width $shape[0] }
        $window = New-OverviewWindow
        foreach ($shape in @(1280, 800), @(960, 640)) {
            Update-Navigation
            Save-WindowImage $window $shape[0] $shape[1] (Join-Path $Toolbox.DataDir 'probe.png')
            foreach ($theme in 'dark', 'light') {
                Set-WindowTheme $theme
                Save-WindowImage $window $shape[0] $shape[1] (Join-Path $shots ('overview-nocatalog-en-{0}-{1}x{2}.png' -f $theme, $shape[0], $shape[1]))
                foreach ($problem in Find-LayoutProblems $window) { $bad += "nocatalog $($shape[0]): $problem" }
            }
        }
        if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
        $true
    } finally { $env:COMPUTERNAME = $computer }
}

Check 'overview: unread Store apps and a failed update check are not fine' {
    $Toolbox = New-ListSandbox
    . $OverviewMocks
    [void](Add-SomeRun)
    $window = New-OverviewWindow
    $byId = Get-PlanAppIndex $Toolbox.Manifest.apps
    Set-AvailableUpdates @{}
    Set-Known
    # Only a preinstalled one unknown: the others are still counted.
    $byId['echo'].installed = $null
    Update-AppList
    Step-Overview
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; The list of Store apps could not be read; System tweaks; Updates'
    if ((Get-HomeTexts 'HomeNumbers') -notlike '*2|Installed*') { throw (Get-HomeTexts 'HomeNumbers') }
    Assert-Same (Get-HomeTexts 'HomeAttention') '[1 preinstalled app|Delta]'
    $byId['delta'].installed = $null
    $byId['gamma'].installed = $null
    Update-AppList
    Step-Overview
    if ((Get-HomeTexts 'HomeNumbers') -notlike "*$Dash|Installed*") { throw (Get-HomeTexts 'HomeNumbers') }
    Assert-Same (Get-HomeTexts 'HomeAttention') 'Nothing else to report'
    foreach ($id in 'delta', 'echo', 'gamma') { $byId[$id].installed = $false }
    Update-AppList
    Step-Overview
    Assert-Same (Get-HomeTexts 'HomeAttention') 'Everything is fine'
    # A check that fails repaints the page.
    function Start-UpdateQuery {
        $shell = [powershell]::Create().AddScript('')
        @{ State = @{ Stop = $false; Text = ''; Error = 'winget failed' }; Shell = $shell; Handle = $shell.BeginInvoke() }
    }
    $Ui.QueryDue = $true
    Step-UpdateQuery
    Wait-For { $Ui.Query.Handle.IsCompleted }
    Step-UpdateQuery
    Step-Overview
    Assert-Same (Get-HomeTexts 'HomeAttention') 'Nothing else to report'
    Assert-Same (Get-HomeTexts 'HomeLoads') 'Catalog; 2 installed apps; System tweaks; Updates could not be checked'
    $true
}
