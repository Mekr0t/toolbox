# The lists of the window: apps, updates, tweaks, scripts and the detail panel.
# Part of smoke-test.ps1, group 'window-lists'; uses the helpers of app-tests.ps1
# and window-tests.ps1. winget and the tweak detection are stand-ins.

$TinyPng = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg=='

function New-ListSandbox {
    # A small catalog in which every state occurs.
    $new = {
        param($Id, $Name, $Category)
        @{ id = $Id; name = $Name; category = $Category; description = "About $Name"
           install = @(@{ type = 'winget'; id = "Test.$Id" }, @{ type = 'choco'; id = $Id }) }
    }
    $alpha = & $new 'alpha' 'Alpha' 'Utilities'
    $alpha.installed = $true; $alpha.installedVersion = '1.9'; $alpha.link = 'https://example.com/alpha'
    $beta = & $new 'beta' 'Beta' 'Media'
    $beta.installed = $true; $beta.installedVersion = '1.10'
    $gamma = & $new 'gamma' 'Gamma' 'Media'
    $gamma.installed = $false; $gamma.requires = @('alpha')
    $delta = @{ id = 'delta'; name = 'Delta'; category = 'Debloat'; installed = $true; uninstall = @(@{ type = 'appx'; id = 'x' }) }
    $echo = @{ id = 'echo'; name = 'Echo'; category = 'Debloat'; installed = $false; uninstall = @(@{ type = 'appx'; id = 'y' }) }

    $tweak = {
        param($Id, $Category, $Risk, $Restart)
        @{ id = $Id; name = "Tweak $Id"; category = $Category; description = "Does $Id"; risk = $Risk; restart = $Restart
           states = @{ off = 'Hidden'; on = 'Visible' }
           registry = @(@{ path = "HKCU:\Software\ToolboxTest\$Id"; name = 'Value'; type = 'DWord'; value = 1 }) }
    }
    $copy = New-Sandbox
    $texts = (Get-ToolboxManifest).texts
    $copy.Manifest = @{
        texts   = $texts
        apps    = @($gamma, $alpha, $delta, $beta, $echo)
        tweaks  = @((& $tweak 't1' 'Privacy' 'low' 'no'), (& $tweak 't2' 'Performance' 'advanced' 'signout'),
                    (& $tweak 't3' 'Explorer' 'high' 'explorer'), (& $tweak 't4' 'Explorer' 'low' 'yes'))
        scripts = @(@{ id = 's1'; name = 'Script one'; category = 'Backup'; description = 'First'; risk = 'low'; restart = 'no'
                       reversible = 'unneeded'; run = 'payloads/one.ps1' },
                    @{ id = 's2'; name = 'Script two'; category = 'Maintenance'; description = 'Second'; risk = 'high'; restart = 'yes'
                       reversible = 'partly'; run = 'payloads/two.ps1' })
        presets = @(@{ id = 'p'; name = 'My preset'; apps = @('alpha'); tweaks = @('t2'); scripts = @('s1') })
        icons   = @{ alpha = $TinyPng; beta = 'not base64 !'
                     gamma = [Convert]::ToBase64String([byte[]](0x89, 0x50, 0x4E, 0x47) + [byte[]](1..40 | ForEach-Object { 0 })) }
    }
    $copy.Manifest.tweaks[1].services = @(@{ name = 'FakeSvc'; startup = 'Disabled' })
    $copy.Manifest.tweaks[1].tasks = @('\Fake\Task')
    $copy.Manifest.tweaks[1].apply = 'payloads/apply.ps1'
    $copy
}

function Get-ListRow {
    param([string] $Id, [string] $Kind = 'apps')
    @($Rows[$Kind] | Where-Object { $_.Id -eq $Id })[0]
}

function Get-ShownIds {
    # The visible apps in the order on screen.
    @(foreach ($child in $Ui.AppsPanel.Children) {
        if ($child.Visibility -ne 'Visible') { continue }
        ($Rows['apps'] | Where-Object { $_.Root -eq $child }).Id
    }) -join ' '
}

function Get-ShownItems {
    param([string] $Kind)
    @($Rows[$Kind] | Where-Object { $_.Root.Visibility -eq 'Visible' } | ForEach-Object { $_.Id }) -join ' '
}

function Get-Buttons {
    # The action buttons that are offered, as they read.
    param([string[]] $Names = @('BtnInstall', 'BtnUpdate', 'BtnUninstall', 'BtnUpdateAll', 'BtnAppsNone'))
    @($Names | Where-Object { $Ui[$_].Visibility -eq 'Visible' } | ForEach-Object { $Ui[$_].Content }) -join ', '
}

function Get-PanelTexts {
    # Every text of the detail panel or of an opened row, in order.
    param($Node)
    if ($Node -is [Windows.Controls.TextBlock]) { $Node.Text; return }
    if ($Node -is [Windows.Controls.TextBox]) { $Node.Text; return }
    if ($Node -is [Windows.Controls.Button] -and $Node.Content -is [string]) { $Node.Content; return }
    foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($Node)) {
        if ($child -is [Windows.DependencyObject]) { Get-PanelTexts $child }
    }
}

function Get-DetailText { @(Get-PanelTexts $Ui.DetailPanel) -join '|' }

function Get-DetailCommands {
    @($Ui.DetailPanel.Children[1].Children | ForEach-Object { $_.Tag }) -join ' '
}

function New-ListWindow {
    # -> the window with one update to show.
    $window = New-TestWindow
    Set-AvailableUpdates @{ 'Test.beta' = @{ Current = '1.10'; Available = '2.0' } }
    $window
}

Check 'window-lists: nothing is ticked at start, and the rows say what is so' {
    $Toolbox = New-ListSandbox
    $Toolbox.Manifest.apps[0].default = $true
    $Toolbox.Manifest.tweaks[0].default = $true
    $window = New-ListWindow
    foreach ($kind in 'apps', 'tweaks', 'scripts') { if (Get-Checked $kind) { throw "ticked $kind" } }
    $got = @($Rows['apps'] | ForEach-Object { '{0}:{1}/{2}/{3}' -f $_.Id, $_.Version.Text, $_.Available.Text, $_.State.Text }) -join ';'
    $dash = [string][char]0x2014
    $want = "alpha:1.9/$dash/Up to date;beta:1.10/2.0/New version;delta:$dash/$dash/Preinstalled;" +
            "echo:$dash/$dash/Not on this PC;gamma:$dash/$dash/Not installed"
    if ($got -ne $want) { throw $got }
    (Get-ShownIds) -eq 'alpha beta gamma' -and $Ui.AppsCount.Text -eq 'Showing 3' -and (Get-Buttons) -eq ''
}

Check 'window-lists: chips, category and search combine' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $case = {
        param($Chip, $Want)
        $Ui[$Chip].IsChecked = $true
        if ((Get-ShownIds) -ne $Want) { throw "$Chip : $(Get-ShownIds)" }
    }
    & $case 'ChipInstalled' 'alpha beta'
    & $case 'ChipMissing' 'gamma'
    & $case 'ChipFavourites' ''
    if ($Ui.AppsEmpty.Visibility -ne 'Visible' -or $Ui.AppsEmpty.Text -ne 'Nothing matches the search or filter.') { throw 'no empty text' }
    & $case 'ChipPreinstalled' 'delta echo'
    if ($Ui.CategoryBox.IsEnabled) { throw 'a category cannot narrow the preinstalled ones' }
    & $case 'ChipAll' 'alpha beta gamma'

    if ((@($Ui.CategoryBox.Items | ForEach-Object { $_.Content }) -join ',') -ne 'All categories,Media,Utilities') { throw 'categories' }
    $Ui.CategoryBox.SelectedIndex = 1
    if ((Get-ShownIds) -ne 'beta gamma') { throw "category: $(Get-ShownIds)" }
    & $case 'ChipInstalled' 'beta'
    $Ui.SearchBox.Text = 'gamma'
    if ((Get-ShownIds) -ne '') { throw "search and chip: $(Get-ShownIds)" }
    & $case 'ChipAll' 'gamma'
    $Ui.CategoryBox.SelectedIndex = 0
    $Ui.SearchBox.Text = ''

    # The chip of the ticked ones is there while something is ticked.
    if ($Ui.ChipSelected.Visibility -ne 'Collapsed') { throw 'selected chip without ticks' }
    (Get-ListRow 'gamma').Cb.IsChecked = $true
    (Get-ListRow 'delta').Cb.IsChecked = $true
    if ($Ui.ChipSelected.Visibility -ne 'Visible' -or $Ui.ChipSelected.Content -ne 'Selected 2') { throw 'selected chip' }
    & $case 'ChipSelected' 'delta gamma'
    (Get-ListRow 'delta').Cb.IsChecked = $false
    if ((Get-ShownIds) -ne 'gamma') { throw "after an untick: $(Get-ShownIds)" }
    Invoke-Click $Ui.BtnAppsNone
    $Ui.ChipAll.IsChecked -and (Get-ShownIds) -eq 'alpha beta gamma'
}

Check 'window-lists: columns sort both ways, numbers as numbers' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $arrow = { $Ui.SortName.Content.Children[1].Visibility }
    if ((& $arrow) -ne 'Visible') { throw 'no arrow at start' }
    $case = {
        param($Button, $Want, $Name)
        Invoke-Click $Ui[$Button]
        if ((Get-ShownIds) -ne $Want) { throw "$Button : $(Get-ShownIds)" }
        $said = [Windows.Automation.AutomationProperties]::GetName($Ui[$Button])
        if ($said -ne $Name) { throw "name: $said" }
    }
    & $case 'SortName' 'gamma beta alpha' 'App, sorted descending'
    & $case 'SortName' 'alpha beta gamma' 'App, sorted ascending'
    # 1.9 comes before 1.10; no version comes last.
    & $case 'SortVersion' 'alpha beta gamma' 'Version, sorted ascending'
    & $case 'SortVersion' 'gamma beta alpha' 'Version, sorted descending'
    & $case 'SortAvailable' 'beta alpha gamma' 'Available, sorted ascending'
    & $case 'SortState' 'beta alpha gamma' 'State, sorted ascending'
    if ((& $arrow) -ne 'Hidden') { throw 'two arrows' }
    # A new fact moves the row.
    Set-AvailableUpdates @{ 'Test.alpha' = @{ Current = '1.9'; Available = '3' } }
    if ((Get-ShownIds) -ne 'alpha beta gamma') { throw "after updates: $(Get-ShownIds)" }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Invoke-Click $Ui.SortName
    $Ui.SearchBox.Text = 'a'
    $Ui.SearchBox.Text = ''
    $watch.ElapsedMilliseconds -lt 500
}

Check 'window-lists: only the actions that fit, for exactly those apps' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $tick = { param($Ids) foreach ($row in $Rows['apps']) { $row.Cb.IsChecked = $Ids -contains $row.Id } }
    $all = 'BtnInstall', 'BtnUpdate', 'BtnUninstall', 'BtnAppsNone'

    & $tick 'gamma'
    if ((Get-Buttons) -ne 'Install 1, Clear selection' -or $Ui.AppsCount.Text -ne 'Selected 1. Add to plan:') { throw "gamma: $(Get-Buttons)" }
    & $tick 'echo'
    if ((Get-Buttons) -ne 'Clear selection' -or $Ui.AppsCount.Text -ne 'Selected 1') { throw "absent preinstalled: $(Get-Buttons)" }
    & $tick 'delta'
    if ((Get-Buttons) -ne 'Uninstall 1, Clear selection') { throw "present preinstalled: $(Get-Buttons)" }
    & $tick 'alpha', 'beta', 'gamma', 'delta', 'echo'
    if ((Get-Buttons) -ne 'Install 1, Update 1, Uninstall 3, Clear selection') { throw "all: $(Get-Buttons)" }
    $want = @{ BtnInstall = 'install:gamma'; BtnUpdate = 'update:beta'; BtnUninstall = 'uninstall:alpha uninstall:beta uninstall:delta' }
    foreach ($name in $want.Keys) {
        Set-GuiPlan
        & $tick 'alpha', 'beta', 'gamma', 'delta', 'echo'
        Invoke-Click $Ui[$name]
        if ((Get-StepText $Ui.Plan) -ne $want[$name]) { throw "$name : $(Get-StepText $Ui.Plan)" }
    }
    Set-GuiPlan
    # The box of the header ticks what is shown, and only that.
    & $tick @()
    $Ui.AppsAll.IsChecked = $true
    if ((@(Get-Checked 'apps' | ForEach-Object { $_.id }) -join ' ') -ne 'alpha beta gamma' -or -not $Ui.AppsAll.IsChecked) { throw 'tick all' }
    $Ui.AppsAll.IsChecked = $false
    -not (Get-Checked 'apps')
}

Check 'window-lists: the Updates page, its badge and what it says when empty' {
    $Toolbox = New-ListSandbox
    $window = New-TestWindow
    function Start-VersionQuery { }
    if ($Ui.NavUpdatesBadge.Visibility -ne 'Collapsed') { throw 'badge without updates' }
    Show-Page 'updates'
    $Ui.QueryDue = $true; Update-Filter
    if ($Ui.AppsEmpty.Text -ne 'Looking for updates') { throw "looking: $($Ui.AppsEmpty.Text)" }
    $Ui.QueryDue = $false; Update-Filter
    if ($Ui.AppsEmpty.Text -ne 'Everything is up to date') { throw "none: $($Ui.AppsEmpty.Text)" }
    $Ui.UpdateFailed = $true; Update-Filter
    if ($Ui.AppsEmpty.Text -ne 'Updates could not be checked') { throw 'a failed check claims all is well' }
    $Ui.UpdateFailed = $false

    # Ticked on the Apps page, and not shown here: nothing is offered for it,
    # not even to clear it.
    (Get-ListRow 'alpha').Cb.IsChecked = $true
    if ((Get-Buttons) -ne '' -or $Ui.AppsCount.Text -ne 'Showing 0') { throw "no updates: $(Get-Buttons) $($Ui.AppsCount.Text)" }
    Set-AvailableUpdates @{ 'Test.beta' = @{ Current = '1.10'; Available = '2.0' } }
    if ($Ui.NavUpdatesBadge.Text -ne '1' -or $Ui.NavUpdatesBadge.Visibility -ne 'Visible' -or
        [Windows.Automation.AutomationProperties]::GetName($Ui.NavUpdates) -ne 'Updates, 1') { throw 'badge' }
    if ($Ui.UpdatesTab.Content -ne $Ui.AppsView -or (Get-ShownIds) -ne 'beta' -or $Ui.AppChips.Visibility -eq 'Visible' -or
        $Ui.AppsEmpty.Visibility -ne 'Collapsed') { throw "page: $(Get-ShownIds)" }
    if ((Get-Buttons) -ne 'Update all (1)' -or $Ui.AppsCount.Text -ne 'Showing 1') { throw "buttons: $(Get-Buttons)" }
    Invoke-Click $Ui.BtnUpdateAll
    if ((Get-StepText $Ui.Plan) -ne 'update:beta' -or (Get-Buttons) -ne '') { throw "all: $(Get-StepText $Ui.Plan) $(Get-Buttons)" }
    Set-GuiPlan
    (Get-ListRow 'beta').Cb.IsChecked = $true
    if ((Get-Buttons) -ne 'Update 1, Uninstall 1, Clear selection' -or $Ui.AppsCount.Text -ne 'Selected 1. Add to plan:') { throw "ticked: $(Get-Buttons)" }
    # A search hides the row, not the tick.
    $Ui.SearchBox.Text = 'nothing like it'
    if ($Ui.AppsCount.Text -ne 'Selected 1. Add to plan:' -or (Get-Buttons) -ne 'Update 1, Uninstall 1, Clear selection') { throw "searched: $(Get-Buttons)" }
    $Ui.SearchBox.Text = ''
    # Clearing here leaves the ticks of the Apps page alone.
    Invoke-Click $Ui.BtnAppsNone
    if ((@(Get-Checked 'apps' | ForEach-Object { $_.id }) -join ' ') -ne 'alpha' -or (Get-Buttons) -ne 'Update all (1)') { throw "cleared: $(Get-Buttons)" }
    Show-Page 'apps'
    if ($Ui.AppsCount.Text -ne 'Selected 1. Add to plan:' -or (Get-Buttons) -ne 'Uninstall 1, Clear selection') { throw "back: $(Get-Buttons)" }
    # The panel follows only for an app that Updates lists as well.
    foreach ($case in @('beta', 'beta'), @('gamma', '')) {
        Invoke-Click (Get-ListRow $case[0]).Name
        if ($Ui.DetailId -ne $case[0]) { throw "the panel of $($case[0]) did not open" }
        Show-Page 'updates'
        if ([string]$Ui.DetailId -ne $case[1]) { throw "on Updates the panel shows '$($Ui.DetailId)' for $($case[0])" }
        Close-Detail
        Show-Page 'apps'
    }
    if ((Get-ListRow 'beta').State.Parent.ToolTip -ne (Get-ListRow 'beta').State.Text) { throw 'the state icon has no tooltip' }
    $Ui.AppsTab.Content -eq $Ui.AppsView -and (Get-ShownIds) -eq 'alpha beta gamma' -and $Ui.AppChips.Visibility -eq 'Visible' -and
        $Ui.ChipAll.IsChecked
}

Check 'window-lists: the detail panel shows the fields and actions of one app' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $mock = @{}
    function Start-VersionQuery { }
    function Open-WebLink { param($Url) $mock.url = $Url }

    Invoke-Click (Get-ListRow 'beta').Name
    if ($Ui.DetailPane.Visibility -ne 'Visible' -or $Ui.SortAvailable.Visibility -ne 'Collapsed' -or
        (Get-ListRow 'beta').Version.Text -ne "1.10 $([char]0x2192)$([char]0x00A0)2.0") { throw 'the list did not make room' }
    $text = Get-DetailText
    foreach ($part in 'Beta|About Beta', 'Version|1.10', 'Available version|2.0', 'Source|winget: Test.beta',
                      'Fallback source|choco: beta', 'Category|Media', 'Dependencies|None', 'ID|beta') {
        if (-not $text.Contains($part)) { throw "beta lacks $part : $text" }
    }
    if ((Get-DetailCommands) -ne 'update reinstall uninstall' -or $text -match 'Web page') { throw "beta: $(Get-DetailCommands)" }
    foreach ($case in @(@('update', 'update:beta', $false), @('reinstall', 'install:beta', $true), @('uninstall', 'uninstall:beta', $false))) {
        Invoke-Click @($Ui.DetailPanel.Children[1].Children | Where-Object { $_.Tag -eq $case[0] })[0]
        if ((Get-StepText $Ui.Plan) -ne $case[1] -or [bool]$Ui.Plan[0].Reinstall -ne $case[2]) { throw "$($case[0]): $(Get-StepText $Ui.Plan)" }
    }

    Open-Detail 'alpha'
    $text = Get-DetailText
    if ((Get-DetailCommands) -ne 'reinstall uninstall' -or -not $text.Contains('Web page|')) { throw "alpha: $(Get-DetailCommands) $text" }
    $link = @($Ui.DetailPanel.Children | Where-Object { $_ -is [Windows.Controls.Border] -and $_.Child.Children[1].Tag -eq 'link' })[0]
    Invoke-Click $link.Child.Children[1]
    if ($mock.url -ne 'https://example.com/alpha') { throw "link: $($mock.url)" }
    foreach ($bad in 'file:///c:/x.exe', 'calc.exe', 'javascript:1') {
        if (Get-WebLink @{ link = $bad }) { throw "link accepted: $bad" }
    }

    Open-Detail 'gamma'
    $text = Get-DetailText
    if ((Get-DetailCommands) -ne 'install' -or -not $text.Contains('Dependencies|Alpha, added automatically') -or
        -not $text.Contains('Version|Not installed')) { throw "gamma: $text" }
    Open-Detail 'echo'
    if ((Get-DetailCommands) -ne '') { throw 'an absent preinstalled app offers something' }
    Open-Detail 'delta'
    if ((Get-DetailCommands) -ne 'uninstall') { throw 'preinstalled' }
    Set-Busy $true
    $enabled = @($Ui.DetailPanel.Children[1].Children | Where-Object { $_.IsEnabled }).Count
    Set-Busy $false
    if ($enabled) { throw 'an action is offered during a run' }

    # The name again, or the close button, closes it.
    Invoke-Click (Get-ListRow 'delta').Name
    if ($Ui.DetailPane.Visibility -ne 'Collapsed' -or $Ui.SortAvailable.Visibility -ne 'Visible') { throw 'did not close' }
    Open-Detail 'beta'
    $close = @($Ui.DetailPanel.Children[0].Children | Where-Object { $_.Tag -eq 'close' })[0]
    Invoke-Click $close
    $Ui.DetailPane.Visibility -eq 'Collapsed' -and -not $Ui.DetailId -and (Get-ListRow 'beta').Version.Text -eq '1.10'
}

Check 'window-lists: favourites are saved, restored and filtered, and hostile lists are ignored' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    function Start-VersionQuery { }
    Open-Detail 'beta'
    $star = { @($Ui.DetailPanel.Children[0].Children | Where-Object { $_.Tag -eq 'star' })[0] }
    if ((& $star).IsChecked) { throw 'a star at start' }
    (& $star).IsChecked = $true
    if (-not (& $star).IsChecked -or ((Read-SavedSettings).favourites -join ',') -ne 'beta') { throw 'not saved' }
    Close-Detail
    $window = New-ListWindow
    $Ui.ChipFavourites.IsChecked = $true
    if ((Get-ShownIds) -ne 'beta') { throw "filter: $(Get-ShownIds)" }
    Open-Detail 'beta'
    (& $star).IsChecked = $false
    if ((Get-ShownIds) -ne '' -or (Read-SavedSettings).favourites.Count) { throw 'not removed' }

    $hostile = @('ok-1', 'ok-1', "newline`n", 'Bad', '../x', ('a' * 65), 7, $null, 'a b', ('b' * 64)) + @(1..300 | ForEach-Object { "app$_" })
    [IO.File]::WriteAllText($Toolbox.SettingsFile, (ConvertTo-Json -InputObject @{ favourites = $hostile; theme = 'light' }))
    Read-Settings
    if ($Settings.favourites.Count -ne 200 -or $Settings.favourites[0] -ne 'ok-1' -or $Settings.favourites[1] -ne ('b' * 64) -or
        $Settings.theme -ne 'light') { throw "read $($Settings.favourites.Count): $($Settings.favourites[0..2] -join ',')" }
    foreach ($bad in '{"favourites":"beta"}', '{"favourites":{"a":1}}', '{"favourites":null}', 'junk') {
        [IO.File]::WriteAllText($Toolbox.SettingsFile, $bad)
        Read-Settings
        if ($Settings.favourites.Count) { throw "accepted $bad" }
    }
    # One entry stays a list in the file.
    Set-Favourite 'alpha' $true
    ([IO.File]::ReadAllText($Toolbox.SettingsFile) -replace '\s', '').Contains('"favourites":["alpha"]')
}

Check 'window-lists: icons, initials, and a broken icon falls back to initials' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    if ((Get-ListRow 'alpha').Icon.Child -isnot [Windows.Controls.Image]) { throw 'no icon' }
    foreach ($pair in @(@('beta', 'Be'), @('gamma', 'Ga'), @('delta', 'De'))) {
        $child = (Get-ListRow $pair[0]).Icon.Child
        if ($child -isnot [Windows.Controls.TextBlock] -or $child.Text -ne $pair[1]) { throw "initials of $($pair[0])" }
    }
    # A huge picture is not even decoded.
    $bytes = [Convert]::FromBase64String($TinyPng)
    $bytes[17] = 1
    $Toolbox.Manifest.icons.huge = [Convert]::ToBase64String($bytes)
    $Toolbox.Manifest.icons.text = 7
    -not (Get-IconImage 'huge') -and -not (Get-IconImage 'text') -and (Get-Initials '7-Zip') -eq '7Z' -and (Get-Initials '') -eq ''
}

Check 'window-lists: the version of an app is asked in the background, once' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $table = "Nazov  ID          Verzia`n---------------------`nGamma  Test.gamma  3.4.5  winget"
    if ((ConvertFrom-WingetSearch $table 'Test.gamma') -ne '3.4.5' -or (ConvertFrom-WingetSearch $table 'Test.gam') -or
        (ConvertFrom-WingetSearch 'No package found matching input criteria.' 'Test.gamma')) { throw 'parser' }

    $start = Get-Command Start-UpdateQuery
    $mock = @{ starts = 0; args = "-NoProfile -Command `"'Gamma  Test.gamma  3.4.5  winget'`"" }
    function Start-VersionQuery { param($Id) $mock.starts++; & $start -Path $PowerShellExe -Arguments $mock.args }
    $done = { Wait-For { Step-VersionQuery; -not $Ui.VersionQuery } }

    Open-Detail 'alpha'   # installed: nothing to ask
    if ($Ui.VersionQuery -or $mock.starts) { throw 'asked for an installed app' }
    Open-Detail 'gamma'
    if (-not $Ui.VersionQuery -or -not (Get-DetailText).Contains('Available version|Asking winget')) { throw "asking: $(Get-DetailText)" }
    & $done
    if (-not (Get-DetailText).Contains('Available version|3.4.5')) { throw "answer: $(Get-DetailText)" }
    Close-Detail; Open-Detail 'gamma'
    if ($mock.starts -ne 1 -or -not (Get-DetailText).Contains('|3.4.5')) { throw 'not cached' }

    Close-Detail
    $Ui.Versions.Clear()
    $mock.args = '-NoProfile -Command exit 9'
    Open-Detail 'gamma'
    & $done
    Step-VersionQuery
    if ($mock.starts -ne 2 -or -not (Get-DetailText).Contains("Available version|$([char]0x2014)")) { throw "failure: $($mock.starts) $(Get-DetailText)" }

    # Stopped before a run, not started during it, asked again after it.
    Close-Detail
    $mock.args = '-NoProfile -Command Start-Sleep 60'
    function Start-ToolboxPlan { $true }
    function Set-Busy { param($Busy) $Ui.Running = $Busy }
    Open-Detail 'gamma'
    Wait-For { $Ui.VersionQuery.State.Process }
    $query = $Ui.VersionQuery
    $process = $query.State.Process
    Start-GuiPlan -Parameters @{ Plan = @() }
    if ($Ui.VersionQuery -or -not $query.State.Stop) { throw 'a run did not stop it' }
    Wait-For { Clear-StoppedQueries; -not $Sync.StoppedQueries }
    Step-VersionQuery
    if ($Ui.VersionQuery -or -not $process.HasExited) { throw 'asked beside a run' }
    $Ui.Running = $false
    Step-VersionQuery
    if (-not $Ui.VersionQuery) { throw 'not asked again' }
    Wait-For { $Ui.VersionQuery.State.Process }
    $process = $Ui.VersionQuery.State.Process
    Register-QueryShutdown $window
    $window.Close()
    Close-UpdateQueries
    -not $Ui.VersionQuery -and $process.HasExited -and -not $Sync.StoppedQueries
}

Check 'window-lists: tweak states are read in the background and never beside a run' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    function Get-TweakState {
        param($Tweak)
        Start-Sleep -Milliseconds 100
        switch ($Tweak.id) { 't1' { 'on' } 't2' { 'off' } 't3' { 'partly' } }
    }
    $now = { @($Rows['tweaks'] | Sort-Object { $_.Id } | ForEach-Object { $_.Desc.Text }) -join ';' }
    Show-Page 'tweaks'
    if ((& $now) -ne 'Checking;Checking;Checking;Checking' -or $Ui.PageSub.Text -ne '4 tweaks') { throw "start: $(& $now)" }
    $Ui.TweaksDue = $true
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Step-TweakQuery
    if ($watch.ElapsedMilliseconds -gt 300) { throw "the window waited $($watch.ElapsedMilliseconds) ms" }
    Wait-For { Step-TweakQuery; -not $Ui.TweakQuery }
    if ((& $now) -ne 'Now: Visible;Now: Hidden;Now: Partly set;Now: Unknown' -or $Ui.PageSub.Text -ne '1 of 4 on') { throw (& $now) }

    # A run stops the query, and what it changes is read again afterwards.
    function Start-ToolboxPlan { $true }
    function Set-Busy { param($Busy) $Ui.Running = $Busy }
    $Ui.TweaksDue = $true
    Step-TweakQuery
    $query = $Ui.TweakQuery
    Start-GuiPlan -Parameters @{ Plan = @(Step-Of 'tweak' (Get-ListRow 't2' 'tweaks').Cb.Tag) }
    if ($Ui.TweakQuery -or -not $query.State.Stop -or -not $Ui.TweaksDue -or $Sync.StoppedQueries.Count -ne 1) { throw 'not stopped' }
    if ((Get-ListRow 't2' 'tweaks').Desc.Text -ne 'Checking' -or (Get-ListRow 't1' 'tweaks').Desc.Text -ne 'Now: Visible') { throw 'stale state' }
    Step-TweakQuery
    if ($Ui.TweakQuery) { throw 'read beside a run' }
    Wait-For { Clear-StoppedQueries; -not $Sync.StoppedQueries }
    $Ui.Running = $false
    Wait-For { Step-TweakQuery; -not $Ui.TweakQuery -and -not $Ui.TweaksDue }
    if ((Get-ListRow 't2' 'tweaks').Desc.Text -ne 'Now: Hidden') { throw 'not read again' }
    # A run without tweaks does not ask again; closing drops the query.
    Start-GuiPlan -Parameters @{ Plan = @(Step-Of 'script' (Get-ListRow 's1' 'scripts').Cb.Tag) }
    if ($Ui.TweaksDue) { throw 'a script run made it due' }
    $Ui.Running = $false
    $Ui.TweaksDue = $true
    Step-TweakQuery
    Register-QueryShutdown $window
    $window.Close()
    Close-UpdateQueries
    -not $Ui.TweakQuery -and -not $Ui.TweaksDue -and -not $Sync.StoppedQueries
}

Check 'window-lists: tweaks are filtered, grouped and applied or undone by their state' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    Show-Page 'tweaks'
    $Ui.TweakStates = @{ t1 = 'on'; t2 = 'off'; t3 = 'partly'; t4 = $null }
    Update-TweakList
    $groups = @($Ui.TweaksPanel.Children | Where-Object { $_ -is [Windows.Controls.Grid] } | ForEach-Object { $_.Children[0].Text }) -join ','
    if ($groups -ne 'Performance,Privacy,Explorer') { throw "groups: $groups" }
    $row = Get-ListRow 't3' 'tweaks'
    if (($row.Risk.Text, $row.Reversible.Text, $row.Restart.Text -join ',') -ne 'High,Yes,Explorer only') { throw 'columns' }
    foreach ($case in @(@('ChipTweakActive', 't1'), @('ChipTweakLow', 't1 t4'), @('ChipTweakAdvanced', 't2'), @('ChipTweakHigh', 't3'),
                        @('ChipTweakAll', 't2 t1 t3 t4'))) {
        $Ui[$case[0]].IsChecked = $true
        if ((Get-ShownItems 'tweaks') -ne $case[1]) { throw "$($case[0]): $(Get-ShownItems 'tweaks')" }
    }
    $Ui.SearchBox.Text = 'does t4'
    if ((Get-ShownItems 'tweaks') -ne 't4' -or @($Ui.TweaksPanel.Children | Where-Object { $_.Visibility -eq 'Visible' }).Count -ne 2) { throw 'search' }
    $Ui.SearchBox.Text = ''

    $buttons = { Get-Buttons 'BtnTweakApply', 'BtnTweakUndo', 'BtnTweaksNone' }
    if ((& $buttons) -ne '') { throw 'buttons without ticks' }
    foreach ($item in $Rows['tweaks']) { $item.Cb.IsChecked = $true }
    if ((& $buttons) -ne 'Apply 3, Undo 3, Clear selection' -or $Ui.TweaksCount.Text -ne 'Selected 4. Add to plan:') { throw "all: $(& $buttons)" }
    Invoke-Click $Ui.BtnTweakApply
    if ((Get-StepText $Ui.Plan) -ne 'tweak:t2 tweak:t3 tweak:t4' -or (& $buttons) -ne 'Undo 1, Clear selection') { throw "apply: $(Get-StepText $Ui.Plan)" }
    Set-GuiPlan
    foreach ($item in $Rows['tweaks']) { $item.Cb.IsChecked = $true }
    Invoke-Click $Ui.BtnTweakUndo
    if ((Get-StepText $Ui.Plan) -ne 'untweak:t1 untweak:t3 untweak:t4') { throw "undo: $(Get-StepText $Ui.Plan)" }
    Invoke-Click $Ui.BtnTweaksNone
    -not (Get-Checked 'tweaks') -and (& $buttons) -eq ''
}

Check 'window-lists: an opened row explains the change, scripts run by their ticks' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    Show-Page 'tweaks'
    $Ui.TweakStates = @{ t2 = 'off' }
    Update-TweakList
    $row = Get-ListRow 't2' 'tweaks'
    if ($row.Detail) { throw 'built before it is opened' }
    $row.Toggle.IsChecked = $true
    $text = @(Get-PanelTexts $row.Detail.Panel) -join '|'
    foreach ($part in 'Does t2', "id: t2`n", 'Current state|Hidden', 'After the change|Visible',
                      "HKCU:\Software\ToolboxTest\t2`n  Value = 1", 'service FakeSvc: Disabled', 'task \Fake\Task: Disabled',
                      'script payloads/apply.ps1') {
        if (-not $text.Contains($part)) { throw "lacks $part : $text" }
    }
    if ($row.Detail.Technical.Header -ne 'Technical details' -or $row.Detail.Technical.IsExpanded -or $row.Root.Child.Children.Count -ne 2) { throw 'technical details start folded' }
    $row.Toggle.IsChecked = $false
    if ($row.Detail -or $row.Root.Child.Children.Count -ne 1) { throw 'did not close' }

    Show-Page 'scripts'
    $said = @($Rows['scripts'] | ForEach-Object { '{0}:{1}/{2}/{3}/{4}' -f $_.Id, $_.Desc.Text, $_.Risk.Text, $_.Reversible.Text, $_.Restart.Text }) -join ';'
    if ($said -ne 's2:Second/High/Partly/Yes;s1:First/Low/Changes nothing/Not needed') { throw $said }
    $row = Get-ListRow 's1' 'scripts'
    $row.Toggle.IsChecked = $true
    if ((@(Get-PanelTexts $row.Detail.Panel) -join '|') -ne "id: s1`nscript payloads/one.ps1" -or
        -not $row.Detail.Technical.IsExpanded) { throw 'script details' }
    $row.Cb.IsChecked = $true
    if ((Get-Buttons 'BtnRunScripts', 'BtnScriptsNone') -ne 'Run 1, Clear selection') { throw 'run button' }
    Invoke-Click $Ui.BtnRunScripts
    (Get-StepText $Ui.Plan) -eq 'script:s1' -and -not $row.Cb.IsChecked
}

Check 'window-lists: compact rows are short and have no descriptions' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $Ui.SetCompact.IsChecked = $true
    foreach ($view in 'apps', 'tweaks', 'scripts') {
        Show-Page $view
        Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'compact.png')
        foreach ($row in $Rows[$view]) {
            if ($row.Root.Visibility -ne 'Visible') { continue }
            if ($row.Root.ActualHeight -gt 36 -or $row.Root.ActualHeight -lt 33) { throw "$view $($row.Id): $($row.Root.ActualHeight)" }
        }
    }
    if ((Get-ListRow 'alpha').Desc.Visibility -ne 'Collapsed' -or (Get-ListRow 's1' 'scripts').Desc.Visibility -ne 'Collapsed' -or
        (Get-ListRow 't1' 'tweaks').Desc.Visibility -ne 'Visible') { throw 'descriptions' }
    $Ui.SetCompact.IsChecked = $false
    Show-Page 'apps'
    Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'compact.png')
    (Get-ListRow 'alpha').Root.ActualHeight -ge 50
}

Check 'window-lists: the menu opens the presets and keeps import and export' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    (Get-ListRow 'gamma').Cb.IsChecked = $true
    $menu = New-ListMenu
    $said = @($menu.Items | ForEach-Object { if ($_ -is [Windows.Controls.Separator]) { '-' } else { $_.Header } }) -join ','
    if ($said -ne 'Presets...,Import...,Export...') { throw $said }
    $menu.Items[0].RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.MenuItem]::ClickEvent)))
    if ($Ui.Page -ne 'presets' -or $Ui.Plan.Count) { throw 'presets' }
    $mock = @{}
    function Start-ListImport { $mock.did += 'i' }
    function Start-ListExport { $mock.did += 'e' }
    foreach ($item in $menu.Items[1], $menu.Items[2]) {
        $item.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.MenuItem]::ClickEvent)))
    }
    Set-Busy $true
    $disabled = -not $Ui.BtnLists.IsEnabled
    Set-Busy $false
    $disabled -and $mock.did -eq 'ie'
}

Check 'window-lists: language and theme switch keep ticks, order, filters, the panel and open rows' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    function Start-VersionQuery { }
    $Ui.TweakStates = @{ t1 = 'on' }
    Update-TweakList
    (Get-ListRow 'gamma').Cb.IsChecked = $true
    (Get-ListRow 't2' 'tweaks').Cb.IsChecked = $true
    (Get-ListRow 't1' 'tweaks').Toggle.IsChecked = $true
    $Ui.CategoryBox.SelectedIndex = 1
    Invoke-Click $Ui.SortName
    Open-Detail 'gamma'
    $before = Get-ShownIds
    Select-Item $Ui.SetLanguage 'sk'
    Select-Item $Ui.SetTheme 'light'
    $row = Get-ListRow 't1' 'tweaks'
    $checks = [ordered]@{
        order    = (Get-ShownIds) -eq $before -and $before -eq 'gamma beta'
        ticks    = (Get-ListRow 'gamma').Cb.IsChecked -and (Get-ListRow 't2' 'tweaks').Cb.IsChecked
        category = $Ui.CategoryBox.SelectedIndex -eq 1 -and $Ui.CategoryBox.Items[0].Content -ne 'All categories'
        panel    = $Ui.DetailId -eq 'gamma' -and $Ui.DetailPane.Visibility -eq 'Visible' -and -not (Get-DetailText).Contains('Dependencies')
        open     = $row.Toggle.IsChecked -and -not ((@(Get-PanelTexts $row.Detail.Panel) -join '|').Contains('Current state'))
        texts    = (Get-ListRow 'gamma').State.Text -ne 'Not installed' -and $row.Desc.Text -ne 'Now: Visible' -and
                   $Ui.BtnInstall.Content -ne 'Install 1'
        colour   = (Get-Colour $row.Desc.Foreground) -eq (Get-Argb $Palettes.light.Ok)
    }
    $bad = @($checks.Keys | Where-Object { -not $checks[$_] })
    if ($bad) { throw "lost: $($bad -join ', ')" }
    $true
}

Check 'window-lists: the new version is readable at every width, and the columns line up' {
    $Toolbox = New-ListSandbox
    $long = @{
        'Test.alpha' = @{ Current = '143.0.7499.170'; Available = '143.0.7499.193' }
        'Test.beta'  = @{ Current = '2025.12.0.12345'; Available = '2026.1.0.12345' }
        'Test.gamma' = @{ Current = '14.50.35719.0'; Available = '14.50.36231.0' }
    }
    foreach ($app in $Toolbox.Manifest.apps) { if ($long["Test.$($app.id)"]) { $app.installed = $true; $app.installedVersion = $long["Test.$($app.id)"].Current } }
    $window = New-ListWindow
    function Start-VersionQuery { }
    Set-AvailableUpdates $long
    $left = { param($Element) $Element.TranslatePoint((New-Object Windows.Point(0, 0)), $window.Content).X }
    $bad = @()
    foreach ($language in 'en', 'sk') {
        Set-WindowLanguage $language
        foreach ($case in @(@(960, ''), @(960, 'alpha'), @(960, '', 'peek'), @(960, 'alpha', 'peek'), @(1099, 'alpha', 'peek'),
                            @(1100, ''), @(1100, 'alpha'), @(1224, 'alpha'), @(1280, ''), @(1280, 'alpha'))) {
            $width = $case[0]
            Close-Detail
            Update-Navigation -Width $width
            $Ui.NavPeek = $case.Count -gt 2
            Update-Navigation -Width $width
            if ($case[1]) { Open-Detail $case[1] }
            foreach ($page in 'apps', 'updates') {
                Show-Page $page
                Save-WindowImage $window $width 640 (Join-Path $Toolbox.DataDir 'widths.png')
                $where = "$language $page $($case -join ' ') $($Ui.AppLayout)"
                foreach ($problem in Find-LayoutProblems $window) { $bad += "${where}: $problem" }
                # The panel stands beside the list; nothing is behind it.
                $edge = if ($case[1]) { & $left $Ui.DetailPane } else { $width }
                foreach ($row in $Rows['apps']) {
                    if ($row.Root.Visibility -ne 'Visible') { continue }
                    $new = if ($row.Available.Visibility -eq 'Visible') { $row.Available } else { $row.Version }
                    if (-not $new.Text.EndsWith($long["Test.$($row.Id)"].Available)) { $bad += "${where}: says $($new.Text)" }
                    # Wrapped, but never inside a version.
                    $lines = if ($Ui.AppLayout -like 'full*' -or $Ui.AppLayout -eq 'line') { 1 } else { 2 }
                    if ([Math]::Round($new.ActualHeight / ($new.FontSize * 1.33)) -ne $lines) { $bad += "${where}: $($row.Id) $($new.ActualHeight) high" }
                    if ((& $left $new) + $new.ActualWidth -gt $edge) { $bad += "${where}: $($row.Id) is behind the panel" }
                    if ($row.Title.ActualWidth -lt 100) { $bad += "${where}: $($row.Title.ActualWidth) for a name" }
                    foreach ($pair in @(@($Ui.SortName, $row.Name), @($Ui.SortVersion, $row.Version), @($Ui.SortAvailable, $row.Available),
                                        @($Ui.SortState, $row.State.Parent))) {
                        if ($pair[0].Visibility -eq 'Visible' -and [Math]::Abs((& $left $pair[0]) - (& $left $pair[1])) -gt 1) {
                            $bad += "${where}: $($pair[0].Name) at $(& $left $pair[0]), cell at $(& $left $pair[1])"
                        }
                    }
                }
            }
        }
    }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 20) -join "`n") }
    $true
}

Check 'window-lists: the state of a tweak keeps its spelling in the row and in the details' {
    $Toolbox = New-ListSandbox
    $states = @{ off = 'Home'; on = 'Ultimate Performance' }
    $Toolbox.Manifest.tweaks[0].states = $states
    $Toolbox.Manifest.tweaks[0].sk = @{ name = 'Uprava'; states = @{ off = 'Domov'; on = 'Ultimate Performance' } }
    $window = New-ListWindow
    $row = Get-ListRow 't1' 'tweaks'
    $row.Toggle.IsChecked = $true
    # state, row and details in English, row and details in Slovak
    foreach ($case in @(@('on', 'Ultimate Performance', 'Ultimate Performance'), @('off', 'Home', 'Domov'),
                        @('partly', 'Partly set', "Nastaven$([char]0x00E9) $([char]0x010D)iasto$([char]0x010D)ne"), @($null, 'Unknown', "Nezisten$([char]0x00E9)"))) {
        $Ui.TweakStates = @{ t1 = $case[0] }
        foreach ($language in 'en', 'sk') {
            Set-WindowLanguage $language
            Update-TweakList
            $word = if ($language -eq 'en') { $case[1] } else { $case[2] }
            $want = $(if ($language -eq 'en') { 'Now: ' } else { 'Teraz: ' }) + $word
            if ($row.Desc.Text -cne $want) { throw "$language row: $($row.Desc.Text)" }
            $shown = $row.Detail.Panel.Children[1].Children[0].Children[1].Text
            if ($shown -cne $word) { throw "$language details: $shown" }
        }
    }
    $true
}

Check 'window-lists: an id with a line break never reaches a command line' {
    $Toolbox = New-ListSandbox
    $window = New-ListWindow
    $mock = @{ starts = 0 }
    function Start-VersionQuery { $mock.starts++ }
    $gamma = (Get-ListRow 'gamma').Cb.Tag
    foreach ($bad in "Test.gamma`n", "Test.gamma`r`n", "`nTest.gamma", 'Test.gamma --override x') {
        $gamma.install[0].id = $bad
        Open-Detail 'gamma'
        if ($mock.starts -or (Get-VersionWanted)) { throw "asked for '$bad'" }
        Close-Detail
    }
    $gamma.install[0].id = 'Test.gamma'
    Open-Detail 'gamma'
    if ($mock.starts -ne 1) { throw 'a good id is not asked' }
    @(ConvertTo-SettingValue 'favourites' @("beta`n", 'beta'))[0].Count -eq 1 -and $null -eq (ConvertTo-SettingValue 'theme' "dark`n")
}

Check 'window-lists: entries and categories follow the alphabet of the language, live and at start' {
    $Toolbox = New-ListSandbox
    $c = [string][char]0x010C; $s = [string][char]0x0160; $a = [string][char]0x00C1
    # id, English, Slovak. In Slovak: Ano, Cesta, Cistenie, Dom, Hora, Chyba, Sum, with their accents.
    $names = @(@('n1', 'Alpha', "${s}um"), @('n2', 'Bravo', 'Chyba'), @('n3', 'Charlie', "${c}istenie"), @('n4', 'Delta', 'Hora'),
               @('n5', 'Echo', 'Dom'), @('n6', 'Foxtrot', 'Cesta'), @('n7', 'Golf', "${a}no"))
    $make = {
        param($Category)
        foreach ($name in $names) {
            @{ id = $name[0]; name = $name[1]; category = $Category; description = 'x'; risk = 'low'; restart = 'no'; reversible = 'no'
               sk = @{ name = $name[2] } }
        }
    }
    $Toolbox.Manifest.tweaks = @(& $make 'Privacy') + @(& $make 'Explorer' | ForEach-Object { $_.id = 'x' + $_.id; $_ })
    $Toolbox.Manifest.scripts = @(& $make 'Backup')
    $Toolbox.Manifest.apps = @(& $make 'Media') + @{ id = 'other'; name = 'Zulu'; category = 'Other'; sk = @{ name = 'A' } } +
        @{ id = 'util'; name = 'Zz'; category = 'Utilities' } + @{ id = 'web'; name = 'Zzz'; category = 'Browsers' }
    $texts = $Toolbox.Manifest.texts.sk.Clone()
    $texts['Media'] = "${s}port"; $texts['Utilities'] = 'Hry'; $texts['Browsers'] = 'Chaty'; $texts['Other'] = 'Ahoj'
    $Toolbox.Manifest.texts = @{ sk = $texts }
    $english = 'n1 n2 n3 n4 n5 n6 n7'
    $slovak = 'n7 n6 n3 n5 n4 n2 n1'
    $order = {
        param($Kind, $Card)
        $children = if ($Kind -eq 'apps') { $Ui.AppsPanel.Children } else { @(Get-RowGroups $Rows[$Kind])[$Card].Card.Child.Children }
        @(foreach ($child in $children) { ($Rows[$Kind] | Where-Object { $_.Root -eq $child }).Id }) -join ' '
    }
    $expect = {
        param($When, $Want, $Apps, $Categories)
        foreach ($case in @(@('tweaks', 0, $Want), @('tweaks', 1, ($Want -replace 'n', 'xn')), @('scripts', 0, $Want), @('apps', 0, $Apps))) {
            $got = & $order $case[0] $case[1]
            if ($got -ne $case[2]) { throw "$When $($case[0]): $got" }
        }
        $got = @($Ui.CategoryBox.Items | ForEach-Object { $_.Tag }) -join ','
        if ($got -ne $Categories) { throw "$When categories: $got" }
    }
    $window = New-ListWindow
    & $expect 'English' $english "$english other util web" ',Browsers,Media,Utilities,Other'

    (Get-ListRow 'n2' 'tweaks').Cb.IsChecked = $true
    (Get-ListRow 'n1' 'tweaks').Toggle.IsChecked = $true
    (Get-ListRow 'n3').Cb.IsChecked = $true
    $Ui.CategoryBox.SelectedItem = @($Ui.CategoryBox.Items | Where-Object { $_.Tag -eq 'Media' })[0]
    Select-Item $Ui.SetLanguage 'sk'
    & $expect 'Slovak' $slovak "other $slovak util web" ',Utilities,Browsers,Media,Other'
    $opened = Get-ListRow 'n1' 'tweaks'
    if ((@(Get-Checked 'tweaks' | ForEach-Object { $_.id }) -join ' ') -ne 'n2' -or -not (Get-ListRow 'n3').Cb.IsChecked -or
        -not $opened.Toggle.IsChecked -or $opened.Root.Child.Children.Count -ne 2) { throw 'ticks or opened rows lost' }
    if ($Ui.CategoryBox.SelectedItem.Tag -ne 'Media' -or (Get-ShownIds) -ne $slovak) { throw "category: $(Get-ShownIds)" }
    # The rounded corners are where the first and last row are now.
    if ((Get-ListRow 'n7' 'tweaks').Root.CornerRadius.TopLeft -ne 6 -or $opened.Root.CornerRadius.BottomLeft -ne 6 -or
        $opened.Root.CornerRadius.TopLeft -ne 0) { throw 'corners' }
    # What a run does, and in which order, does not depend on the language.
    foreach ($row in $Rows['scripts']) { $row.Cb.IsChecked = $true }
    if ((@(Get-ActionItems 'scripts' 'script' | ForEach-Object { $_.id }) -join ' ') -ne $english) { throw 'the order of a run changed' }
    Select-Item $Ui.SetLanguage 'en'
    & $expect 'English again' $english "$english other util web" ',Browsers,Media,Utilities,Other'

    $Settings['language'] = 'sk'
    $window = New-ToolboxWindow
    & $expect 'Slovak at start' $slovak "other $slovak util web" ',Utilities,Browsers,Media,Other'
    $true
}

Check 'window-lists: a DisplayIcon is read only when it names a file on a local disk' {
    $dir = Join-Path $testDir 'icon-paths'
    New-Item -ItemType Directory -Path "$dir\real" -Force | Out-Null
    foreach ($name in 'real\app.exe', 'saver.scr', 'a,b.exe') { [IO.File]::WriteAllBytes("$dir\$name", [byte[]](1..8)) }
    [IO.File]::WriteAllBytes("$dir\small.ico", [byte[]](1..8))
    [IO.File]::WriteAllBytes("$dir\huge.ico", (New-Object byte[] (1MB + 1)))
    $explorer = "$env:SystemRoot\explorer.exe"
    $shell = "$env:SystemRoot\System32\shell32.dll"

    foreach ($case in @(
            @("`"$explorer`",0", $explorer, 0), @("$shell,-133", $shell, -133), @("$shell, 3", $shell, 3),
            @($explorer, $explorer, 0), @("`"$explorer`"", $explorer, 0), @('%SystemRoot%\explorer.exe,2', $explorer, 2),
            @($explorer.Replace('\', '/'), $explorer, 0), @("$dir\a,b.exe", "$dir\a,b.exe", 0), @("$dir\small.ico,4", "$dir\small.ico", 0))) {
        $got = Get-IconLocation $case[0]
        if (-not $got -or $got.Path -ne $case[1] -or $got.Index -ne $case[2]) { throw "$($case[0]) -> $($got.Path) $($got.Index)" }
    }
    $env:TOOLBOXTEST_SHARE = '\\localhost\share'
    $junction = New-Item -ItemType Junction -Path "$dir\link" -Target "$dir\real"
    try {
        $tail = $explorer.Substring(3)
        foreach ($bad in @('', '   ', '\\server\share\a.exe', '"\\server\share\a.exe",0', '//server/share/a.ico',
                "\\?\$explorer", "\\.\$explorer", "\\localhost\c`$\$tail", '%TOOLBOXTEST_SHARE%\a.exe', 'explorer.exe', "\$tail",
                "C:$tail", "file:///$explorer", 'http://example.com/a.ico', "$env:SystemRoot\System32\..\explorer.exe",
                "$dir\saver.scr", "$dir\missing.exe", "$dir\real", "$dir\huge.ico", "`"$explorer`" /uninstall",
                "$explorer`:stream.ico", "$dir\NUL.ico", "$dir\link\app.exe", "$dir\a*.exe")) {
            if (Get-IconLocation $bad) { throw "accepted $bad" }
        }
    } finally {
        $env:TOOLBOXTEST_SHARE = $null
        $junction.Delete()
    }
    $true
}

Check 'window-lists: a value of any length from the registry holds nothing up' {
    $explorer = "$env:SystemRoot\explorer.exe"
    $env:TOOLBOXTEST_LONG = ' ' * 16000
    try {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        foreach ($bad in ('C:\a' + ' ' * 16000 + 'x.exe'), 'C:\a%TOOLBOXTEST_LONG%x.exe',
                         ("`"$explorer`"" + ' ' * 16000 + ',0'), "`"$explorer`"%TOOLBOXTEST_LONG%,0", ("$explorer" + ' ' * 1024)) {
            if (Get-IconLocation $bad) { throw "accepted $($bad.Length) characters" }
        }
        if ($watch.ElapsedMilliseconds -gt 2000) { throw "took $($watch.ElapsedMilliseconds) ms" }
    } finally { $env:TOOLBOXTEST_LONG = $null }

    $value = @{ DisplayName = 'Some Tool ' + 'n' * 1MB; DisplayVersion = '1' * 1MB; DisplayIcon = 'C:\a' + ' ' * 1MB + 'x.exe' }
    function Get-ItemProperty { param($Path) if ($Path -like 'HKCU:*') { [pscustomobject]$value } }
    $app = @{ id = 't'; name = 'Some Tool' }
    $index = Get-InstalledIndex
    $got = Test-AppInstalled -App $app -Index $index
    if (-not $got.Installed -or $index[0].Name.Length -ne 256 -or $got.Version.Length -ne 256) { throw 'name or version' }
    if ($got.Icon) { throw 'the long icon went on' }
    # A line break makes no second source.
    $value.DisplayIcon = "C:\a.exe`r`nappx:C:\b`nfile:C:\c.exe"
    $got = Test-AppInstalled -App $app -Index (Get-InstalledIndex)
    @($got.Icon -split "`n").Count -eq 1
}

Check 'window-lists: an icon that could not be read is tried again after a scan, not before' {
    $Toolbox = New-ListSandbox
    $Toolbox.Manifest.icons.Remove('beta')
    $window = New-ListWindow
    $dir = Join-Path $testDir 'icon-late'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    function Get-InstalledIndex { , @([pscustomobject]@{ Name = 'Beta'; Version = '1'; Icon = "$dir\late.exe" }) }
    $isImage = { (Get-ListRow 'beta').Icon.Child -is [Windows.Controls.Image] }
    $steps = { while ($Ui.IconQueue.Count) { Step-LocalIcons } }

    [void](Sync-InstalledMarkers)
    & $steps
    if (& $isImage) { throw 'an icon from nowhere' }
    [IO.File]::Copy("$PSHOME\powershell.exe", "$dir\late.exe")
    Set-RowIcons
    Step-LocalIcons
    if ((& $isImage) -or $Ui.IconQueue.Count) { throw 'tried again without a scan' }
    [void](Sync-InstalledMarkers)
    & $steps
    if (-not (& $isImage)) { throw 'not tried again' }
    # What was read stays read.
    [void](Sync-InstalledMarkers)
    -not $Ui.IconQueue.Count -and (& $isImage)
}

Check 'window-lists: an installed app without a catalog icon shows its own' {
    $Toolbox = New-ListSandbox
    foreach ($id in 'beta', 'gamma') { $Toolbox.Manifest.icons.Remove($id) }
    $window = New-ListWindow
    $dir = Join-Path $testDir 'icon-garbage'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    [IO.File]::WriteAllBytes("$dir\bad.ico", [byte[]](1..200))
    $world = @{ installed = $true }
    function Get-InstalledIndex {
        if (-not $world.installed) { return , @() }
        , @([pscustomobject]@{ Name = 'Alpha'; Version = '1'; Icon = "$env:SystemRoot\explorer.exe" },
            [pscustomobject]@{ Name = 'Beta';  Version = '2'; Icon = '"%SystemRoot%\explorer.exe",0' },
            [pscustomobject]@{ Name = 'Gamma'; Version = '3'; Icon = "$dir\bad.ico" })
    }
    $child = { param($Id) (Get-ListRow $Id).Icon.Child }
    $steps = { while ($Ui.IconQueue.Count) { Step-LocalIcons } }
    $catalogPicture = (& $child 'alpha').Source

    [void](Sync-InstalledMarkers)
    Open-Detail 'beta'
    # Nothing is read while the rows are painted, only by the heartbeat.
    if ((& $child 'beta') -isnot [Windows.Controls.TextBlock]) { throw 'read at once' }
    & $steps
    if ((& $child 'beta') -isnot [Windows.Controls.Image] -or (& $child 'beta').Source.PixelWidth -ne 48 -or
        -not (& $child 'beta').Source.IsFrozen) { throw 'no local icon' }
    if ($Ui.DetailPanel.Children[0].Children[0].Child -isnot [Windows.Controls.Image]) { throw 'none in the panel' }
    if ((& $child 'alpha').Source -ne $catalogPicture) { throw 'the catalog icon lost' }
    if ((& $child 'gamma') -isnot [Windows.Controls.TextBlock] -or (& $child 'gamma').Text -ne 'Ga') { throw 'garbage was shown' }
    $kept = & $child 'delta'
    Set-RowIcons -Changed
    if ((& $child 'delta') -ne $kept) { throw 'an unchanged row was repainted' }

    $world.installed = $false
    [void](Sync-InstalledMarkers)
    if ((& $child 'beta') -isnot [Windows.Controls.TextBlock] -or (& $child 'beta').Text -ne 'Be' -or
        $Ui.DetailPanel.Children[0].Children[0].Child -isnot [Windows.Controls.TextBlock]) { throw 'the icon stayed' }
    if ($Toolbox.Manifest.apps | Where-Object { $_.ContainsKey('iconSource') }) { throw 'the source stayed' }

    $world.installed = $true
    [void](Sync-InstalledMarkers)
    # Read once; only the one that failed is waiting again.
    (& $child 'beta') -is [Windows.Controls.Image] -and ($Ui.IconQueue -join '|') -ceq "file:$dir\bad.ico"
}

Check 'window-lists: where an icon comes from, and the logo of a Store package' {
    $index = @([pscustomobject]@{ Name = 'Some Tool'; Version = '7'; Icon = 'C:\Tool\tool.exe,0' })
    $of = { param($Detect, $Appx) Test-AppInstalled -App @{ id = 't'; name = 'Some Tool'; detect = $Detect } -Index $index -AppxIndex $Appx }
    $listed = 'file:C:\Tool\tool.exe,0'
    $got = & $of @{ command = 'powershell' }
    if ($got.Version -ne '' -or $got.Icon -notmatch '^file:"[^"]+\\powershell\.exe"\n' -or -not $got.Icon.EndsWith("`n$listed")) { throw "command: $($got.Icon)" }
    $got = & $of @{ path = '%SystemRoot%/explorer.exe' }
    if ($got.Icon -ne "file:`"$env:SystemRoot/explorer.exe`"`n$listed") { throw "path: $($got.Icon)" }
    $got = & $of @{ appx = 'Test.Pkg' } @([pscustomobject]@{ Name = 'Test.Pkg'; Version = '1.2'; InstallLocation = 'C:\Pkg' })
    if ($got.Version -ne '1.2' -or $got.Icon -ne "appx:C:\Pkg`n$listed") { throw "appx: $($got.Icon)" }
    $got = & $of $null
    if ($got.Version -ne '7' -or $got.Icon -ne $listed) { throw "listed: $($got.Icon)" }

    $Ui = @{}
    $package = Join-Path $testDir 'icon-appx'
    New-Item -ItemType Directory -Path "$package\Images" -Force | Out-Null
    [IO.File]::WriteAllBytes("$testDir\outside.png", [Convert]::FromBase64String($TinyPng))
    $write = { param($Logo) [IO.File]::WriteAllText("$package\AppxManifest.xml",
        "<Package xmlns=`"urn:a`" xmlns:uap=`"urn:b`"><Applications><Application><uap:VisualElements Square44x44Logo=`"$Logo`"/></Application></Applications></Package>") }
    foreach ($size in 24, 48, 96) {
        $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap($size, $size, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
        $encoder = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
        $stream = [IO.File]::Create("$package\Images\Logo.targetsize-$size.png")
        try { $encoder.Save($stream) } finally { $stream.Dispose() }
    }
    & $write 'Images\Logo.png'
    $image = Get-LocalIconImage "appx:$package"
    if (-not $image -or $image.PixelWidth -ne 48 -or -not $image.IsFrozen) { throw "logo: $($image.PixelWidth)" }
    foreach ($logo in '..\outside.png', "$testDir\outside.png", '\\localhost\share\a.png', 'Images\none.png') {
        & $write $logo
        if (Get-AppxLogo $package) { throw "read $logo" }
    }
    [IO.File]::WriteAllText("$package\AppxManifest.xml", 'not xml')
    $Ui = @{}
    -not (Get-LocalIconImage "appx:$package") -and -not (Get-LocalIconImage 'appx:\\localhost\share')
}

# --- what is not known is not claimed -----------------------------------------

function Get-StateTexts { @($Rows['apps'] | ForEach-Object { '{0}:{1}' -f $_.Id, $_.State.Text }) -join ';' }

function Get-StateTip { param([string] $Id) [string](Get-ListRow $Id).State.Parent.ToolTip }

$QueryMocks = {
    # winget upgrade, answering with $winget.text or failing with $winget.error.
    $winget = @{ text = ''; error = '' }
    function Start-UpdateQuery {
        $shell = [powershell]::Create().AddScript('')
        @{ State = @{ Stop = $false; Process = $null; Text = $winget.text; Error = $winget.error }; Shell = $shell; Handle = $shell.BeginInvoke() }
    }
    function Start-VersionQuery { }
    function Invoke-UpdateCheck {
        $Ui.QueryDue = $true
        Step-UpdateQuery
        Wait-For { $Ui.Query.Handle.IsCompleted }
        Step-UpdateQuery
    }
}

Check 'window-lists: up to date is said only for what a successful check covered' {
    $Toolbox = New-ListSandbox
    $Toolbox.Manifest.apps += @{ id = 'foxtrot'; name = 'Foxtrot'; category = 'Utilities'; installed = $true; install = @(@{ type = 'choco'; id = 'foxtrot' }) }
    . $QueryMocks
    $window = New-TestWindow
    $none = 'Toolbox does not check updates of this app'
    $case = {
        param($Alpha, $Beta, $Reason)
        $got = '{0}|{1}|{2}' -f (Get-ListRow 'alpha').State.Text, (Get-ListRow 'beta').State.Text, (Get-StateTip 'alpha')
        $want = '{0}|{1}|{0}' -f $Alpha, $Beta
        if ($Reason) { $want += "`n$Reason" }
        if ($got -cne $want) { throw "got '$got', wanted '$want'" }
        if ((Get-ListRow 'foxtrot').State.Text -ne 'Installed' -or (Get-StateTip 'foxtrot') -cne "Installed`n$none") { throw 'no winget id' }
        Open-Detail 'alpha'
        if ($Reason -and (Get-DetailText) -notlike "*State|$Alpha`n$Reason*") { throw "panel: $(Get-DetailText)" }
        if (-not $Reason -and (Get-DetailText) -like '*State|*') { throw "panel: $(Get-DetailText)" }
        Close-Detail
    }
    # Before the first check.
    & $case 'Installed' 'Installed' 'Looking for updates'
    if ((Get-ListRow 'alpha').State.Foreground.Color -eq $Ui.Window.FindResource('Ok').Color) { throw 'green' }
    $winget.error = 'winget failed'
    Invoke-UpdateCheck
    & $case 'Installed' 'Installed' 'Updates could not be checked'
    if ((Get-StateTexts) -match 'Up to date') { throw (Get-StateTexts) }
    Open-Search
    $Ui.FindBox.Text = 'alpha'
    if (@($Ui.FindLines | Where-Object { $_.Key -eq 'apps:alpha' })[0].Note -ne 'Installed') { throw 'search' }
    Close-Search
    $winget.error = ''
    $winget.text = 'Beta  Test.beta  1.10  2.0  winget'
    Invoke-UpdateCheck
    & $case 'Up to date' 'New version' ''
    # A later failure keeps what was found.
    $winget.error = 'winget failed'
    Invoke-UpdateCheck
    & $case 'Installed' 'New version' 'Updates could not be checked'
    $winget.error = ''
    Invoke-UpdateCheck
    & $case 'Up to date' 'New version' ''
    # A run touched it: not up to date until it is asked about again.
    Clear-UpdateMarkers @($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'alpha' })
    & $case 'Installed' 'New version' 'Looking for updates'
    # An app that was not there at the check was not covered by it.
    $gamma = @($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'gamma' })[0]
    Invoke-UpdateCheck
    $gamma.installed = $true
    Update-AppList
    if ((Get-ListRow 'gamma').State.Text -ne 'Installed') { throw "new: $((Get-ListRow 'gamma').State.Text)" }
    Set-NetworkState $false
    Clear-UpdateMarkers @($Toolbox.Manifest.apps)
    & $case 'Installed' 'Installed' 'Updates are checked once you are online'
    $true
}

Check 'window-lists: Store apps that could not be read are unknown, not absent' {
    $Toolbox = New-ShownWindow
    . $QueryMocks
    $store = @{ fail = $true; calls = 0 }
    function Get-AppxPackage { $store.calls++; if ($store.fail) { throw 'the service is not running' } }
    function Get-InstalledIndex { , @() }
    $window = New-TestWindow
    $line = ''
    while ($Sync.LogQueue.TryDequeue([ref]$line)) { }
    $preinstalled = @($Toolbox.Manifest.apps | Where-Object { Test-Debloat $_ })
    if ($preinstalled.Count -ne 9) { throw "$($preinstalled.Count) preinstalled" }
    [void](Sync-InstalledMarkers)
    if ($store.calls -ne 1) { throw "asked $($store.calls) times" }
    if (@($Sync.LogQueue.ToArray() -match '^warn\|.*list of Store apps could not be read').Count -ne 1) { throw 'log' }
    $terminal = @($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'windows-terminal' })[0]
    foreach ($app in @($preinstalled) + $terminal) {
        if ($null -ne $app.installed -or -not (Test-InstalledUnknown $app)) { throw "$($app.id) is $($app.installed)" }
        if ((Get-ListRow $app.id).State.Text -ne 'Unknown' -or (Get-StateTip $app.id) -cne "Unknown`nThe list of Store apps could not be read") {
            throw "$($app.id): $(Get-StateTip $app.id)"
        }
    }
    $bing = $preinstalled[0]
    if ((Get-AppActions $bing) -ne 'uninstall' -or (Get-RowAction (Get-ListRow $bing.id)) -ne 'uninstall' -or
        (Get-AppActions $terminal) -ne 'install' -or (Get-RowAction (Get-ListRow $terminal.id)) -ne 'install') { throw 'actions' }
    Open-Detail $bing.id
    if ((Get-DetailText) -notlike "*State|Unknown`nThe list of Store apps could not be read*") { throw (Get-DetailText) }
    Close-Detail
    foreach ($chip in 'ChipInstalled', 'ChipMissing') {
        $Ui[$chip].IsChecked = $true
        if ((Get-ListRow $terminal.id).Root.Visibility -eq 'Visible') { throw "$chip lists an unknown one" }
    }
    $Ui.ChipPreinstalled.IsChecked = $true
    if (@($preinstalled | Where-Object { (Get-ListRow $_.id).Root.Visibility -eq 'Visible' }).Count -ne 9) { throw 'preinstalled filter' }
    $Ui.ChipAll.IsChecked = $true
    if ($Ui.PageSub.Text -match 'installed') { throw "header: $($Ui.PageSub.Text)" }
    # A removal stays planned, and an export does not call them installed.
    $plan = @(@{ Kind = 'uninstall'; Item = $bing }, @{ Kind = 'uninstall'; Item = $terminal })
    if ((Sync-PlanWithPc -Plan $plan -Apps $Toolbox.Manifest.apps).Dropped.Count) { throw 'a removal was dropped' }
    if (@(Get-ExportableApps $Toolbox.Manifest.apps) -contains $terminal.id -or
        (@(Get-UnexportableApps $Toolbox.Manifest.apps) -join ' ') -ne $terminal.id) { throw 'export' }
    $preset = @{ Apps = @($terminal.id); Tweaks = @(); Scripts = @(); Unknown = @() }
    $status = Get-PresetStatus $preset
    if ($status.Known -or (Get-PresetStatusText $preset $status) -ne '1 of 1 unknown') { throw "preset: $(Get-PresetStatusText $preset $status)" }
    $action = @{ kind = 'uninstall'; item = $terminal; status = 'ok'; installedBefore = $true; installedAfter = $false }
    if ((Get-AppPreviewState $action (Get-PlanAppIndex $Toolbox.Manifest.apps)) -ne 'unknown') { throw 'history preview' }
    if ((Get-RecordKey @{ Apps = @($terminal.id) } (Get-PlanAppIndex $Toolbox.Manifest.apps) 0) -ne "looked|$($terminal.id)=?") { throw 'history key' }

    Set-WindowLanguage 'sk'
    $unknown = 'Nezisten' + [char]0x00E9
    foreach ($app in $preinstalled) { if ((Get-ListRow $app.id).State.Text -cne $unknown) { throw "sk: $((Get-ListRow $app.id).State.Text)" } }
    if ((Get-StateTip $bing.id) -notmatch 'Store sa nepodarilo') { throw "sk: $(Get-StateTip $bing.id)" }
    Set-WindowLanguage 'en'

    # The next scan that works says what is there.
    $store.fail = $false
    [void](Sync-InstalledMarkers)
    foreach ($app in $preinstalled) { if ((Get-ListRow $app.id).State.Text -ne 'Not on this PC') { throw "$($app.id): $((Get-ListRow $app.id).State.Text)" } }
    (Get-ListRow $terminal.id).State.Text -eq 'Not installed' -and $Ui.PageSub.Text -match 'installed'
}

Check 'window-lists: an app a scan finds after the update check is asked about' {
    $Toolbox = New-ListSandbox
    . $QueryMocks
    $there = @{ names = @('Alpha', 'Beta') }
    function Get-InstalledIndex { , @($there.names | ForEach-Object { [pscustomobject]@{ Name = $_; Version = '1'; Icon = '' } }) }
    $window = New-TestWindow
    [void](Sync-InstalledMarkers)
    if ($Ui.QueryDue) { throw 'due before any check' }
    Invoke-UpdateCheck
    [void](Sync-InstalledMarkers)
    if ($Ui.QueryDue) { throw 'asked again for nothing' }
    $there.names += 'Gamma'
    [void](Sync-InstalledMarkers)
    if (-not $Ui.QueryDue -or (Get-StateTip 'gamma') -cne "Installed`nLooking for updates") { throw "not asked: $(Get-StateTip 'gamma')" }
    Invoke-UpdateCheck
    [void](Sync-InstalledMarkers)
    (Get-ListRow 'gamma').State.Text -eq 'Up to date' -and -not $Ui.QueryDue
}

Check 'window-lists: before the first scan nothing is said to be absent' {
    $Toolbox = New-ListSandbox
    foreach ($app in $Toolbox.Manifest.apps) { $app.Remove('installed'); $app.Remove('installedVersion') }
    $window = New-TestWindow
    Assert-Text (Get-StateTexts) 'alpha:Checking;beta:Checking;delta:Checking;echo:Checking;gamma:Checking'
    if (@($Rows['apps'] | Where-Object { Get-RowAction $_ }).Count) { throw 'an action is offered' }
    $true
}

Check 'window-lists: without the Store list, what is found another way is installed, and the listing marks the rest' {
    $Toolbox = New-ListSandbox
    $store = @{ calls = 0 }
    function Get-AppxPackage { $store.calls++; throw 'no' }
    function Get-InstalledIndex { , @([pscustomobject]@{ Name = 'Listed'; Version = '3'; Icon = '' }) }
    $apps = @(@{ id = 'a'; name = 'Listed'; detect = @{ appx = 'A' } }, @{ id = 'b'; name = 'Some'; detect = @{ appx = 'B'; command = 'powershell' } },
              @{ id = 'c'; name = 'Gone'; detect = @{ appx = 'C' } }, @{ id = 'd'; name = 'Plain' })
    $got = Get-DetectedState -Apps $apps
    if (($got | ForEach-Object { "[$_]" }) -join '' -ne '[True][True][][False]' -or $store.calls -ne 1) { throw "$got after $($store.calls) calls" }
    $catalog = $Toolbox.Manifest
    $catalog.apps = $apps
    function Get-ToolboxManifest { $catalog }
    $said = (Show-ToolboxCatalog 6>&1 | Out-String)
    if ($said -notmatch '\? c +Gone' -or $said -notmatch '\* a +Listed' -or $said -notmatch '\? = not known') { throw $said }
    function Get-AppxPackage { }
    $said = (Show-ToolboxCatalog 6>&1 | Out-String)
    $said -notmatch '\?'
}

Check 'window-lists: the states Installed and Unknown fit every layout' {
    $Toolbox = New-ShownWindow
    function Get-AppxPackage { throw 'no' }
    function Get-InstalledIndex { , @() }
    function Start-VersionQuery { }
    $window = New-TestWindow
    [void](Sync-InstalledMarkers)
    foreach ($app in $Toolbox.Manifest.apps) { if ($app.id -in '7zip', 'git') { $app.installed = $true; $app.installedVersion = '143.0.7499.170' } }
    Update-AppList
    $bad = @()
    foreach ($language in 'en', 'sk') {
        Set-WindowLanguage $language
        foreach ($case in @(@(960, ''), @(960, 'git'), @(1100, 'git'), @(1280, ''))) {
            Close-Detail
            Update-Navigation -Width $case[0]
            if ($case[1]) { Open-Detail $case[1] }
            foreach ($chip in 'ChipAll', 'ChipPreinstalled') {
                $Ui[$chip].IsChecked = $true
                Show-Page 'apps'
                Save-WindowImage $window $case[0] 640 (Join-Path $Toolbox.DataDir 'states.png')
                # Only what concerns the states; the rest is for the checks of the layouts.
                $words = (Get-Text 'Installed'), (Get-Text 'Unknown') | ForEach-Object { [regex]::Escape($_) }
                foreach ($problem in Find-LayoutProblems $window) { if ($problem -cmatch "'($($words -join '|'))'") { $bad += "$language $($case -join ' ') ${chip}: $problem" } }
                foreach ($row in $Rows['apps']) {
                    if ($row.Root.Visibility -ne 'Visible' -or $row.State.Visibility -ne 'Visible') { continue }
                    if ($row.State.ActualHeight -gt $row.State.FontSize * 1.33 * 1.5) { $bad += "$language $($case -join ' '): $($row.Id) state wraps" }
                }
            }
        }
    }
    Set-WindowLanguage 'en'
    if ($bad) { throw (($bad | Select-Object -First 8) -join '; ') }
    $true
}
