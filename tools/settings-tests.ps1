# The settings page: installs, safety, history and the log. Part of
# smoke-test.ps1, group 'settings'; uses the helpers of the other window tests.
# What the settings do in a run is in run-tests.ps1, how old history is deleted in
# backup-tests.ps1. Nothing here runs a plan or opens anything.

$SettingMocks = {
    . $PlanMocks
    function Start-ToolboxPlan { param($Plan, $Title, $Restore, $Retry, $RestorePoint, $Options) $mock.runs++; $mock.options = $Options; $true }
}

function Get-OptionText {
    param([hashtable] $Options)
    @($Options.Keys | Sort-Object | ForEach-Object { "$_=$($Options[$_])" }) -join ' '
}

Check 'settings: the choices are saved at once and reach every run' {
    $Toolbox = New-PlanSandbox
    . $SettingMocks
    # A file of an older Toolbox stays valid.
    [IO.File]::WriteAllText($Toolbox.SettingsFile, '{"schema":1,"start":"history","confirmRisk":false}')
    $window = New-ListWindow
    Assert-Text (Get-OptionText (Get-RunOptions)) 'AddNeeds=True Detail=False Manager=winget Retries=1 Wait=10'
    if ($Settings.start -ne 'history' -or $Settings.confirmRisk) { throw 'the old file' }
    if ($Ui.SetRetries.SelectedItem.Tag -ne '1' -or $Ui.SetKeep.SelectedItem.Tag -ne 'all' -or -not $Ui.SetNeeds.IsChecked) { throw 'the page shows something else' }
    Select-Item $Ui.SetManager 'choco'
    Select-Item $Ui.SetRetries '2'
    $Ui.SetNeeds.IsChecked = $false
    $Ui.SetSkip.IsChecked = $false
    $Ui.SetDiagnostic.IsChecked = $true
    $saved = Read-SavedSettings
    Assert-Text "$($saved.manager) $($saved.retries) $($saved.addNeeds) $($saved.skipInstalled) $($saved.diagnostic)" 'choco 2 False False True'
    foreach ($run in @{ Plan = @(Step-Of 'install' (Get-ListRow 'foxtrot').Cb.Tag) }, @{ Retry = @{ Id = 'x' } }, @{ Restore = @{ Id = 'x' } }) {
        $mock.options = $null
        Start-GuiPlan -Parameters $run
        Set-Busy $false
        Assert-Text (Get-OptionText $mock.options) 'AddNeeds=False Detail=True Manager=choco Retries=2 Wait=10'
    }
    # A change of language keeps the choice and shows it in the new words.
    Set-WindowLanguage 'sk'
    if ($Ui.SetRetries.SelectedItem.Tag -ne '2' -or $Ui.SetRetries.SelectedItem.Content -ne '2 opakovania' -or (Read-SavedSettings).retries -ne 2) { throw 'language' }
    # Values that are not allowed fall back.
    foreach ($bad in '{"schema":1,"retries":3,"manager":"scoop","keepHistory":90,"addNeeds":"no"}') {
        [IO.File]::WriteAllText($Toolbox.SettingsFile, $bad)
        Read-Settings
        Assert-Text "$($Settings.retries) $($Settings.manager) $($Settings.keepHistory) $($Settings.addNeeds)" '1 winget all True'
    }
    Show-Page 'settings'
    $Ui.FilesDue = $false
    function Start-FileQuery { $Ui.FilesDue = $false }
    Invoke-Click $Ui.BtnOpenBackups
    $Ui.Page -eq 'backups'
}

Check 'settings: dependencies, sources and lists follow the settings' {
    $Toolbox = New-PlanSandbox
    . $SettingMocks
    $window = New-ListWindow
    $hotel = (Get-ListRow 'hotel').Cb.Tag
    $Ui.SetNeeds.IsChecked = $false
    Add-GuiSteps (New-ActionSteps 'install' $hotel)
    Show-Page 'plan'
    if ((Get-GuiPlanText) -ne 'install:hotel' -or $Ui.BtnPlanRun.IsEnabled -or (Get-CheckText) -notmatch '0:Missing dependency') { throw (Get-CheckText) }
    Invoke-Click (Get-CheckButton 'Add Golf')
    if ((Get-GuiPlanText) -ne 'install:hotel install:golf' -or $Ui.BtnPlanRun.IsEnabled) { throw "added: $(Get-GuiPlanText)" }
    if ((@(Get-DetailFields $hotel | ForEach-Object { $_ -join '=' }) -join ';') -match 'automatically') { throw 'the panel promises to add them' }
    # On again: the plan gets what it lacks at once. Off takes nothing out.
    $Ui.SetNeeds.IsChecked = $true
    if ((Get-GuiPlanText) -ne 'install:hotel install:golf install:foxtrot' -or -not $Ui.BtnPlanRun.IsEnabled) { throw "on: $(Get-GuiPlanText)" }
    $Ui.SetNeeds.IsChecked = $false
    if ($Ui.Plan.Count -ne 3) { throw 'off' }
    $Ui.SetNeeds.IsChecked = $true

    # The first source and its missing manager.
    $fields = { @(Get-DetailFields (Get-ListRow 'gamma').Cb.Tag | Where-Object { $_[0] -match 'ource' } | ForEach-Object { $_[1] }) -join ' | ' }
    Assert-Text (& $fields) 'winget: Test.gamma | choco: gamma'
    Set-GuiPlan @(Step-Of 'install' (Get-ListRow 'gamma').Cb.Tag)
    $Ui.SourceResult = @{ Winget = $false; Choco = $false; Error = ''; At = [DateTime]::UtcNow }
    Update-PlanCheck
    if ((Get-CheckText) -notmatch 'winget is missing' -or (Get-CheckText) -match 'Chocolatey') { throw (Get-CheckText) }
    Select-Item $Ui.SetManager 'choco'
    Assert-Text (& $fields) 'choco: gamma | winget: Test.gamma'
    Update-PlanCheck
    if ((Get-CheckText) -match 'winget is missing' -or (Get-CheckText) -notmatch 'Chocolatey is missing') { throw (Get-CheckText) }

    # A preset with an app that is installed: alpha.
    Set-GuiPlan @()
    $Ui.TweakStates = @{ t1 = 'off'; t2 = 'on'; t3 = 'off'; t4 = 'off' }
    $preset = @(Get-AllPresets | Where-Object { $_.Id -eq 'p' })[0]
    Assert-Text (Get-StepText @(Get-PresetOffer $preset)) 'script:s1'
    $Ui.SetSkip.IsChecked = $false
    Assert-Text (Get-StepText @(Get-PresetOffer $preset)) 'install:alpha script:s1'
    $line = @(Get-PresetLines $preset | Where-Object { $_.Key -eq 'apps:alpha' })[0]
    if (-not $line.Can -or -not $line.On -or $line.Text -ne 'Installed') { throw 'the box of an installed app' }
    if ((Get-PresetStatus $preset).Missing) { throw 'it counts as missing' }
    Add-PresetToPlan 'p'
    $step = $Ui.PlanSteps['apps:alpha']
    if (-not $step.Reinstall -or @(Get-PresetOffer $preset).Count) { throw 'not added again, or offered twice' }
    $Ui.PlanNote.Values[1] -eq 2
}

Check 'settings: a shorter history is asked about, and only then deletes' {
    $Toolbox = New-PlanSandbox
    . $SettingMocks
    function Get-LivePruned { Wait-For { Step-HistoryKeep; -not $Ui.KeepQuery -and -not $Ui.KeepDue } }
    $old = New-OldRecord 100 'none'
    $kept = New-OldRecord 100 'restorable'
    $older = New-OldRecord 400 'script'
    $window = New-ListWindow
    Show-Page 'settings'
    Update-HistoryList
    Get-LivePruned
    if (@(Get-OperationList).Count -ne 3) { throw 'deleted without a limit' }
    foreach ($answer in 'keep', 'leave') {
        Select-ComboTag $Ui.SetKeep '90'
        if ($Ui.AskBox.Visibility -ne 'Visible' -or $Ui.PlanAskText.Text -notmatch 'older than 90 days .+ always stay' -or $Ui.BtnAskKeep.Content -ne 'Cancel') { throw "question: $($Ui.PlanAskText.Text)" }
        if ($Ui.SetKeep.SelectedItem.Tag -ne 'all' -or $Settings.keepHistory -ne 'all') { throw 'changed before the answer' }
        if ($answer -eq 'keep') { Invoke-Click $Ui.BtnAskKeep } else { Show-Page 'apps'; Show-Page 'settings' }
        if ($Ui.AskBox.Visibility -ne 'Collapsed' -or $Ui.KeepDue -or $Settings.keepHistory -ne 'all') { throw "after $answer" }
    }
    Select-ComboTag $Ui.SetKeep '365'
    if ($Ui.PlanAskText.Text -notmatch 'older than 1 year') { throw $Ui.PlanAskText.Text }
    Invoke-Click $Ui.BtnAskDrop
    if ((Read-SavedSettings).keepHistory -ne '365' -or $Ui.SetKeep.SelectedItem.Tag -ne '365' -or -not $Ui.KeepDue) { throw 'not saved' }
    Get-LivePruned
    Assert-Text (@(Get-OperationList | ForEach-Object { $_.id } | Sort-Object) -join ' ') ((@($old, $kept) | Sort-Object) -join ' ')
    if ((Get-LogText) -notmatch '1 record\(s\) older than 365 days deleted') { throw (Get-LogText) }
    # Longer needs no question.
    Select-ComboTag $Ui.SetKeep 'all'
    if ($Ui.PlanAsk -or (Read-SavedSettings).keepHistory -ne 'all') { throw 'longer asks' }

    # After a run by itself, not during one, and a run that starts stops it.
    [void](Set-Setting 'keepHistory' '90')
    $Ui.Running = $true
    Update-HistoryList
    Step-HistoryKeep
    if ($Ui.KeepQuery) { throw 'beside a run' }
    $Ui.Running = $false
    Step-HistoryKeep
    if (-not $Ui.KeepQuery) { throw 'not started' }
    Stop-GuiQuery
    if ($Ui.KeepQuery -or -not $Ui.KeepDue -or -not $Sync.StoppedQueries) { throw 'not stopped' }
    Wait-For { Clear-StoppedQueries; -not $Sync.StoppedQueries }
    Get-LivePruned
    @(Get-OperationList).Count -eq 1 -and @(Get-OperationList)[0].id -eq $kept
}

Check 'settings: another try is shown on the page of the run and in History' {
    $Toolbox = New-PlanSandbox
    . $SettingMocks
    $window = New-ListWindow
    $step = New-RunStep 'install' (Get-ListRow 'foxtrot').Cb.Tag
    Start-RunStep $step
    $step.Retries = 1
    Assert-Text (Get-StepWord $step 'running') 'Installing, 1 retry'
    $step.Retries = 2
    Assert-Text (Get-StepWord $step 'ok') 'Done, 2 retries'
    $step.Retries = 0
    Assert-Text (Get-StepWord $step 'failed') 'Failed'
    $op = New-Operation -Kind 'run' -Title 'x' -Plan @(Step-Of 'install' (Get-ListRow 'foxtrot').Cb.Tag)
    $op.actions[0].status = 'ok'; $op.actions[0].retries = 1
    $texts = @(Get-PanelTexts (New-HistoryStep @{ Status = 'done' } $op.actions[0]))
    $texts -contains 'ok, 1 retry'
}

Check 'settings: the page is uncut at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $SettingMocks
    $window = New-TestWindow
    Update-CatalogStatus
    $hidden = New-HiddenHost $window
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    try {
        foreach ($look in @('sk', 'dark', 1280, 800), @('en', 'light', 1280, 800), @('sk', 'light', 960, 640), @('en', 'dark', 960, 640)) {
            Set-WindowLanguage $look[0]
            Update-Navigation -Width $look[2]
            # Before the colours change, see the same check of the window tests.
            Save-WindowImage $hidden $look[2] $look[3] (Join-Path $Toolbox.DataDir 'probe.png')
            Set-WindowTheme $look[1]
            Show-Page 'settings'
            foreach ($view in 'top', 'bottom', 'question') {
                Update-Navigation -Width $look[2]
                if ($view -eq 'question') { Select-ComboTag $Ui.SetKeep '90' } else { $Ui.PlanAsk = $null; Update-PlanAsk }
                if ($view -eq 'top') { $Ui.SettingsScroll.ScrollToTop() } else { $Ui.SettingsScroll.ScrollToBottom() }
                Save-WindowImage $hidden $look[2] $look[3] (Join-Path $shots ('settings-{0}-{1}-{2}-{3}.png' -f $view, $look[0], $look[1], $look[2]))
                foreach ($problem in Find-LayoutProblems $hidden) { $bad += "$view $($look -join ' '): $problem" }
            }
        }
    } finally { $hidden.Source.Dispose() }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 20) -join "`n") }
    $true
}
