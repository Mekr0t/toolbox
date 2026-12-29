# The change plan in the window: list buttons, plan page, plan check, bar and
# the start of a run. Part of smoke-test.ps1, group 'window-plan'; uses the
# helpers of the window and plan tests. Nothing here installs, runs a plan,
# creates a restore point or uses the network: those functions are replaced.

function New-PlanSandbox {
    # The small catalog of the list tests; foxtrot is needed by golf, golf by hotel.
    $copy = New-ListSandbox
    foreach ($entry in @(@('foxtrot'), @('golf', 'foxtrot'), @('hotel', 'golf'))) {
        $app = @{ id = $entry[0]; name = $entry[0].Substring(0, 1).ToUpper() + $entry[0].Substring(1); category = 'Media'; installed = $false
                  description = 'x'; install = @(@{ type = 'winget'; id = "Test.$($entry[0])" }) }
        if ($entry[1]) { $app.requires = @($entry[1]) }
        $copy.Manifest.apps += $app
    }
    $copy.Manifest.scripts += @{ id = 'restore-point'; name = 'Restore point'; category = 'Maintenance'; description = 'x'; risk = 'low'
                                 restart = 'no'; reversible = 'unneeded'; run = 'payloads/point.ps1' }
    $copy
}

# In the scope of each check: a run is only written down, the PC is made up.
$PlanMocks = {
    $mock = @{ runs = 0; asks = 0; online = $true; free = 412GB; admin = $true }
    function Start-ToolboxPlan {
        param($Plan, $Title, $Restore, $Retry, $RestorePoint)
        $mock.runs++; $mock.plan = Get-StepText $Plan; $mock.steps = $Plan; $mock.point = $RestorePoint
        $true
    }
    function Get-PlanEnvironment { @{ Admin = $mock.admin; FreeBytes = $mock.free; Drive = 'C:'; Online = $mock.online; Winget = $null } }
    function Start-SourceCheck { $mock.asks++ }
    function Start-VersionQuery { }
    function Test-PointPolicy { [bool]$mock.policy }
    function Test-RestartPending { $false }
}

function Get-GuiPlanText { Get-StepText $Ui.Plan }

function Get-CheckText {
    # rank:title of every line, in order.
    @($Ui.PlanCheckList | ForEach-Object { '{0}:{1}' -f $_.Rank, $_.Title }) -join '; '
}

function Get-CheckButton {
    param([string] $Name)
    foreach ($line in $Ui.PlanChecks.Children) {
        foreach ($part in $line.Children[1].Children) {
            if ($part -isnot [Windows.Controls.WrapPanel]) { continue }
            foreach ($button in $part.Children) { if ([Windows.Automation.AutomationProperties]::GetName($button) -eq $Name) { return $button } }
        }
    }
    throw "no button '$Name' in: $(Get-CheckText)"
}

function Get-RemoveButton {
    param([string] $Key)
    @(Get-RemoveButtons | Where-Object { $_.Tag -eq $Key })[0]
}

function Complete-FakeRun {
    # The end of a run as the heartbeat sees it.
    param([bool] $Started, [string] $Status = 'Done', [string] $PointError, [string] $Id)
    $Sync.OperationId = $Id
    $Sync.Started = $Started; $Sync.Status = $Status; $Sync.Busy = $false
    $Sync.RestorePoint = if ($PointError) { 'failed' } else { '' }
    $Sync.RestorePointError = $PointError
    Complete-GuiRun
    $Sync.Started = $false; $Sync.RestorePoint = ''; $Sync.RestorePointError = ''; $Sync.OperationId = ''
}

Check 'window-plan: buttons over the lists add to the plan, clear their ticks and start nothing' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    foreach ($id in 'gamma', 'beta', 'delta') { (Get-ListRow $id).Cb.IsChecked = $true }
    if ($Ui.AppsCount.Text -ne 'Selected 3. Add to plan:') { throw $Ui.AppsCount.Text }
    Invoke-Click $Ui.BtnInstall
    if ((Get-GuiPlanText) -ne 'install:gamma' -or (@(Get-Checked 'apps' | ForEach-Object { $_.id }) -join ' ') -ne 'beta delta') { throw "install: $(Get-GuiPlanText)" }
    Invoke-Click $Ui.BtnUninstall
    if ((Get-GuiPlanText) -ne 'install:gamma uninstall:beta uninstall:delta' -or (Get-Checked 'apps')) { throw "uninstall: $(Get-GuiPlanText)" }
    # The bar tells what is planned, on every page but its own with "Review plan".
    if ($Ui.PlanBarTitle.Text -ne '3 planned changes' -or $Ui.PlanBarText.Text -ne '1 install, 2 removals' -or
        $Ui.BtnPlanReview.Visibility -ne 'Visible' -or $Ui.BtnPlanRun.Visibility -ne 'Collapsed' -or $Ui.StatusBox.Visibility -ne 'Collapsed' -or
        $Ui.BtnDetails.Visibility -ne 'Visible') { throw "bar: $($Ui.PlanBarTitle.Text) / $($Ui.PlanBarText.Text)" }
    Show-Page 'updates'
    Invoke-Click $Ui.BtnUpdateAll
    if ((Get-GuiPlanText) -ne 'install:gamma update:beta uninstall:delta' -or $Ui.BtnUpdateAll.Visibility -ne 'Collapsed') { throw "update all: $(Get-GuiPlanText)" }

    $Ui.TweakStates = @{ t1 = 'on'; t2 = 'off'; t3 = 'partly'; t4 = 'off' }
    Update-TweakList
    Show-Page 'tweaks'
    (Get-ListRow 't2' 'tweaks').Cb.IsChecked = $true
    Invoke-Click $Ui.BtnTweakApply
    (Get-ListRow 't1' 'tweaks').Cb.IsChecked = $true
    Invoke-Click $Ui.BtnTweakUndo
    Show-Page 'scripts'
    (Get-ListRow 's1' 'scripts').Cb.IsChecked = $true
    Invoke-Click $Ui.BtnRunScripts
    if ((Get-GuiPlanText) -notmatch 'tweak:t2 untweak:t1 script:s1$' -or (Get-Checked 'tweaks') -or (Get-Checked 'scripts')) { throw (Get-GuiPlanText) }
    if ($Ui.PlanBarText.Text -ne '1 install, 1 update, 1 removal, 2 tweaks, 1 script') { throw $Ui.PlanBarText.Text }
    Invoke-Click $Ui.BtnPlanClear
    -not $Ui.Plan.Count -and -not $mock.runs -and $Ui.PlanBox.Visibility -eq 'Collapsed' -and $Ui.StatusBox.Visibility -eq 'Visible'
}

Check 'window-plan: every row has its one action and takes it back' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $Toolbox.Manifest.apps += @{ id = 'unknown'; name = 'Unknown'; category = 'Media'; install = @(@{ type = 'winget'; id = 'x' }) }
    $window = New-ListWindow
    $Ui.TweakStates = @{ t1 = 'on'; t2 = 'off' }
    Update-TweakList
    $said = @(foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($row in $Rows[$kind]) { if ($row.Act.Visibility -eq 'Visible') { "$($row.Id)=$($row.Act.Content)" } else { "$($row.Id)=-" } }
    }) -join ' '
    # Up to date: none. Not scanned yet: none.
    $want = 'alpha=- beta=Update delta=Uninstall echo=- foxtrot=Install gamma=Install golf=Install hotel=Install unknown=- ' +
            't2=Apply t1=Undo t3=Apply t4=Apply restore-point=Run s2=Run s1=Run'
    if ($said -ne $want) { throw $said }
    $row = Get-ListRow 'gamma'
    $name = { [Windows.Automation.AutomationProperties]::GetName($row.Act) }
    if ((& $name) -ne 'Gamma: Install, add to plan') { throw (& $name) }
    Invoke-Click $row.Act
    if ((Get-GuiPlanText) -ne 'install:gamma' -or $row.Act.Content -ne 'In plan' -or $row.Act.Tag -ne 'planned' -or
        (& $name) -ne 'Gamma: in plan, Install' -or $row.Act.ToolTip -ne 'In plan: Install. Click to take it out.' -or $Ui.DetailId) { throw "planned: $(& $name)" }
    Invoke-Click $row.Act
    if ($Ui.Plan.Count -or $row.Act.Content -ne 'Install') { throw 'not taken out' }
    # What is planned shows also when it is not the main action.
    Add-GuiSteps (New-ActionSteps 'uninstall' (Get-ListRow 'alpha').Cb.Tag)
    if ((Get-ListRow 'alpha').Act.Visibility -ne 'Visible' -or (Get-ListRow 'alpha').Act.ToolTip -notmatch 'Uninstall') { throw 'a planned removal is not shown' }
    Invoke-Click (Get-ListRow 't1' 'tweaks').Act
    Invoke-Click (Get-ListRow 's2' 'scripts').Act
    if ((Get-GuiPlanText) -ne 'uninstall:alpha untweak:t1 script:s2') { throw (Get-GuiPlanText) }
    Set-WindowLanguage 'sk'
    $slovak = (Get-ListRow 't1' 'tweaks').Act.Content
    Set-WindowLanguage 'en'
    $slovak -ne 'In plan' -and -not $mock.runs
}

Check 'window-plan: the detail panel plans, shows it and takes it back' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Open-Detail 'beta'
    $press = { param($Tag) Invoke-Click @($Ui.DetailPanel.Children[1].Children | Where-Object { $_.Tag -eq $Tag })[0] }
    $said = { @($Ui.DetailPanel.Children[1].Children | ForEach-Object { $_.Content }) -join ', ' }
    & $press 'reinstall'
    if (-not $Ui.Plan[0].Reinstall -or (& $said) -ne 'Update, In plan: Reinstall, Uninstall') { throw "reinstall: $(& $said)" }
    & $press 'update'
    if ((Get-GuiPlanText) -ne 'update:beta' -or (& $said) -ne 'In plan: Update, Reinstall, Uninstall') { throw "update: $(& $said)" }
    & $press 'update'
    -not $Ui.Plan.Count -and (& $said) -eq 'Update, Reinstall, Uninstall' -and -not $mock.runs
}

Check 'window-plan: presets and imported lists join the plan, export writes it' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    $Toolbox.Manifest.presets[0].apps = @('alpha', 'gamma')
    $Ui.TweakStates = @{ t2 = 'off' }
    Add-GuiSteps (New-ActionSteps 'script' (Get-ListRow 's2' 'scripts').Cb.Tag)
    Add-PresetToPlan 'p'
    if ((Get-GuiPlanText) -ne 'script:s2 install:gamma tweak:t2 script:s1' -or $Ui.Page -ne 'plan') { throw "preset: $(Get-GuiPlanText)" }
    if ($Ui.PlanNoteText.Text -ne 'My preset: added 3, already in place 1.' -or
        (Get-LogText) -notmatch "'My preset': 3 added to the plan, 1 already in place") { throw $Ui.PlanNoteText.Text }
    if (@($NavPages | Where-Object { $Ui[(Get-NavName $_)].IsChecked }) -or $Ui.PageTitle.Text -ne 'Change plan') { throw 'the sidebar marks a page' }

    # Nothing ticked: the plan. The removal is not something to install from.
    Add-GuiSteps (New-ActionSteps 'uninstall' (Get-ListRow 'alpha').Cb.Tag)
    $list = Get-ExportSelection
    if ($list.FromInstalled -or ($list.apps -join ' ') -ne 'gamma' -or ($list.tweaks -join ' ') -ne 't2' -or ($list.scripts -join ' ') -ne 's2 s1') { throw 'export' }
    (Get-ListRow 'beta').Cb.IsChecked = $true
    if (((Get-ExportSelection).apps -join ' ') -ne 'beta') { throw 'ticks come first' }

    Set-GuiPlan
    $file = Join-Path $Toolbox.DataDir 'list.json'
    Write-ListFile -Path $file -Name 'Kitchen' -Apps 'alpha', 'foxtrot', 'nope' -Tweaks 't2' -Scripts @()
    Import-Selection $file
    if ((Get-GuiPlanText) -ne 'install:foxtrot tweak:t2' -or $Ui.PlanNoteText.Text -ne 'Kitchen: added 2, already in place 1. Not in this catalog: 1.') { throw $Ui.PlanNoteText.Text }
    # Without the states every tweak joins; all in place leaves an empty plan that says so.
    $Ui.TweakStates = $null
    Set-GuiPlan
    $Toolbox.Manifest.presets[0] = @{ id = 'q'; name = 'Q'; apps = @('alpha'); tweaks = @(); scripts = @() }
    $Ui.Presets = $null
    Add-PresetToPlan 'q'
    -not $Ui.Plan.Count -and $Ui.PlanEmpty.Visibility -eq 'Visible' -and $Ui.PlanScroll.Visibility -eq 'Collapsed' -and
        $Ui.PlanNoteText.Text -eq 'Q: added 0, already in place 1.' -and -not $mock.runs
}

Check 'window-plan: the page groups the steps and keeps risk, reversal and restart apart' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps @(
        New-ActionSteps 'script' @((Get-ListRow 's2' 'scripts').Cb.Tag, (Get-ListRow 'restore-point' 'scripts').Cb.Tag)
        New-ActionSteps 'untweak' (Get-ListRow 't1' 'tweaks').Cb.Tag
        New-ActionSteps 'tweak' (Get-ListRow 't3' 'tweaks').Cb.Tag
        New-ActionSteps 'uninstall' (Get-ListRow 'delta').Cb.Tag
        New-ActionSteps 'update' (Get-ListRow 'beta').Cb.Tag
        New-ActionSteps 'reinstall' (Get-ListRow 'alpha').Cb.Tag
        New-ActionSteps 'install' (Get-ListRow 'hotel').Cb.Tag)
    Show-Page 'plan'
    $said = @(foreach ($card in $Ui.PlanGroups.Children) {
        $card.Child.Children[0].Children[0].Text
        foreach ($root in $card.Child.Children | Select-Object -Skip 1) {
            $cells = $root.Child.Children
            $name = @($cells[1].Inlines | ForEach-Object { $_.Text }) -join ''
            '{0}|{1}|{2}|{3}' -f $name, $cells[2].Children[1].Text, $cells[3].Text, $cells[4].Text
        }
    }) -join "`n"
    $want = @('Install (4)', 'Alpha  installed again|Low|No|Maybe', 'Foxtrot  needed by Golf|Low|By uninstalling|Maybe',
        'Golf  needed by Hotel|Low|By uninstalling|Maybe', 'Hotel|Low|By uninstalling|Maybe',
        'Update (1)', "Beta  1.10 $([char]0x2192)$([char]0x00A0)2.0|Low|No|Maybe", 'Uninstall (1)', 'Delta|Advanced|Partly|Maybe',
        'Apply tweaks (1)', 'Tweak t3|High|Yes|Explorer only', 'Undo tweaks (1)', 'Tweak t1|Low|Yes|Not needed',
        'Run scripts (2)', 'Restore point  runs first|Low|Changes nothing|Not needed', 'Script two|High|Partly|Yes') -join "`n"
    if ($said -cne $want) { throw $said }
    $names = @(Get-RemoveButtons | ForEach-Object { [Windows.Automation.AutomationProperties]::GetName($_) })
    if ($names.Count -ne 10 -or $names[0] -ne 'Remove from plan: Alpha') { throw ($names -join ', ') }
    if ($Ui.PageSub.Text -ne '4 installs, 1 update, 1 removal, 2 tweaks, 2 scripts' -or $Ui.PlanBarTitle.Text -ne '10 changes ready') { throw $Ui.PageSub.Text }
    # The planned restore point: on, locked, and said why.
    if (-not $Ui.BoxPoint.IsChecked -or $Ui.BoxPoint.IsEnabled -or $Ui.BoxPointText.Text -ne 'Already in the plan, created only once.') { throw 'box' }
    # One repaint in another language and theme, nothing lost.
    Set-WindowLanguage 'sk'
    Set-WindowTheme 'light'
    if ($Ui.PlanGroups.Children[0].Child.Children[0].Children[0].Text -eq 'Install (4)' -or $Ui.PageTitle.Text -eq 'Change plan' -or
        $Ui.PlanBarTitle.Text -ne '10 zmien pripraven' + [char]0x00FD + 'ch') { throw "Slovak: $($Ui.PlanBarTitle.Text)" }
    Set-WindowLanguage 'en'
    $Ui.Plan.Count -eq 10
}

Check 'window-plan: a conflict stops the run, and each choice resolves it' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    $row = { param($Id) (Get-ListRow $Id).Cb.Tag }
    # Planned only: it can be dropped.
    $start = {
        $golf = & $row 'golf'; $fox = & $row 'foxtrot'
        $fox.installed = $true
        Set-GuiPlan
        Add-GuiSteps @((New-ActionSteps 'install' $golf), (New-ActionSteps 'uninstall' $fox))
        Show-Page 'plan'
        if ($Ui.BtnPlanRun.IsEnabled -or $Ui.PlanBarText.Text -ne 'Resolve the conflict in the plan check first' -or
            (Get-CheckText) -notmatch '^0:Dependency conflict; ') { throw "conflict: $(Get-CheckText)" }
        Start-PlanRun
        Invoke-Click $Ui.BtnPlanRun
        if ($mock.runs) { throw 'a conflict was run' }
    }
    & $start
    Invoke-Click (Get-CheckButton 'Keep Foxtrot')
    if ((Get-GuiPlanText) -ne 'install:golf' -or -not $Ui.BtnPlanRun.IsEnabled) { throw "keep: $(Get-GuiPlanText)" }
    & $start
    Invoke-Click (Get-CheckButton 'Drop Golf')
    if ((Get-GuiPlanText) -ne 'uninstall:foxtrot' -or -not $Ui.BtnPlanRun.IsEnabled) { throw "drop: $(Get-GuiPlanText)" }

    # On this PC: it goes with what it needs, also when it only has an update.
    foreach ($state in 'installed', 'update') {
        $golf = & $row 'golf'
        $golf.Remove('update'); $golf.installed = $state -eq 'installed'
        if ($state -eq 'update') { $golf.update = @{ Current = '1'; Available = '2' } }
        Set-GuiPlan
        Add-GuiSteps (New-ActionSteps 'uninstall' (& $row 'foxtrot'))
        if ($state -eq 'update') { Add-GuiSteps (New-ActionSteps 'update' $golf) }
        [void](Get-CheckButton 'Also uninstall Golf')
    }
    $golf.Remove('update'); $golf.installed = $true
    Set-GuiPlan
    Add-GuiSteps (New-ActionSteps 'uninstall' (& $row 'foxtrot'))
    Invoke-Click (Get-CheckButton 'Also uninstall Golf')
    if ((Get-GuiPlanText) -ne 'uninstall:foxtrot uninstall:golf') { throw "both: $(Get-GuiPlanText)" }

    # Missing, as after a scan that no longer finds it.
    $golf.installed = $false
    Set-GuiPlan
    Add-GuiSteps (New-ActionSteps 'install' $golf)
    (& $row 'foxtrot').installed = $false
    Sync-GuiPlan
    if ((Get-CheckText) -notmatch '^0:Missing dependency' -or $Ui.BtnPlanRun.IsEnabled) { throw "missing: $(Get-CheckText)" }
    Invoke-Click (Get-CheckButton 'Add Foxtrot')
    (Get-GuiPlanText) -eq 'install:golf install:foxtrot' -and $Ui.BtnPlanRun.IsEnabled -and -not $mock.runs
}

Check 'window-plan: removing what others need asks first' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'hotel').Cb.Tag)
    Show-Page 'plan'
    if ((Get-GuiPlanText) -ne 'install:hotel install:golf install:foxtrot') { throw (Get-GuiPlanText) }
    Invoke-Click (Get-RemoveButton 'apps:foxtrot')
    if ($Ui.AskBox.Visibility -ne 'Visible' -or $Ui.PlanAskText.Text -ne 'Hotel, Golf cannot be installed without Foxtrot.' -or
        $Ui.BtnAskDrop.Content -ne 'Also remove Hotel, Golf' -or $Ui.Plan.Count -ne 3) { throw "question: $($Ui.PlanAskText.Text)" }
    Invoke-Click $Ui.BtnAskKeep
    if ($Ui.AskBox.Visibility -ne 'Collapsed' -or $Ui.Plan.Count -ne 3) { throw 'keep' }

    # From a list as well; Esc closes it.
    Show-Page 'apps'
    Invoke-Click (Get-ListRow 'golf').Act
    if ($Ui.PlanAskText.Text -ne 'Hotel cannot be installed without Golf.') { throw $Ui.PlanAskText.Text }
    $source = New-Object Windows.Interop.HwndSource((New-Object Windows.Interop.HwndSourceParameters('probe')))
    try {
        $key = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, $source, 0, [Windows.Input.Key]::Escape)
        $key.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent
        $window.RaiseEvent($key)
    } finally { $source.Dispose() }
    if ($Ui.PlanAsk -or $Ui.AskBox.Visibility -ne 'Collapsed' -or -not $key.Handled) { throw 'Esc' }
    Invoke-Click (Get-ListRow 'golf').Act
    Invoke-Click $Ui.BtnAskDrop
    if ($Ui.Plan.Count) { throw "the unneeded requirement stayed: $(Get-GuiPlanText)" }
    # Nothing depends on the last one: no question.
    Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'hotel').Cb.Tag)
    Request-PlanRemoval 'apps:hotel'
    if ($Ui.PlanAsk -or $Ui.Plan.Count) { throw 'asked without a reason' }
    (Get-ShortList 'A', 'B', 'C') -eq 'A, B, C' -and (Get-ShortList 'A', 'B', 'C', 'D', 'E') -eq 'A, B and 3 more'
}

Check 'window-plan: a higher risk has to be accepted, and again for another step' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps (New-ActionSteps 'tweak' (Get-ListRow 't3' 'tweaks').Cb.Tag)
    Show-Page 'plan'
    if ($Ui.RiskArea.Visibility -ne 'Visible' -or $Ui.BoxRiskText.Text -ne 'Tweak t3' -or $Ui.BoxRisk.IsChecked -or
        $Ui.BtnPlanRun.IsEnabled -or $Ui.PlanBarText.Text -ne 'Confirm the higher risk first') { throw 'not asked' }
    Invoke-Click $Ui.BtnPlanRun   # a click that is older than the block
    if ($mock.runs) { throw 'ran without the agreement' }
    $Ui.BoxRisk.IsChecked = $true
    if (-not $Ui.BtnPlanRun.IsEnabled) { throw 'accepted, and still blocked' }
    # A harmless step changes nothing about it, another risky one does.
    Add-GuiSteps (New-ActionSteps 'tweak' (Get-ListRow 't1' 'tweaks').Cb.Tag)
    if (-not $Ui.BoxRisk.IsChecked) { throw 'withdrawn without a reason' }
    Add-GuiSteps (New-ActionSteps 'script' (Get-ListRow 's2' 'scripts').Cb.Tag)
    if ($Ui.BoxRisk.IsChecked -or $Ui.BtnPlanRun.IsEnabled -or $Ui.BoxRiskText.Text -ne 'Tweak t3, Script two') { throw 'not withdrawn' }
    # The setting turns the question off, at once.
    $Ui.SetRisk.IsChecked = $false
    if ($Ui.RiskArea.Visibility -ne 'Collapsed' -or -not $Ui.BtnPlanRun.IsEnabled -or (Read-SavedSettings).confirmRisk) { throw 'the setting is ignored' }
    $Ui.SetRisk.IsChecked = $true
    -not $Ui.BtnPlanRun.IsEnabled -and (Read-SavedSettings).confirmRisk -and -not $mock.runs
}

Check 'window-plan: the restore point follows the setting, and this plan only' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    $add = { Add-GuiSteps (New-ActionSteps 'tweak' (Get-ListRow 't1' 'tweaks').Cb.Tag) }
    & $add
    Show-Page 'plan'
    if (-not $Ui.BoxPoint.IsChecked) { throw 'not on by default' }
    $Ui.BoxPoint.IsChecked = $false
    if (-not $Settings.restorePoint -or $Ui.SetPoint.IsChecked -ne $true) { throw 'the choice of one plan changed the setting' }
    Set-GuiPlan
    & $add
    if (-not $Ui.BoxPoint.IsChecked) { throw 'the choice outlived its plan' }
    $Ui.SetPoint.IsChecked = $false
    if ($Ui.BoxPoint.IsChecked -or (Read-SavedSettings).restorePoint) { throw 'the setting is ignored' }
    Invoke-Click $Ui.BtnPlanRun
    if ($mock.runs -ne 1 -or $mock.point -ne $false) { throw 'run without a point' }
    Complete-FakeRun $true
    & $add
    Show-Page 'plan'
    $Ui.BoxPoint.IsChecked = $true
    Invoke-Click $Ui.BtnPlanRun
    $mock.point -eq $true -and -not (Read-SavedSettings).restorePoint
}

Check 'window-plan: offline blocks installs, a silent source does not' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    $mock.online = $false; $mock.free = 9.96GB; $mock.admin = $false
    Add-GuiSteps @((New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag), (New-ActionSteps 'update' (Get-ListRow 'beta').Cb.Tag),
                   (New-ActionSteps 'script' (Get-ListRow 's1' 'scripts').Cb.Tag))
    Show-Page 'plan'
    if ((Get-CheckText) -ne '0:2 items need the internet; 1:9.9 GB free on drive C:; 1:Toolbox does not run as administrator') { throw (Get-CheckText) }
    if ($Ui.BtnPlanRun.IsEnabled -or $Ui.PlanBarText.Text -ne 'Waiting for an internet connection') { throw 'not blocked' }
    Step-PlanCheck
    if ($mock.asks) { throw 'asked the sources while offline' }
    Invoke-Click (Get-CheckButton 'Remove them')
    if ((Get-GuiPlanText) -ne 'script:s1' -or -not $Ui.BtnPlanRun.IsEnabled) { throw (Get-GuiPlanText) }
    # Back online: noticed by itself; nothing is claimed before the answer.
    Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag)
    $mock.online = $true; $mock.free = 412.9GB; $mock.admin = $true
    $Ui.PlanEnv.At = [DateTime]::UtcNow.AddSeconds(-6)
    Step-PlanCheck
    if ($mock.asks -ne 1 -or (Get-CheckText) -ne '2:Checking install sources; 2:412 GB free on drive C:; 2:Toolbox runs as administrator' -or
        -not $Ui.BtnPlanRun.IsEnabled) { throw "online: $($mock.asks) $(Get-CheckText)" }

    # The answer of the check in the background, made up.
    $answer = {
        param($Error, $Winget)
        $shell = [powershell]::Create()
        [void]$shell.AddScript('param($e, $w) @{ Error = $e; Winget = $w }').AddArgument($Error).AddArgument($Winget)
        $Ui.SourceCheck = @{ Shell = $shell; Handle = $shell.BeginInvoke() }
        Wait-For { $Ui.SourceCheck.Handle.IsCompleted }
        Step-PlanCheck
    }
    & $answer 'timed out' $true
    if ((Get-CheckText) -notmatch '^1:Install sources do not answer; ' -or -not $Ui.BtnPlanRun.IsEnabled) { throw "silent: $(Get-CheckText)" }
    Step-PlanCheck
    if ($mock.asks -ne 1) { throw 'asked again within five minutes' }
    Invoke-Click (Get-CheckButton 'Try again')
    if ($mock.asks -ne 2 -or (Get-CheckText) -notmatch '2:Checking install sources') { throw 'try again' }
    & $answer '' $false
    if ((Get-CheckText) -notmatch '^1:winget is missing, Toolbox installs it first; 2:Install sources are available') { throw "winget: $(Get-CheckText)" }
    $Ui.SourceResult.At = [DateTime]::UtcNow.AddMinutes(-6)
    Step-PlanCheck
    if ($mock.asks -ne 3) { throw 'the answer never gets old' }
    # An answer from before the connection was lost says nothing about now.
    & $answer '' $true
    foreach ($online in $false, $true) {
        $mock.online = $online
        $Ui.PlanEnv.At = [DateTime]::UtcNow.AddSeconds(-6)
        Step-PlanCheck
    }
    if ($mock.asks -ne 4 -or (Get-CheckText) -notmatch '2:Checking install sources') { throw "back online: $($mock.asks) $(Get-CheckText)" }
    # A plan without installs says nothing about sources and does not ask.
    $Ui.SourceResult = $null
    Set-GuiPlan
    Add-GuiSteps (New-ActionSteps 'script' (Get-ListRow 's2' 'scripts').Cb.Tag)
    Step-PlanCheck
    if ($mock.asks -ne 4 -or (Get-CheckText) -ne '1:1 operation needs a restart; 2:412 GB free on drive C:; 2:Toolbox runs as administrator') { throw (Get-CheckText) }
    # Offline is seen again at the start, whatever the page says.
    Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag)
    $Ui.BoxRisk.IsChecked = $true
    $mock.online = $false
    Invoke-Click $Ui.BtnPlanRun
    -not $mock.runs -and -not $Ui.BtnPlanRun.IsEnabled
}

Check 'window-plan: the source check answers in the background and can be stopped' {
    # The real function, against a port of this PC where nobody listens.
    $Toolbox = New-PlanSandbox
    $window = New-ListWindow
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        $SourceUrl = "http://127.0.0.1:$($listener.LocalEndpoint.Port)/source.msix"
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Start-SourceCheck
        if ($watch.ElapsedMilliseconds -gt 1000) { throw "the window waited $($watch.ElapsedMilliseconds) ms" }
        Wait-For { $listener.Pending() }
        $client = $listener.AcceptTcpClient()
        $stream = $client.GetStream()
        $buffer = New-Object byte[] 4096
        $asked = [Text.Encoding]::ASCII.GetString($buffer, 0, $stream.Read($buffer, 0, 4096))
        $reply = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Length: 5`r`nConnection: close`r`n`r`n")
        $stream.Write($reply, 0, $reply.Length)
        $client.Close()
        Wait-For { $Ui.SourceCheck.Handle.IsCompleted }
        Step-PlanCheck
        if ($asked -notmatch '^HEAD /source\.msix ' -or $Ui.SourceResult.Error -or $Ui.SourceResult.Winget -isnot [bool]) { throw "$asked / $($Ui.SourceResult.Error)" }
        Start-SourceCheck
        Stop-SourceCheck
        if ($Ui.SourceCheck) { throw 'not stopped' }
    } finally { $listener.Stop() }
    Start-SourceCheck
    Wait-For { $Ui.SourceCheck.Handle.IsCompleted }
    Step-PlanCheck
    [bool]$Ui.SourceResult.Error
}

Check 'window-plan: a run gets the ordered plan, locks it, and empties it when it has started' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps @((New-ActionSteps 'script' (Get-ListRow 's1' 'scripts').Cb.Tag), (New-ActionSteps 'reinstall' (Get-ListRow 'alpha').Cb.Tag),
                   (New-ActionSteps 'install' (Get-ListRow 'golf').Cb.Tag), (New-ActionSteps 'update' (Get-ListRow 'beta').Cb.Tag))
    Invoke-Click $Ui.BtnPlanReview
    if ($Ui.Page -ne 'plan' -or $Ui.BtnPlanRun.Content -ne 'Run 5 changes') { throw $Ui.BtnPlanRun.Content }
    Invoke-Click $Ui.BtnPlanRun
    if ($mock.plan -ne 'install:alpha install:foxtrot install:golf update:beta script:s1' -or -not $mock.point -or
        -not $mock.steps[0].Reinstall -or $Toolbox.Reinstall) { throw "ran $($mock.plan)" }

    # Locked: nothing changes it, and the bar is the status of the run.
    $before = Get-GuiPlanText
    Show-Page 'plan'
    $live = @(Get-RemoveButtons) + $Ui.BoxPoint + (Get-ListRow 'gamma').Act + (Get-ListRow 't1' 'tweaks').Act | Where-Object { $_.IsEnabled }
    if ($live -or $Ui.StatusBox.Visibility -ne 'Visible' -or $Ui.PlanButtons.Visibility -ne 'Collapsed' -or -not $Ui.BtnStop.IsEnabled) { throw 'not locked' }
    Invoke-Click (Get-RemoveButton 'scripts:s1')
    Invoke-Click $Ui.BtnPlanClear
    Invoke-Click $Ui.BtnPlanRun
    Invoke-Click (Get-ListRow 'gamma').Act
    Add-PresetToPlan 'p'
    (Get-ListRow 'foxtrot').Cb.Tag.installed = $true
    Sync-GuiPlan
    if ((Get-GuiPlanText) -ne $before -or $mock.runs -ne 1) { throw "changed during the run: $(Get-GuiPlanText)" }

    # Over: the plan is empty, History has the new operation and the page stays.
    $op = New-Operation -Kind 'run' -Title 'x' -Plan $mock.steps
    $op.status = 'done'; Save-Operation $op
    Complete-FakeRun $true -Id $op.id
    if ($Ui.Plan.Count -or $Ui.Page -ne 'plan' -or $Ui.StatusBox.Visibility -ne 'Visible') { throw 'the end' }
    Open-HistoryRow $op.id
    Show-Page 'history'
    Wait-Records
    if ($Ui.Page -ne 'history' -or -not $Ui.HistoryRows[$op.id].Detail) { throw 'not in the history' }
    if ((Get-ListRow 'beta').Cb.Tag['update'] -or -not $Ui.QueryDue) { throw 'a stale update marker' }
    # On another page the user is left alone.
    Add-GuiSteps (New-ActionSteps 'script' (Get-ListRow 's1' 'scripts').Cb.Tag)
    Show-Page 'plan'
    Invoke-Click $Ui.BtnPlanRun
    Show-Page 'tweaks'
    Complete-FakeRun $true
    if ($Ui.Page -ne 'tweaks' -or $Ui.Plan.Count) { throw 'led away' }
    # A run of the History page is no plan: this one stays.
    Add-GuiSteps (New-ActionSteps 'script' (Get-ListRow 's1' 'scripts').Cb.Tag)
    Start-GuiPlan -Parameters @{ Retry = @{ Id = $op.id } }
    Complete-FakeRun $true
    Show-Page 'history'
    (Get-GuiPlanText) -eq 'script:s1' -and $Ui.PlanBox.Visibility -eq 'Visible'
}

Check 'window-plan: a run that did not begin keeps the plan and says why' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps (New-ActionSteps 'update' (Get-ListRow 'beta').Cb.Tag)
    Show-Page 'plan'
    foreach ($status in 'Another Toolbox operation is running', 'Cancelled') {
        Invoke-Click $Ui.BtnPlanRun
        Complete-FakeRun $false $status
        if ((Get-GuiPlanText) -ne 'update:beta' -or $Ui.PlanNoteText.Text -ne $status -or $Ui.Page -ne 'plan' -or
            $Ui.FailBox.Visibility -ne 'Collapsed' -or -not $Ui.BtnPlanRun.IsEnabled -or -not (Get-ListRow 'beta').Cb.Tag['update']) { throw "$status : $($Ui.PlanNoteText.Text)" }
    }
    $mock.runs -eq 2
}

Check 'window-plan: a failed restore point offers another try, going on without it, or nothing' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    $point = (Get-ListRow 'restore-point' 'scripts').Cb.Tag
    Add-GuiSteps @((New-ActionSteps 'script' $point), (New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag))
    Show-Page 'plan'
    $fail = { param($Why) Complete-FakeRun $false 'The restore point could not be created' $Why }
    Invoke-Click $Ui.BtnPlanRun
    & $fail 'The service is disabled (0x80070422)'
    if ($Ui.FailBox.Visibility -ne 'Visible' -or $Ui.PageTitle.Text -ne 'The restore point could not be created' -or
        $Ui.PageSub.Text -ne 'Nothing was changed yet' -or $Ui.PlanFailTitle.Text -ne 'System protection is off and could not be turned on' -or
        $Ui.PlanFailDetail.Text -ne 'Message: The service is disabled (0x80070422)' -or $Ui.Plan.Count -ne 2) { throw "card: $($Ui.PlanFailTitle.Text)" }
    foreach ($case in @(@('System Restore is turned off', 'System protection is off and could not be turned on'),
                        @('Turned off by group policy', 'A policy of this PC keeps System Restore off'), @('disk full', 'Windows did not create the restore point'))) {
        if ((Get-PointFailText $case[0]) -ne $case[1]) { throw "$($case[0]): $(Get-PointFailText $case[0])" }
    }
    $mock.policy = $true
    if ((Get-PointFailText 'x') -ne 'A policy of this PC keeps System Restore off') { throw 'policy' }
    $mock.policy = $false

    Invoke-Click $Ui.BtnPointRetry
    if ($mock.runs -ne 2 -or $mock.point -ne $true -or $mock.plan -ne 'script:restore-point install:gamma' -or $Ui.FailBox.Visibility -ne 'Collapsed') { throw 'retry' }
    & $fail 'x'
    # "Try again" means the restore point, also after the box was cleared.
    $Ui.PlanPoint = $false
    Set-GuiPlan -Plan @(Remove-PlanSteps -Plan $Ui.Plan -Keys 'scripts:restore-point')
    $Ui.PlanFail = 'x'
    Invoke-Click $Ui.BtnPointRetry
    if ($mock.runs -ne 3 -or $mock.point -ne $true) { throw 'retry without a restore point' }
    & $fail 'x'
    Add-GuiSteps (New-ActionSteps 'script' $point)
    $Ui.PlanFail = 'x'
    Invoke-Click $Ui.BtnPointCancel
    if ($mock.runs -ne 3 -or $Ui.FailBox.Visibility -ne 'Collapsed' -or $Ui.Plan.Count -ne 2 -or $Ui.PageTitle.Text -ne 'Change plan') { throw 'cancel' }
    Invoke-Click $Ui.BtnPlanRun
    & $fail 'x'
    Invoke-Click $Ui.BtnPointSkip
    if ($mock.runs -ne 5 -or $mock.point -ne $false -or $mock.plan -ne 'install:gamma') { throw "without it: $($mock.plan)" }
    Complete-FakeRun $true
    # Only the restore point planned: there is nothing to go on with.
    Add-GuiSteps (New-ActionSteps 'script' $point)
    Show-Page 'plan'
    Invoke-Click $Ui.BtnPlanRun
    & $fail 'x'
    if ($Ui.BtnPointSkip.Visibility -ne 'Collapsed') { throw 'offers an empty run' }
    # The two statuses of the worker, in Slovak.
    Set-TextLanguage 'sk'
    $said = @('Creating a restore point', 'The restore point could not be created' | Where-Object { (Convert-StatusText $_) -eq $_ })
    Set-TextLanguage 'en'
    -not $said
}

Check 'window-plan: what a scan finds done leaves the plan, updates only after winget was asked' {
    $Toolbox = New-PlanSandbox
    . $PlanMocks
    $window = New-ListWindow
    Add-GuiSteps @((New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag), (New-ActionSteps 'update' (Get-ListRow 'beta').Cb.Tag),
                   (New-ActionSteps 'uninstall' (Get-ListRow 'delta').Cb.Tag), (New-ActionSteps 'reinstall' (Get-ListRow 'alpha').Cb.Tag))
    Show-Page 'plan'
    (Get-ListRow 'gamma').Cb.Tag.installed = $true
    (Get-ListRow 'delta').Cb.Tag.installed = $false
    (Get-ListRow 'beta').Cb.Tag.Remove('update')
    Sync-GuiPlan
    if ((Get-GuiPlanText) -ne 'update:beta install:alpha' -or (Get-LogText) -notmatch 'taken out of the plan: Gamma, Delta') { throw (Get-GuiPlanText) }
    # The real step of the heartbeat: a failed query knows nothing, a good one does.
    $start = Get-Command Start-UpdateQuery
    $ask = { param($Line) $Ui.Query = & $start -Path $PowerShellExe -Arguments $Line; Wait-For { $Ui.Query.Handle.IsCompleted }; Step-UpdateQuery }
    & $ask '-NoProfile -Command exit 9'
    if ((Get-GuiPlanText) -ne 'update:beta install:alpha') { throw 'a failed query dropped an update' }
    & $ask "-NoProfile -Command `"'Other  Test.other  1.0  1.5  winget'`""
    (Get-GuiPlanText) -eq 'install:alpha' -and $Ui.PageSub.Text -eq '1 install'
}

Check 'window-plan: a reinstall that failed is retried as one' {
    $Toolbox = New-PlanSandbox
    $alpha = $Toolbox.Manifest.apps[1]
    $op = New-Operation -Kind 'run' -Title 'x' -Plan @(@{ Kind = 'install'; Item = $alpha; Reinstall = $true }, @{ Kind = 'install'; Item = $Toolbox.Manifest.apps[0] })
    $op.status = 'failed'; foreach ($action in $op.actions) { $action.status = 'failed' }
    Save-Operation $op
    $plan = @(Get-RetryPlan -Operation (Read-Operation $op.id) -Catalog $Toolbox.Manifest)
    $op.actions[0].Remove('reinstall')   # as written by an older Toolbox
    Save-Operation $op
    $old = @(Get-RetryPlan -Operation (Read-Operation $op.id) -Catalog $Toolbox.Manifest)
    $plan[0].Reinstall -eq $true -and -not $plan[1].Reinstall -and $old.Count -eq 2 -and -not $old[0].Reinstall
}

Check 'window-plan: the plan is readable at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    foreach ($app in $Toolbox.Manifest.apps) {
        $app.installed = $app.id -in '7zip', 'git', 'brave', 'bitwarden', 'discord', 'winfsp' -or $app.category -eq 'Debloat'
        $app.installedVersion = '26.03'
        $update = $LongUpdates[[string](Get-AppWingetId $app)]
        if ($update) { $app.installedVersion = $update.Current }
    }
    $window = New-TestWindow
    Set-AvailableUpdates $LongUpdates
    $Ui.TweakStates = @{}
    foreach ($tweak in $Toolbox.Manifest.tweaks) { $Ui.TweakStates[$tweak.id] = 'off' }
    $Ui.TweakStates['no-startup-delay'] = 'on'
    Update-TweakList
    $Ui.RestartPending.Visibility = 'Visible'
    $entry = { param($Kind, [string[]] $Ids) foreach ($id in $Ids) { (Get-ListRow $id $Kind).Cb.Tag } }
    $debloat = @($Toolbox.Manifest.apps | Where-Object { $_.category -eq 'Debloat' } | Select-Object -First 2)
    $winfsp = & $entry 'apps' 'winfsp'
    $full = {
        $winfsp.installed = $false
        Add-GuiSteps @(
            New-ActionSteps 'install' (& $entry 'apps' 'obs', 'vlc', 'docker', 'vcredist-x64', 'sshfs-win')
            New-ActionSteps 'update' (& $entry 'apps' 'git', 'brave', 'bitwarden')
            New-ActionSteps 'uninstall' $debloat
            New-ActionSteps 'reinstall' (& $entry 'apps' 'discord')
            New-ActionSteps 'tweak' (& $entry 'tweaks' 'disable-hibernation', 'disable-recall', 'dark-mode')
            New-ActionSteps 'untweak' (& $entry 'tweaks' 'no-startup-delay')
            New-ActionSteps 'script' (& $entry 'scripts' 'flush-dns', 'clean-temp'))
        $Ui.SourceResult = @{ Winget = $true; Error = ''; At = [DateTime]::UtcNow }
    }
    $views = [ordered]@{
        full     = { & $full; Show-Page 'plan' }
        bottom   = { & $full; Show-Page 'plan'; $Ui.PlanScroll.ScrollToBottom() }
        conflict = {
            $winfsp.installed = $true
            Add-GuiSteps @(
                New-ActionSteps 'install' (& $entry 'apps' 'sshfs-win', 'obs')
                New-ActionSteps 'uninstall' $winfsp
                New-ActionSteps 'tweak' (& $entry 'tweaks' 'disable-recall'))
            $Ui.SourceResult = @{ Winget = $false; Error = 'x'; At = [DateTime]::UtcNow }
            Show-Page 'plan'
        }
        question = { & $full; Show-Page 'plan'; Update-PlanViews; Request-PlanRemoval 'apps:winfsp' }
        failed   = { & $full; $Ui.PlanFail = 'The service cannot be started because it is disabled. (0x80070422)'; Show-Page 'plan'; Update-PlanViews }
        offline  = { & $full; $mock.online = $false; [void](Update-PlanEnvironment -Force); Show-Page 'plan' }
        empty    = { Show-Page 'plan' }
        apps     = { & $full; foreach ($id in 'brave', 'bruno', '7zip') { (Get-ListRow $id).Cb.IsChecked = $true }; Show-Page 'apps' }
        detail   = { & $full; Show-Page 'apps'; Open-Detail 'brave' }
        updates  = { & $full; Show-Page 'updates' }
        tweaks   = { & $full; (Get-ListRow 'disable-recall' 'tweaks').Toggle.IsChecked = $true; Show-Page 'tweaks' }
        scripts  = { & $full; Show-Page 'scripts' }
        settings = { & $full; Show-Page 'settings' }
    }
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    foreach ($language in 'en', 'sk') {
        Set-WindowLanguage $language
        foreach ($size in @(960, 640), @(1280, 800)) {
            foreach ($view in $views.Keys) {
                Close-Detail
                $mock.online = $true
                [void](Update-PlanEnvironment -Force)
                Set-GuiPlan
                foreach ($kind in 'apps', 'tweaks', 'scripts') { Set-Ticks $Rows[$kind] { $false } }
                foreach ($row in $Rows['tweaks']) { $row.Toggle.IsChecked = $false }
                $Ui.PlanScroll.ScrollToTop()
                Update-Navigation -Width $size[0]
                # A hidden window keeps the button as wide as its old text; a shown one does not.
                $Ui.BtnPlanRun.Content = $null
                & $views[$view]
                if ($view -ne 'question') { Update-PlanViews }   # as the next heartbeat does
                # Laid out before the colours change, see the pages test in window-tests.ps1.
                Save-WindowImage $window $size[0] $size[1] (Join-Path $Toolbox.DataDir 'probe.png')
                foreach ($theme in 'dark', 'light') {
                    Set-WindowTheme $theme
                    $path = Join-Path $shots ('plan-{0}-{1}-{2}-{3}x{4}.png' -f $view, $language, $theme, $size[0], $size[1])
                    Save-WindowImage $window $size[0] $size[1] $path
                    foreach ($problem in Find-LayoutProblems $window) { $bad += "$view $language $theme $($size[0]): $problem" }
                }
                # Side by side at the width of the design, one above the other in a small window.
                $beside = [Windows.Controls.Grid]::GetColumn($Ui.PlanSide) -eq 1
                if ($beside -ne ($size[0] -eq 1280)) { $bad += "$view $($size[0]): the plan check is in the wrong place" }
            }
        }
    }
    # The sidebar opened in the smallest window.
    Set-GuiPlan
    & $full
    # A hidden window is laid out wider in between, which would close it again.
    $navigate = ${function:Update-Navigation}
    function Update-Navigation { & $navigate -Width 960 }
    Update-Navigation
    $Ui.NavPeek = $true
    foreach ($page in 'plan', 'apps', 'tweaks', 'scripts') {
        Show-Page $page
        if ($page -eq 'plan') { Request-PlanRemoval 'apps:winfsp' } else { Close-PlanAsk }
        Update-Navigation
        Save-WindowImage $window 960 640 (Join-Path $shots "plan-peek-$page.png")
        if (-not $Ui.NavOpen) { $bad += "peek ${page}: the sidebar closed again" }
        foreach ($problem in Find-LayoutProblems $window) { $bad += "peek ${page}: $problem" }
    }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
    $true
}
