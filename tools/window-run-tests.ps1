# The page of a run in the window: progress, result, failures, restart and
# closing the window meanwhile. Part of smoke-test.ps1, group 'window-run'; uses
# the helpers of the window tests. The steps and the history files are made up:
# nothing here runs a plan, restarts, touches the clipboard or shows a window.

# Before the stand-in below takes its name.
$RealPcRestart = (Get-Command Start-PcRestart -CommandType Function).Definition

$RunMocks = {
    . $PlanMocks
    function Start-ToolboxPlan {
        # As the real one, up to the runspace.
        param($Plan, $Title, $Restore, $Retry, $RestorePoint)
        $mock.runs++; $mock.plan = Get-StepText $Plan; $mock.retry = $Retry.Id; $mock.restore = $Restore.Id
        $Sync.Busy = $true; $Sync.Cancel = $false; $Sync.Progress = 0; $Sync.Failed = 0; $Sync.Started = $false
        $Sync.RestorePoint = ''; $Sync.RestorePointError = ''; $Sync.Steps = @(); $Sync.OperationId = ''; $Sync.Status = 'Starting'
        $true
    }
    function Open-BackupRestore { param([string] $Id) $mock.undone = $Id }
    function Start-PcRestart { $mock.restarts++; if ($mock.deny) { throw $mock.deny } }
    function Set-ClipboardText { param([string] $Text) if ($mock.locked) { throw $mock.locked }; $mock.copied = $Text }
}

function New-LiveSteps {
    # 'kind:id' for each step; the names come from the catalog.
    param([string[]] $Specs)
    foreach ($spec in $Specs) {
        $kind, $id = $spec -split ':', 2
        $entry = Get-StepEntry @{ Kind = $kind; Id = $id }
        New-RunStep $kind $(if ($entry) { $entry } else { @{ id = $id; name = $id } })
    }
}

function Set-StepEnd {
    param([hashtable] $Step, [string] $Status, [double] $Seconds = 5, [hashtable] $Record, [string] $Reason)
    $failure = if ($Record) { $Record.kind = $Step.Kind; $Record.status = 'failed'; Get-FailureInfo $Record }
    Complete-RunStep $Step $Status $Reason $Seconds $failure
}

function New-StepOperation {
    # The history entry that goes with $Sync.Steps, as the worker would have saved it.
    param([string] $Status = 'done')
    $steps = @($Sync.Steps | Where-Object { $_.Kind -ne 'point' })
    $op = New-Operation -Kind 'run' -Title 'x' -Plan @($steps | ForEach-Object { @{ Kind = $_.Kind; Item = Get-StepEntry $_ } })
    for ($i = 0; $i -lt $steps.Count; $i++) {
        $action = $op.actions[$i]
        $action.status = $steps[$i].Status; $action.seconds = $steps[$i].Seconds
        if ($steps[$i].Reason -and $steps[$i].Reason -ne 'cancelled') { $action.reason = $steps[$i].Reason }
        if ($steps[$i].Restart) { $action.reboot = $true }
        if ($action.kind -in 'tweak', 'untweak' -and $action.status -eq 'ok') { $action.backupRecorded = $true }
    }
    $op.restorePoint = @($Sync.Steps | Where-Object { $_.Kind -eq 'point' }).Count -gt 0
    $start = [DateTime]::UtcNow.AddMinutes(-10)
    $op.started = $start.ToString('o'); $op.finished = $start.AddSeconds(289).ToString('o')
    $op.status = $Status
    Save-Operation $op
    $Sync.OperationId = $op.id
    $op
}

function Stop-FakeRun {
    # The last heartbeat of a run.
    param([string] $Status = 'Done')
    $Sync.Status = $Status; $Sync.Busy = $false
    Step-Run
}

function Get-RunRows { @($Ui.Run.Rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Name.Text, $_.Word.Text, $_.Time.Text }) }

function Get-RunButton {
    # A button of the summary, or of a failed row.
    param([string] $Tag, $Node = $Ui.RunCard)
    $todo = New-Object Collections.Stack
    $todo.Push($Node)
    while ($todo.Count) {
        $one = $todo.Pop()
        if ($one -is [Windows.Controls.Button]) { if ($one.Tag -eq $Tag) { return $one }; continue }
        if ($one -is [Windows.DependencyObject]) { foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($one)) { $todo.Push($child) } }
    }
}

function New-HiddenHost {
    <#  Moves the content of the window into a hidden one of a fixed size. In there it
        is laid out as on screen, scrolls and takes the focus, which it does not in a
        window that was never shown. -> what Save-WindowImage takes for a window. #>
    param($Window, [int] $Width = 1280, [int] $Height = 800)
    $root = $Window.Content
    $Window.Content = $null
    $root.Resources = $Window.Resources
    # What the content inherits from the window.
    $root.SetResourceReference([Windows.Documents.TextElement]::ForegroundProperty, 'Fg')
    [Windows.Documents.TextElement]::SetFontFamily($root, $Window.FontFamily)
    [Windows.Documents.TextElement]::SetFontSize($root, $Window.FontSize)
    [Windows.Media.TextOptions]::SetTextFormattingMode($root, 'Display')
    $root.UseLayoutRounding = $true
    $source = New-Object Windows.Interop.HwndSource((New-Object Windows.Interop.HwndSourceParameters('probe', $Width, $Height) -Property @{ WindowStyle = 0 }))
    $source.RootVisual = $root
    $root.UpdateLayout()
    @{ Source = $source; Content = $root; Background = $Window.Background }
}

function Get-CardText { @(Get-PanelTexts $Ui.RunCard | Where-Object { $_ }) -join '|' }

function Get-SmallRun {
    # A plan of the small catalog that is going on.
    Add-GuiSteps @((New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag), (New-ActionSteps 'tweak' (Get-ListRow 't1' 'tweaks').Cb.Tag),
                   (New-ActionSteps 'script' (Get-ListRow 's1' 'scripts').Cb.Tag))
    Show-Page 'plan'
    Invoke-Click $Ui.BtnPlanRun
    $Sync.Steps = @(New-LiveSteps 'point:restore-point', 'install:gamma', 'tweak:t1', 'script:s1')
    Step-Run
}

Check 'window-run: a start opens the page, and the rows follow the steps' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'gamma').Cb.Tag)
    Show-Page 'plan'
    Invoke-Click $Ui.BtnPlanRun
    if ($mock.runs -ne 1 -or $Ui.Page -ne 'run' -or $Ui.PageTitle.Text -ne 'Running the plan' -or $Ui.PageSub.Text -or $Ui.RunWait.Text -ne 'Starting' -or
        $Ui.RunListBox.Visibility -ne 'Collapsed' -or $Ui.LogPanel.Visibility -ne 'Collapsed') { throw "start: $($Ui.PageTitle.Text) / $($Ui.RunWait.Text)" }
    if (@($NavPages | Where-Object { $Ui[(Get-NavName $_)].IsChecked })) { throw 'the sidebar marks a page' }
    $Sync.Status = 'Waiting for the update check to stop'
    Step-Run
    if ($Ui.RunWait.Text -ne $Sync.Status -or $Ui.RunWait.Visibility -ne 'Visible') { throw "waiting: $($Ui.RunWait.Text)" }

    $Sync.Steps = @(New-LiveSteps 'point:restore-point', 'install:gamma', 'update:beta', 'uninstall:delta', 'tweak:t1', 'untweak:t2', 'script:s1', 'revert:t3', 'install:gone')
    $steps = $Sync.Steps
    Start-RunStep $steps[0]
    $steps[0].Started = [DateTime]::UtcNow.AddSeconds(-7.2)
    Step-Run
    $rows = $Ui.Run.Rows
    if ($Ui.RunWait.Visibility -ne 'Collapsed' -or $Ui.PageSub.Text -ne '0 of 8 done' -or $Ui.RunBar.Value -ne 0) { throw "sub: $($Ui.PageSub.Text)" }
    $point = @($rows[0].Name.Inlines | ForEach-Object { $_.Text }) -join ''
    if ($point -ne 'Restore point  This can take a minute or two' -or $rows[0].Word.Text -ne 'Creating' -or $rows[0].Time.Text -ne '7 s' -or
        -not $rows[0].Root.Background -or $rows[1].Root.Background) { throw "point: $point $($rows[0].Word.Text) $($rows[0].Time.Text)" }
    $steps[0].Started = [DateTime]::UtcNow.AddSeconds(-65.2)
    Step-Run
    if ($rows[0].Time.Text -ne '1:05') { throw "seconds: $($rows[0].Time.Text)" }

    # Every kind says what it does.
    Set-StepEnd $steps[0] 'ok' 9.4
    $verbs = @(foreach ($step in $steps[1..8]) { Start-RunStep $step; Step-Run; ($Ui.Run.Rows | Where-Object { $_.Step -eq $step }).Word.Text; Set-StepEnd $step 'ok' 0.3 })
    if (($verbs -join ' ') -ne 'Installing Updating Uninstalling Applying Undoing Running Restoring Installing') { throw "verbs: $verbs" }
    Step-Run
    if ((Get-RunRows)[0, 1, 8] -join ';' -ne 'Restore point|Created|9 s;Gamma|Done|1 s;gone|Done|1 s') { throw ((Get-RunRows) -join ';') }
    # The same rows all along.
    for ($i = 0; $i -lt 9; $i++) { if ($Ui.RunList.Children[$i] -ne $rows[$i].Root) { throw 'the rows were made again' } }
    $said = [Windows.Automation.AutomationProperties]::GetName($Ui.PageSub)
    if ($said -ne '8 of 8 done. gone: Done' -or $Ui.RunBar.Value -ne 100) { throw "said: $said" }

    Invoke-Click $Ui.BtnStop
    if (-not $Sync.Cancel -or $Ui.BtnStop.IsEnabled -or [Windows.Automation.AutomationProperties]::GetName($Ui.BtnStop) -ne 'Stopping after this task') { throw 'stop' }
    Stop-FakeRun
    $true
}

Check 'window-run: only what is different is touched, and a tick of 60 steps is short' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Start-GuiPlan -Parameters @{ Plan = @() }
    $Sync.Steps = @(New-LiveSteps @(foreach ($i in 1..60) { @('install:gamma', 'tweak:t1', 'script:s1')[$i % 3] }))
    foreach ($i in 0..29) { Set-StepEnd $Sync.Steps[$i] 'ok' 3 }
    Start-RunStep $Sync.Steps[30]
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Step-Run
    $first = $watch.ElapsedMilliseconds
    Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'x.png')
    $drawn = @{ n = 0 }
    $real = ${function:Set-RunRow}
    function Set-RunRow { $drawn.n++; & $real @args }
    $watch.Restart()
    foreach ($i in 1..50) { Step-Run }
    $tick = $watch.Elapsed.TotalMilliseconds / 50
    if ($drawn.n) { throw "$($drawn.n) rows drawn again" }
    Set-StepEnd $Sync.Steps[30] 'ok' 3
    Start-RunStep $Sync.Steps[31]
    $watch.Restart()
    Step-Run
    $change = $watch.ElapsedMilliseconds
    if ($drawn.n -ne 2) { throw "$($drawn.n) rows drawn for one step" }
    Stop-FakeRun
    Write-Host ('        (60 steps: first {0} ms, a tick {1:0.0} ms, a tick with a change {2} ms)' -f $first, $tick, $change) -ForegroundColor DarkGray
    $tick -lt 40
}

Check 'window-run: the running row stays in sight until the user scrolls' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Start-GuiPlan -Parameters @{ Plan = @() }
    $Sync.Steps = @(New-LiveSteps @(foreach ($i in 1..60) { 'install:gamma' }))
    $go = { param($To) foreach ($step in $Sync.Steps[0..($To - 1)]) { Set-StepEnd $step 'ok' 1 }; Start-RunStep $Sync.Steps[$To]; Step-Run }
    $seen = {
        param($At)
        $Ui.Tabs.UpdateLayout()
        $top = $Ui.Run.Rows[$At].Root.TranslatePoint((New-Object Windows.Point(0, 0)), $Ui.RunScroll).Y
        $top -ge 0 -and $top + 48 -le $Ui.RunScroll.ViewportHeight
    }
    $hidden = New-HiddenHost $window
    try {
        Step-Run
        & $go 3
        if ($Ui.RunScroll.VerticalOffset -ne 0) { throw 'scrolled without a need' }
        foreach ($at in 14, 30, 59) { & $go $at; if (-not (& $seen $at)) { throw "step $at is out of sight" } }
        # The log takes room away: the row is looked for again.
        foreach ($step in $Sync.Steps) { $step.Status = 'pending' }
        & $go 30
        Set-LogPanel $true
        $Ui.Tabs.UpdateLayout()
        Step-Run
        if (-not (& $seen 30)) { throw 'the log covers the running row' }
        Set-LogPanel $false
        # The user looks at the top; the run goes on without him.
        $Ui.Tabs.UpdateLayout()
        $Ui.RunScroll.ScrollToTop()
        $Ui.Tabs.UpdateLayout()
        if ($Ui.Run.Follow) { throw 'the scrolling was not noticed' }
        & $go 40
        if ($Ui.RunScroll.VerticalOffset -ne 0) { throw 'pulled away' }
        # Coming back to the page follows again.
        Show-Page 'tweaks'
        Step-Run
        Invoke-Click $Ui.BtnShowRun
        Step-Run
        $ok = & $seen 40
        Stop-FakeRun
        $ok
    } finally { $hidden.Source.Dispose() }
}

Check 'window-run: other pages stay usable, the bar leads back, and language and theme change live' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Get-SmallRun
    if ($Ui.BtnShowRun.Visibility -ne 'Collapsed' -or $Ui.StatusBox.Visibility -ne 'Collapsed' -or $Ui.BtnDetails.Visibility -ne 'Visible') { throw 'the bar of the page itself' }
    Show-Page 'tweaks'
    $Sync.Status = '[2/4] Gamma'; $Sync.Progress = 25
    Set-StepEnd $Sync.Steps[0] 'ok' 9
    Start-RunStep $Sync.Steps[1]
    Step-Run
    if ($Ui.Page -ne 'tweaks' -or $Ui.StatusText.Text -ne '[2/4] Gamma' -or $Ui.Bar.Value -ne 25 -or $Ui.BtnShowRun.Content -ne 'Show progress' -or
        $Ui.BtnShowRun.Visibility -ne 'Visible' -or $Ui.BtnStop.Visibility -ne 'Collapsed') { throw 'the bar elsewhere' }
    Set-WindowLanguage 'sk'
    Set-WindowTheme 'light'
    Invoke-Click $Ui.BtnShowRun
    if ($Ui.Page -ne 'run' -or $Ui.PageSub.Text -ne "0 z 3 hotov$([char]0x00FD)ch" -or $Ui.Run.Rows[1].Word.Text -ne "In$([char]0x0161)taluje sa" -or
        $Ui.Run.Rows[2].Word.Text -ne "$([char]0x010C)ak$([char]0x00E1)" -or $Ui.BtnStop.Visibility -ne 'Visible') { throw "Slovak: $((Get-RunRows) -join ';')" }
    Set-WindowLanguage 'en'
    Show-Page 'tweaks'
    foreach ($step in $Sync.Steps[1..3]) { Set-StepEnd $step 'ok' }
    [void](New-StepOperation)
    $Sync.Started = $true
    Stop-FakeRun
    # The end leads nobody away; the result waits, in any language.
    if ($Ui.Page -ne 'tweaks' -or $Ui.Plan.Count -or $Ui.BtnShowRun.Content -ne 'Show result' -or $Ui.StatusText.Text -ne 'Done') { throw "the end: $($Ui.Page)" }
    Set-WindowLanguage 'sk'
    Invoke-Click $Ui.BtnShowRun
    if ($Ui.PageTitle.Text -ne "Dokon$([char]0x010D)en$([char]0x00E9)" -or (Get-CardText) -notmatch "^3 $([char]0x00FA)spe$([char]0x0161)n$([char]0x00E9)\|") { throw (Get-CardText) }
    Set-WindowLanguage 'en'
    Show-Page 'settings'
    Show-Page 'run'
    if ((Get-CardText) -ne '3 done|Total time|04:49|Installed|1|System tweaks|1|Scripts|1|Restore point|Created|Undo 1 tweak|Show the log|Close') { throw (Get-CardText) }
    # The plan was emptied, so there is no page of it to go back to.
    Invoke-Click (Get-RunButton 'close')
    $Ui.Page -eq 'apps' -and -not $Ui.Run -and $Ui.BtnShowRun.Visibility -eq 'Collapsed' -and -not $Ui.RunList.Children.Count
}

Check 'window-run: the result counts, sorts, and leads to retry, undo and the log' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Show-Page 'history'
    Start-GuiPlan -Parameters @{ Retry = @{ Id = 'x' } }
    if ($Ui.PageTitle.Text -ne 'Retrying') { throw $Ui.PageTitle.Text }
    $Sync.Steps = $steps = @(New-LiveSteps 'install:gamma', 'install:alpha', 'uninstall:delta', 'update:beta', 'tweak:t1', 'untweak:t2', 'script:s1')
    Set-StepEnd $steps[0] 'ok' 24
    Set-StepEnd $steps[1] 'skipped' 0 -Reason 'installed'
    Set-StepEnd $steps[2] 'ok' 3
    Set-StepEnd $steps[3] 'failed' 22 @{ source = 'winget'; exitCode = -1978335226; error = 'no luck' }
    foreach ($i in 4, 5) { Set-StepEnd $steps[$i] 'ok' 1 }
    Set-StepEnd $steps[6] 'failed' 2 @{ error = 'something odd' }
    $op = New-StepOperation 'failed'
    Stop-FakeRun 'Done (2 failed)'
    if ($Ui.PageTitle.Text -ne 'Finished with warnings' -or $Ui.PageSub.Visibility -ne 'Collapsed' -or $Ui.BtnStop.Visibility -ne 'Collapsed' -or
        $Ui.RunBar.Visibility -ne 'Collapsed') { throw $Ui.PageTitle.Text }
    if ([Windows.Automation.AutomationProperties]::GetName($Ui.PageTitle) -ne 'Finished with warnings. 4 done, 2 failed, 1 skipped') { throw 'not said' }
    $want = '4 done|2 failed|1 skipped|Total time|04:49|Installed|1|Uninstalled|1|System tweaks|2|Retry failed 2|Undo 2 tweaks|Show the log|Close'
    if ((Get-CardText) -ne $want) { throw (Get-CardText) }
    if ((Get-RunRows) -join ';' -ne ('Beta|Failed|22 s;Script one|Failed|2 s;Alpha|Skipped, already installed|;Gamma|Done|24 s;Delta|Done|3 s;' +
        'Tweak t1|Done|1 s;Tweak t2|Done|1 s')) { throw ((Get-RunRows) -join ';') }
    foreach ($case in @(@('cancelled', 'Skipped, cancelled'), @('unchanged', 'Skipped, already as it was before'), @('stopped', 'Skipped, interrupted'),
                        @('dry run', 'Skipped, trial run'), @('', 'Skipped'))) {
        $word = Get-StepWord @{ Reason = $case[0] } 'skipped'
        if ($word -cne $case[1]) { throw "$($case[0]): $word" }
    }
    Invoke-Click (Get-RunButton 'undo')
    if ($mock.undone -ne $op.id) { throw 'undo' }
    Invoke-Click (Get-RunButton 'log')
    if ($Ui.LogPanel.Visibility -ne 'Visible') { throw 'log' }
    # Another try from here still belongs to the page of the first one.
    Invoke-Click (Get-RunButton 'retry')
    if ($mock.retry -ne $op.id -or $Ui.Page -ne 'run' -or $Ui.Run.Over -or $Ui.RunCard.Visibility -ne 'Collapsed' -or -not $Ui.QueryDue) { throw 'retry' }
    $Sync.Steps = @(New-LiveSteps 'update:beta')
    Set-StepEnd $Sync.Steps[0] 'ok'
    Stop-FakeRun
    if ((Get-CardText) -match 'Retry|Undo' -or $Ui.PageTitle.Text -ne 'Finished') { throw (Get-CardText) }
    Invoke-Click (Get-RunButton 'close')
    $Ui.Page -eq 'history'
}

Check 'window-run: every end has its words' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    $end = {
        param([string[]] $States, [string] $Status, [string] $OpStatus)
        Start-GuiPlan -Parameters @{ Restore = @{ Id = 'x' } }
        if ($Ui.PageTitle.Text -ne 'Restoring') { throw $Ui.PageTitle.Text }
        $Sync.Steps = @(if ($States) { New-LiveSteps @($States | ForEach-Object { 'install:gamma' }) })
        for ($i = 0; $i -lt $States.Count; $i++) {
            $state, $reason = $States[$i] -split ':'
            Set-StepEnd $Sync.Steps[$i] $state 1 $(if ($state -eq 'failed') { @{ error = 'x' } }) $reason
        }
        if ($OpStatus) { [void](New-StepOperation $OpStatus) }
        Stop-FakeRun $Status
        '{0}: {1}' -f $Ui.PageTitle.Text, ((Get-CardText) -replace '\|Total time.*?(\|(Retry|Run)[^|]*)?\|Show the log\|Close$', '$1')
    }
    $cases = @(
        @(@('ok', 'ok'), 'Done', 'done', 'Finished: 2 done'),
        @(@('ok', 'failed'), 'Done (1 failed)', 'failed', 'Finished with warnings: 1 done|1 failed|Retry failed 1'),
        @(@('failed', 'failed'), 'Done (2 failed)', 'failed', 'Nothing worked: 0 done|2 failed|Retry failed 2'),
        # The rest was never tried.
        @(@('ok', 'skipped:cancelled', 'skipped:cancelled'), 'Cancelled (1 of 3 processed)', 'cancelled', 'Stopped: 1 done|2 skipped|Run the rest 2'),
        @(@('ok', 'failed', 'skipped:stopped'), 'Worker failed', '', 'The run broke off: 1 done|1 failed|1 skipped'),
        @(@(), 'Nothing left to restore', '', 'Nothing was changed: Nothing left to restore'),
        @(@(), 'Another Toolbox operation is running', '', 'Nothing was changed: Another Toolbox operation is running'))
    foreach ($case in $cases) {
        $said = & $end $case[0] $case[1] $case[2]
        if ($said -cne $case[3]) { throw $said }
    }
    # A history file that cannot be read: the steps still tell the end.
    Start-GuiPlan -Parameters @{ Plan = @() }
    $Sync.Steps = @(New-LiveSteps 'install:gamma')
    Set-StepEnd $Sync.Steps[0] 'ok'
    $Sync.OperationId = '20200101-000000-abcd'
    Stop-FakeRun
    (Get-CardText) -match '^1 done\|' -and (Get-LogText) -match 'Cannot read 20200101-000000-abcd'
}

Check 'window-run: a failed step tells why, what to try, and copies nothing personal' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $Toolbox.Manifest.apps[0].fix = 's2'
    $Toolbox.Version = '9.9'
    $window = New-ListWindow
    Get-SmallRun
    $steps = $Sync.Steps
    Set-StepEnd $steps[0] 'ok'
    $home1 = $env:USERPROFILE
    Set-StepEnd $steps[1] 'failed' 22 @{ item = @{ fix = 's2' }; source = 'winget'; exitCode = -1978335226
        error = "winget: $home1\AppData\a.log on $env:COMPUTERNAME as $env:COMPUTERNAME\$env:USERNAME and C:\Users\SOMEON~1\x S-1-5-21-1-2-3-1001" }
    Set-StepEnd $steps[2] 'failed' 1 @{ error = 'needs Base, which failed' }
    Set-StepEnd $steps[3] 'failed' 1 @{ error = 'odd ' * 200 }
    $Sync.Started = $true
    Stop-FakeRun
    $texts = { param($At) @(Get-PanelTexts $Ui.Run.Rows[$At].Root | Where-Object { $_ }) -join '|' }
    $want = 'Gamma|Failed|22 s|Cause|The installer ran but ended with an error.|What to try|' + $FailureTexts.installer[1] +
        '|Exit code|winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)|Plan: Script two|Copy the error|Open the log'
    if ((& $texts 0) -ne $want) { throw (& $texts 0) }
    # {0} of the cause is filled in; without a code the message stands in its place.
    if ((& $texts 1) -notmatch '\|It needs Base, which could not be installed\.\|.*\|Message\|needs Base, which failed\|Copy the error\|') { throw (& $texts 1) }
    if ((& $texts 2) -notmatch "odd$([char]0x2026)\|Copy|odd $([char]0x2026)\|Copy" -or (& $texts 2) -match 'Plan:') { throw (& $texts 2) }
    $copy = Get-RunButton 'copy|0' $Ui.RunList
    if ([Windows.Automation.AutomationProperties]::GetName($copy) -ne 'Gamma: Copy the error') { throw 'name' }
    Invoke-Click $copy
    $lines = $mock.copied -split "`r`n"
    if ($lines[0] -ne 'Gamma' -or $lines[2] -ne 'Exit code: winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)' -or
        $lines[4] -notmatch '^Toolbox 9\.9, Windows 10\.0\.\d+') { throw $mock.copied }
    $account = $env:USERNAME
    try {
        $env:USERNAME = 'Jo'
        Assert-Text (Remove-PersonalText "denied for $env:COMPUTERNAME\jo, Jo and Jon") 'denied for %COMPUTERNAME%\%USERNAME%, Jo and Jon'
    } finally { $env:USERNAME = $account }
    if ($lines[3] -ne 'Message: winget: %USERPROFILE%\AppData\a.log on %COMPUTERNAME% as %COMPUTERNAME%\%USERNAME% and %USERPROFILE%\x %SID%') { throw $lines[3] }
    if ($Ui.Run.Rows[0].Note.Text -ne 'Copied') { throw 'nothing said' }
    $mock.locked = 'CLIPBRD_E_CANT_OPEN'
    Invoke-Click $copy
    if ($Ui.Run.Rows[0].Note.Text -ne 'Could not be copied: CLIPBRD_E_CANT_OPEN') { throw "locked: $($Ui.Run.Rows[0].Note.Text)" }
    Invoke-Click (Get-RunButton 'log' $Ui.RunList)
    if ($Ui.LogPanel.Visibility -ne 'Visible') { throw 'log' }
    Invoke-Click (Get-RunButton 'fix|s2' $Ui.RunList)
    if ((Get-GuiPlanText) -ne 'script:s2' -or $Ui.Page -ne 'plan' -or $mock.runs -ne 1) { throw 'fix' }
    # The bar has the plan now, and still the way back to the result.
    $Ui.PlanBox.Visibility -eq 'Visible' -and $Ui.BtnShowRun.Visibility -eq 'Visible' -and $Ui.BtnShowRun.Content -eq 'Show result'
}

Check 'window-run: a restart is offered when something needs it, never forced' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    $run = {
        param([string] $Spec, [string] $Status, [bool] $Said)
        Start-GuiPlan -Parameters @{ Plan = @() }
        $Sync.Steps = @(New-LiveSteps $Spec)
        Set-StepEnd $Sync.Steps[0] $Status 1 $(if ($Status -eq 'failed') { @{ error = 'x' } })
        $Sync.Steps[0].Restart = $Said
        Stop-FakeRun
        [bool](Get-RunButton 'restart')
    }
    # t4 and s2 need one by the catalog, an installer says so itself.
    foreach ($case in @(@('install:gamma', 'ok', $true, $true), @('install:gamma', 'ok', $false, $false), @('tweak:t4', 'ok', $false, $true),
                        @('tweak:t4', 'failed', $false, $false), @('tweak:t1', 'ok', $false, $false), @('script:s2', 'ok', $false, $true))) {
        if ((& $run $case[0] $case[1] $case[2]) -ne $case[3]) { throw "$case" }
    }
    if ((Get-CardText) -notmatch 'A restart is needed to finish\. Save your work first\.\|Restart later\|Restart now$') { throw (Get-CardText) }
    $mock.deny = 'refused'
    Invoke-Click (Get-RunButton 'restart')
    if ($mock.restarts -ne 1 -or $Ui.Run.StripText.Text -ne 'The PC could not be restarted: refused') { throw $Ui.Run.StripText.Text }
    Invoke-Click (Get-RunButton 'later')
    if (Get-RunButton 'restart') { throw 'later' }
    Set-WindowLanguage 'sk'
    Set-WindowLanguage 'en'
    if (Get-RunButton 'restart') { throw 'later was forgotten' }
    # The real function, with a stand-in for the program: by full path, at once, without /f.
    $calls = New-Object Collections.ArrayList
    function Invoke-CheckedCli { param($FilePath, $Arguments) [void]$calls.Add("$FilePath $Arguments") }
    . ([scriptblock]::Create("function Start-RealRestart { $RealPcRestart }"))
    Start-RealRestart
    "$calls" -eq "$([Environment]::SystemDirectory)\shutdown.exe /r /t 0"
}

Check 'window-run: a run that did not begin goes back to its plan' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    foreach ($why in 'lock', 'point') {
        Set-GuiPlan
        Get-SmallRun
        if ($why -eq 'point') {
            Set-StepEnd $Sync.Steps[0] 'failed' 2 @{ error = 'off' }
            $Sync.RestorePoint = 'failed'; $Sync.RestorePointError = 'off'
        }
        Stop-FakeRun 'Another Toolbox operation is running'
        if ($Ui.Page -ne 'plan' -or $Ui.Plan.Count -ne 3 -or $Ui.Run -or $Ui.BtnShowRun.Visibility -ne 'Collapsed') { throw "$why : $($Ui.Page)" }
        if (($Ui.FailBox.Visibility -eq 'Visible') -ne ($why -eq 'point') -or ($Ui.PlanNoteText.Visibility -eq 'Visible') -ne ($why -eq 'lock')) { throw "$why is not said" }
    }
    # Somebody who went elsewhere is left there.
    Set-GuiPlan
    Get-SmallRun
    Show-Page 'tweaks'
    Stop-FakeRun 'Cancelled'
    $Ui.Page -eq 'tweaks' -and $Ui.Plan.Count -eq 3 -and -not $Ui.Run
}

Check 'window-run: closing during a run asks, and can wait for the end' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Register-QueryShutdown $window
    $mock.closed = 0
    $window.Add_Closed({ $mock.closed++ })
    Add-Type -Namespace ToolboxTest -Name Native -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);'
    # A window handle, still without showing anything.
    $handle = (New-Object Windows.Interop.WindowInteropHelper($window)).EnsureHandle()
    $window.Width = 1111   # something to save when it closes
    Get-SmallRun
    Start-RunStep $Sync.Steps[0]
    Step-Run
    $Ui.QueryDue = $true
    # WM_CLOSE is what the X, Alt+F4 and the taskbar come down to.
    [void][ToolboxTest.Native]::SendMessage($handle, 0x10, [IntPtr]::Zero, [IntPtr]::Zero)
    if ($mock.closed -or $Ui.CloseBox.Visibility -ne 'Visible' -or $Ui.CloseText.Text -ne 'A run is in progress.' -or $Sync.Cancel -or
        -not $Ui.QueryDue -or (Test-Path -LiteralPath $Toolbox.SettingsFile)) { throw 'the question' }
    # The end of the session is not held up: nobody is asked.
    if ([ToolboxTest.Native]::SendMessage($handle, 0x11, [IntPtr]::Zero, [IntPtr]::Zero) -ne [IntPtr]1) { throw 'Windows cannot shut down' }
    Invoke-Click $Ui.BtnKeepRunning
    if ($Ui.CloseBox.Visibility -ne 'Collapsed' -or $Sync.Cancel) { throw 'keep running' }
    if ([ToolboxTest.Native]::SendMessage($handle, 0x11, [IntPtr]::Zero, [IntPtr]::Zero) -ne [IntPtr]1 -or $Ui.CloseAsk) { throw 'the shutdown asked' }

    # Stop, but stay after all: what is stopped stays so.
    $window.Close()
    Invoke-Click $Ui.BtnStopClose
    if (-not $Sync.Cancel -or $mock.closed -or $Ui.CloseText.Text -ne 'Toolbox closes when this task ends.' -or $Ui.BtnStopClose.Visibility -ne 'Collapsed' -or
        $Ui.BtnStop.IsEnabled) { throw 'stop and close' }
    Set-WindowLanguage 'sk'
    Set-WindowLanguage 'en'
    Invoke-Click $Ui.BtnKeepRunning
    Stop-FakeRun 'Cancelled'
    if ($mock.closed) { throw 'closed although asked to stay' }

    # A question that the end of the run overtakes disappears.
    Get-SmallRun
    $window.Close()
    Stop-FakeRun 'Cancelled'
    if ($Ui.CloseBox.Visibility -ne 'Collapsed' -or $mock.closed) { throw 'the question outlived the run' }

    Get-SmallRun
    $window.Close()
    Invoke-Click $Ui.BtnStopClose
    Step-Run
    if ($mock.closed) { throw 'closed before the end' }
    Stop-FakeRun 'Cancelled'
    if ($mock.closed -ne 1 -or $Ui.QueryDue -or -not (Test-Path -LiteralPath $Toolbox.SettingsFile)) { throw 'not closed after the end' }
    $true
}

Check 'window-run: the keyboard goes along, but is never taken from another page' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    $hidden = New-HiddenHost $window
    try {
        $now = { [Windows.Input.FocusManager]::GetFocusedElement([Windows.Input.FocusManager]::GetFocusScope($Ui.RunScroll)) }
        Get-SmallRun
        if ((& $now) -ne $Ui.RunScroll) { throw "start: $(& $now)" }
        [void]$Ui.BtnStop.Focus()
        Invoke-Click $Ui.BtnStop
        if ((& $now) -eq $Ui.BtnStop) { throw 'left on a disabled button' }
        foreach ($step in $Sync.Steps) { Set-StepEnd $step 'ok' }
        [void](New-StepOperation)
        $Sync.Started = $true
        Stop-FakeRun
        if ((& $now).Tag -ne 'undo') { throw "end: $(& $now) $((& $now).Tag)" }
        Invoke-Click (Get-RunButton 'close')
        if ((& $now) -ne $Ui.NavApps) { throw "close: $(& $now)" }

        Get-SmallRun
        Show-Page 'tweaks'
        $Ui.Tabs.UpdateLayout()
        [void]$Ui.SearchBox.Focus()
        $Sync.Started = $true
        Stop-FakeRun
        if ((& $now) -ne $Ui.SearchBox) { throw 'taken away' }
        # The question of the window gives it back.
        Get-SmallRun
        Show-Page 'tweaks'
        [void]$Ui.SearchBox.Focus()
        $request = New-Object ComponentModel.CancelEventArgs
        Request-WindowClose $request
        if (-not $request.Cancel -or (& $now) -ne $Ui.BtnKeepRunning) { throw 'the question' }
        Invoke-Click $Ui.BtnKeepRunning
        Stop-FakeRun
        $true
    } finally { $hidden.Source.Dispose() }
}

Check 'window-run: a kept app says who still needs it, in both languages' {
    $Toolbox = New-PlanSandbox
    . $RunMocks
    $window = New-ListWindow
    Start-GuiPlan -Parameters @{ Plan = @() }
    $Sync.Steps = @(New-LiveSteps 'uninstall:gamma', 'uninstall:delta')
    $name = Get-StepName $Sync.Steps[0]
    Set-StepEnd $Sync.Steps[0] 'failed' 1 @{ error = 'x' }
    Complete-RunStep $Sync.Steps[1] 'skipped' 'needed' 0 $null @{ id = 'gamma'; name = 'Gamma from the file' }
    [void](New-StepOperation 'failed')
    Stop-FakeRun 'Done (1 failed)'
    $word = { @($Ui.Run.Rows | Where-Object { $_.Step.Id -eq 'delta' })[0].Word.Text }
    Assert-Text (& $word) "Skipped, $name was not uninstalled and still needs it"
    Set-WindowLanguage 'sk'
    try {
        $name = Get-StepName $Sync.Steps[0]
        Assert-Text (& $word) ("Presko$([char]0x10D)en$([char]0xE9), $name sa nepodarilo odin$([char]0x161)talova$([char]0x165) a st$([char]0xE1)le to potrebuje")
    } finally { Set-WindowLanguage 'en' }
    # Not in the catalog: the name from the history, without what could disguise it.
    $Sync.Steps[1].NeededBy = @{ id = 'gone'; name = "Old$([char]0x202E)App" }
    Assert-Text (Get-StepWord $Sync.Steps[1] 'skipped') 'Skipped, Old App was not uninstalled and still needs it'
    $true
}

Check 'window-run: every cause and advice has a Slovak text' {
    $Toolbox = New-ShownWindow
    Set-TextLanguage 'sk'
    try {
        $same = @($FailureTexts.Keys | Where-Object { @($FailureTexts[$_] | Where-Object { $TextState.Table[$_] -isnot [string] -or $TextState.Table[$_] -ceq $_ }).Count })
        if ($same) { throw "without a translation: $($same -join ', ')" }
        $info = Get-FailureText @{ Kind = 'install'; Failure = (Get-FailureInfo @{ kind = 'install'; status = 'failed'; error = 'needs WinFsp, which failed' }) }
        $info.Cause -match 'WinFsp' -and $info.Cause -notmatch '\{0\}'
    } finally { Set-TextLanguage 'en' }
}

Check 'window-run: the page is readable at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $RunMocks
    $window = New-TestWindow
    $Ui.RestartPending.Visibility = 'Visible'
    $debloat = @($Toolbox.Manifest.apps | Where-Object { $_.category -eq 'Debloat' } | Select-Object -First 2 | ForEach-Object { "uninstall:$($_.id)" })
    $specs = @('point:restore-point', 'install:obs', 'install:vlc', 'install:docker', 'install:winfsp', 'install:sshfs-win', 'update:vscode', 'update:git',
               'install:7zip') + $debloat + @('tweak:disable-hibernation', 'tweak:disable-recall', 'tweak:dark-mode', 'untweak:no-startup-delay',
               'tweak:show-file-extensions', 'script:flush-dns', 'script:clean-temp')
    $start = { param([int] $Done) Start-GuiPlan -Parameters @{ Plan = @() }
        $Sync.Steps = @(New-LiveSteps $specs)
        for ($i = 0; $i -lt $Done; $i++) { Set-StepEnd $Sync.Steps[$i] 'ok' (9 + 7 * $i % 24) }
        if ($Done -lt $specs.Count) { Start-RunStep $Sync.Steps[$Done]; $Sync.Steps[$Done].Started = [DateTime]::UtcNow.AddSeconds(-14.5) }
        $Sync.Status = '[9/17] 7-Zip'; $Sync.Progress = 47 }
    $fail = { param($At, $Record) Set-StepEnd $Sync.Steps[$At] 'failed' 22 $Record }
    $docker = @{ item = @{ fix = 'install-wsl' }; source = 'winget'; exitCode = -1978335226; error = 'x' }
    $bare = @{ error = 'choco: The process cannot access the file C:\ProgramData\chocolatey\lib\7zip\tools\7zip_x64.exe because it is being used by another process.' }
    $views = [ordered]@{
        point    = { & $start 0; Step-Run }
        middle   = { & $start 9; & $fail 3 $docker; Step-Run }
        scrolled = { & $start 14; Step-Run }
        question = { & $start 9; Step-Run; $window.Close() }
        other    = { & $start 9; Step-Run; Show-Page 'tweaks'; Step-Run }
        done     = { & $start $specs.Count; $Sync.Steps = @($Sync.Steps | Where-Object { $_.Id -ne 'flush-dns' }); [void](New-StepOperation); Stop-FakeRun }
        warnings = {
            & $start $specs.Count
            & $fail 3 $docker
            Set-StepEnd $Sync.Steps[6] 'skipped' 1 -Reason 'installed'
            $Sync.Steps[2].Restart = $true
            [void](New-StepOperation 'failed'); Stop-FakeRun 'Done (1 failed)'
        }
        failed   = {
            & $start 0
            $Sync.Steps = @(New-LiveSteps 'install:docker', 'update:7zip', 'tweak:dark-mode', 'install:sshfs-win')
            & $fail 0 $docker
            & $fail 1 $bare
            & $fail 2 @{ error = 'A registry value changed since' }
            & $fail 3 @{ error = 'needs WinFsp, which failed' }
            [void](New-StepOperation 'failed'); Stop-FakeRun 'Done (4 failed)'
        }
        longest  = {
            # The longest cause and advice of all, one below the other.
            & $start 0
            $Sync.Steps = @(New-LiveSteps 'update:git', 'update:vscode', 'install:obs')
            & $fail 0 @{ source = 'winget'; exitCode = -1978335217; error = 'x' }
            & $fail 1 @{ error = 'x (hash mismatch)' }
            & $fail 2 @{ source = 'winget'; exitCode = -1978335226; installerCode = 740; error = 'x' }
            [void](New-StepOperation 'failed'); Stop-FakeRun 'Done (3 failed)'
        }
        stopped  = {
            & $start 9
            foreach ($step in $Sync.Steps[9..($specs.Count - 1)]) { Set-StepEnd $step 'skipped' 0 -Reason 'cancelled' }
            [void](New-StepOperation 'cancelled'); Stop-FakeRun 'Cancelled (8 of 17 processed)'
        }
        nothing  = { & $start 0; $Sync.Steps = @(); $Sync.Failed = 1; Stop-FakeRun 'Another Toolbox operation is running' }
        result   = {
            & $start $specs.Count; [void](New-StepOperation); Stop-FakeRun
            Add-GuiSteps (New-ActionSteps 'install' (Get-ListRow 'obs').Cb.Tag)
            Show-Page 'apps'
        }
    }
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    foreach ($size in @(960, 640), @(1280, 800)) {
        $hidden = New-HiddenHost $window $size[0] $size[1]
        try {
            foreach ($language in 'en', 'sk') {
                Set-WindowLanguage $language
                foreach ($view in $views.Keys) {
                    $Ui.Running = $false; $Ui.CloseAsk = $false; Update-CloseAsk
                    Set-GuiPlan
                    Show-Page 'run'
                    & $views[$view]
                    # Laid out before the colours change, see the pages test in window-tests.ps1.
                    $hidden.Content.UpdateLayout()
                    if ($Ui.Running) { Step-Run; $hidden.Content.UpdateLayout() }   # as the next heartbeat does
                    foreach ($theme in 'dark', 'light') {
                        Set-WindowTheme $theme
                        $path = Join-Path $shots ('run-{0}-{1}-{2}-{3}x{4}.png' -f $view, $language, $theme, $size[0], $size[1])
                        Save-WindowImage $hidden $size[0] $size[1] $path
                        foreach ($problem in Find-LayoutProblems $hidden) { $bad += "$view $language $theme $($size[0]): $problem" }
                    }
                    if ($view -in 'middle', 'scrolled', 'question') {
                        $row = @($Ui.Run.Rows | Where-Object { $_.Status -eq 'running' })[0].Root
                        $top = $row.TranslatePoint((New-Object Windows.Point(0, 0)), $Ui.RunScroll).Y
                        if ($top -lt 0 -or $top + 48 -gt $Ui.RunScroll.ViewportHeight) { $bad += "$view $language $($size[0]): the running row is out of sight" }
                    }
                }
            }
            $hidden.Source.RootVisual = $null
            $window.Content = $hidden.Content
        } finally { $hidden.Source.Dispose() }
    }
    $Ui.Running = $false; $Sync.Busy = $false; $Sync.Cancel = $false; $Sync.Steps = @(); $Sync.OperationId = ''
    if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
    $true
}
