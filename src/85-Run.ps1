# =============================================================================
#  Toolbox :: the page of a run - progress, result, restart and closing
# =============================================================================
# $Ui.Run is the run that goes on, or the last one until "Close" or the next one:
#   Kind    'plan', 'retry' or 'restore'
#   From    the page it was started from
#   Steps   the entries of $Sync.Steps that are drawn (61-Failures.ps1)
#   Rows    @{ Step; Status; Shown; Root; Icon; Name; Word; Time; Note } of each
#   Follow  whether the list keeps the running row in view, Seen the last such row,
#           Offset where the list was scrolled to by us
#   Over    the end is reached; then also Operation, Summary, Restart, Undo, Status,
#           and Later once the restart was put off

# --- texts -------------------------------------------------------------------

function ConvertTo-Sentence {
    # Words of the History page, at the start of a text.
    param([string] $Text)
    if ($Text) { $Text.Substring(0, 1).ToUpper() + $Text.Substring(1) }
}

function Get-StepEntry {
    # The catalog entry of a step, or nothing when it is gone.
    param([hashtable] $Step)
    $section = switch ($Step.Kind) {
        { $_ -in 'install', 'uninstall', 'update' } { 'apps' }
        { $_ -in 'script', 'point' }                { 'scripts' }
        default                                     { 'tweaks' }
    }
    if ($Step.Id) { @($Toolbox.Manifest[$section]) | Where-Object { $_ -and $_.id -eq $Step.Id } | Select-Object -First 1 }
}

function Get-StepName {
    param([hashtable] $Step)
    if ($Step.Kind -eq 'point') { return Get-Text 'Restore point' }
    $entry = Get-StepEntry $Step
    if ($entry) { Get-EntryName $entry } elseif ($Step.Name) { $Step.Name } else { '?' }
}

function Get-StepVerb {
    param([string] $Kind)
    switch ($Kind) {
        'install'   { Get-Text 'Installing' }
        'update'    { Get-Text 'Updating' }
        'uninstall' { Get-Text 'Uninstalling' }
        'tweak'     { Get-Text 'Applying' }
        'untweak'   { Get-Text 'Undoing' }
        'revert'    { Get-Text 'Restoring' }
        'point'     { Get-Text 'Creating' }
        default     { ConvertTo-Sentence (Get-Text 'running') }
    }
}

function Get-StepWord {
    param([hashtable] $Step, [string] $Status)
    $word = switch ($Status) {
        'pending' { return Get-Text 'Waiting' }
        'running' { Get-StepVerb $Step.Kind }
        'ok'      { if ($Step.Kind -eq 'point') { Get-Text 'Created' } else { Get-Text 'Done' } }
        'failed'  { ConvertTo-Sentence (Get-Text 'failed') }
    }
    if ($word) { return $(if ($Step.Retries) { '{0}, {1}' -f $word, (Get-RetryText $Step.Retries) } else { $word }) }
    $why = switch ($Step.Reason) {
        'installed' { Get-Text 'already installed' }
        'unchanged' { Get-Text 'already as it was before' }
        'cancelled' { (Get-Text 'Cancelled').ToLower() }
        'stopped'   { Get-Text 'interrupted' }
        'dry run'   { Get-Text 'trial run' }
        'needed'    {
            $by = @{ Kind = 'uninstall'; Id = $Step.NeededBy.id; Name = Get-ShownText $Step.NeededBy.name }
            Get-Text '{0} was not uninstalled and still needs it' (Get-StepName $by)
        }
    }
    (@((ConvertTo-Sentence (Get-Text 'skipped')), $why) | Where-Object { $_ }) -join ', '
}

function Get-RetryText { param([int] $Count) Get-PluralText $Count '{0} retry' '{0} retries' }

function Get-DurationText {
    param([double] $Seconds)
    $whole = [int][Math]::Floor($Seconds)
    if ($whole -lt 60) { return "$whole s" }
    '{0}:{1:00}' -f [int][Math]::Floor($whole / 60), ($whole % 60)
}

function Get-StepTime {
    param([hashtable] $Step, [string] $Status)
    if ($Status -eq 'running') { return Get-DurationText ([DateTime]::UtcNow - $Step.Started).TotalSeconds }
    # Less than a second still took something.
    if ($Step.Seconds) { Get-DurationText ([Math]::Max(1, [Math]::Round($Step.Seconds))) } else { '' }
}

function Get-CountedSteps {
    # The restore point is no part of the plan, unless it is all there is.
    $steps = @($Ui.Run.Steps | Where-Object { $_ })
    $counted = @($steps | Where-Object { $_.Kind -ne 'point' })
    if ($counted) { $counted } else { $steps }
}

function Get-RunProgressText {
    $run = $Ui.Run
    if (-not $run -or $run.Over -or -not $run.Steps) { return '' }
    Get-Text '{0} of {1} done' $run.Done $run.Total
}

function Get-RunTitle {
    $run = $Ui.Run
    if (-not $run.Over) {
        return $(switch ($run.Kind) {
            'retry'   { Get-Text 'Retrying' }
            'restore' { Get-Text 'Restoring' }
            default   { Get-Text 'Running the plan' }
        })
    }
    if (-not $run.Steps) { return Get-Text 'Nothing was changed' }
    switch ($run.Summary.State) {
        'done'      { Get-Text 'Finished' }
        'warnings'  { Get-Text 'Finished with warnings' }
        'cancelled' { Get-Text 'Stopped' }
        default     { if ($run.Summary.Ok) { Get-Text 'The run broke off' } else { Get-Text 'Nothing worked' } }
    }
}

function Send-LiveText {
    <#  Has a screen reader say a text without moving the focus. -Text when it
        should say more than the element shows. .NET before 4.7.1 cannot. #>
    param($Element, [string] $Text)
    if ('LiveRegionChanged' -notin [Enum]::GetNames([Windows.Automation.Peers.AutomationEvents])) { return }
    [Windows.Automation.AutomationProperties]::SetLiveSetting($Element, 'Polite')
    if ($Text) { [Windows.Automation.AutomationProperties]::SetName($Element, $Text) }
    [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($Element).RaiseAutomationEvent('LiveRegionChanged')
}

# --- rows --------------------------------------------------------------------

$RunRowXaml = @'
<Border BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
  <StackPanel>
    <Grid Margin="18,0" MinHeight="48">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="31"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="61"/>
      </Grid.ColumnDefinitions>
      <Viewbox Width="18" Height="18" HorizontalAlignment="Left"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
      <TextBlock Grid.Column="1" Margin="0,6,16,6" VerticalAlignment="Center" TextWrapping="Wrap"/>
      <TextBlock Grid.Column="2" Margin="0,6,0,6" MaxWidth="360" VerticalAlignment="Center" TextWrapping="Wrap" TextAlignment="Right"/>
      <TextBlock Grid.Column="3" Foreground="{DynamicResource Muted}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
    </Grid>
  </StackPanel>
</Border>
'@

$StepLook = @{
    pending = 'circle', 'Muted'; running = 'play', 'Acc'; ok = 'checkmark-circle', 'Ok'
    failed = 'error-circle', 'Red'; skipped = 'subtract', 'Muted'
}

function Set-RunRow {
    # Everything that depends on the state of a step.
    param([hashtable] $Row, [string] $Status)
    $Row.Status = $Status
    $step = $Row.Step
    $look = $StepLook[$Status]
    Set-Glyph $Row.Icon $look[0] $look[1]
    $Row.Retries = $step.Retries
    $Row.Word.Text = Get-StepWord $step $Status
    Set-ColourKey $Row.Word $look[1]
    $Row.Time.Text = $Row.Shown = Get-StepTime $step $Status
    $Row.Name.Text = Get-StepName $step
    Set-ColourKey $Row.Name $(if ($Status -eq 'pending') { 'Muted' } else { 'Fg' })
    if ($Status -ne 'running') { $Row.Root.ClearValue([Windows.Controls.Border]::BackgroundProperty); return }
    $Row.Root.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'Sel')
    if ($step.Kind -eq 'point' -or $step.Id -eq 'restore-point') {
        $note = New-Object Windows.Documents.Run('  ' + (Get-Text 'This can take a minute or two'))
        $note.FontSize = 13
        Set-ColourKey $note 'Muted'
        $Row.Name.Inlines.Add($note)
    }
}

function Get-FailureText {
    # -> @{ Cause; Advice; Code; Message; Fix } of a failed step as the page shows them.
    param([hashtable] $Step)
    $failure = if ($Step.Failure) { $Step.Failure } else { Get-FailureInfo @{ kind = $Step.Kind; status = 'failed' } }
    $values = $failure.Values
    @{ Cause = Get-Text $failure.Cause @values; Advice = Get-Text $failure.Advice; Code = [string]$failure.Code
       Message = ([string]$failure.Message).Trim(); Fix = [string]$failure.Fix }
}

function Add-FailureDetail {
    # Under a failed step: why, what to try, and what can be done with it.
    param([hashtable] $Row, [int] $Index)
    $text = Get-FailureText $Row.Step
    $name = $Row.Name.Text
    $grid = New-Object Windows.Controls.Grid
    $grid.Margin = '49,0,18,0'
    $last = if ($text.Code) { @((Get-Text 'Exit code'), $text.Code) } elseif ($text.Message) { @((Get-Text 'Message'), $text.Message) }
    $column = 0
    foreach ($pair in @((Get-Text 'Cause'), $text.Cause), @((Get-Text 'What to try'), $text.Advice), $last) {
        $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition))
        if (-not $pair) { continue }
        $cell = New-Object Windows.Controls.StackPanel
        $cell.Margin = '0,0,24,0'
        [void]$cell.Children.Add((New-Text $pair[0] 12 'Muted'))
        $shown = if ($pair[1].Length -gt 300) { $pair[1].Substring(0, 300) + [char]0x2026 } else { $pair[1] }
        [void]$cell.Children.Add((New-Text $shown))
        [Windows.Controls.Grid]::SetColumn($cell, $column++)
        [void]$grid.Children.Add($cell)
    }
    [void]$Row.Root.Child.Children.Add($grid)

    $wrap = New-Object Windows.Controls.WrapPanel
    $wrap.Margin = '49,4,18,18'
    $fix = @($Toolbox.Manifest.scripts | Where-Object { $_ -and $text.Fix -and $_.id -eq $text.Fix })[0]
    $buttons = @(
        if ($fix) { , @((Get-Text 'Plan: {0}' (Get-EntryName $fix)), 'add', "fix|$($fix.id)") }
        , @((Get-Text 'Copy the error'), 'copy', "copy|$Index")
        , @((Get-Text 'Open the log'), 'document-text', 'log')
    )
    foreach ($button in $buttons) {
        [void]$wrap.Children.Add((New-LabelButton $button[0] $button[1] $button[2] $false (Get-Text '{0}: {1}' $name $button[0])))
    }
    $Row.Note = New-Text '' 13
    $Row.Note.Margin = '4,16,0,0'
    [void]$wrap.Children.Add($Row.Note)
    [void]$Row.Root.Child.Children.Add($wrap)
}

function Update-RunPage {
    # Draws the whole page: once when the steps are known, once at the end, and
    # again after a change of language. In between Step-RunPage does the rest.
    $run = $Ui.Run
    if (-not $Ui.RunList) { return }
    $Ui.RunList.Children.Clear()
    $Ui.RunCard.Child = $null
    if (-not $run) { return }
    $steps = @($run.Steps | Where-Object { $_ })
    if ($run.Over) {
        # Each status alone keeps the order of the run.
        $steps = @($steps | Where-Object { $_.Status -eq 'failed' }) + @($steps | Where-Object { $_.Status -eq 'skipped' }) +
                 @($steps | Where-Object { $_.Status -notin 'failed', 'skipped' })
    }
    $parsed = Read-RowXaml $RunRowXaml $steps.Count
    $run.Rows = @(for ($i = 0; $i -lt $steps.Count; $i++) {
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $cells = $root.Child.Children[0].Children
        $row = @{ Step = $steps[$i]; Root = $root; Icon = $cells[0].Child.Children[0]; Name = $cells[1]; Word = $cells[2]; Time = $cells[3] }
        Set-RunRow $row $steps[$i].Status
        if ($run.Over -and $steps[$i].Status -eq 'failed') { Add-FailureDetail $row $i }
        # The colour of the running row stays inside the round corners of the card.
        $top = if ($i -eq 0) { 6 } else { 0 }
        $bottom = if ($i -eq $steps.Count - 1) { 6 } else { 0 }
        if ($i -eq 0) { $root.BorderThickness = '0' }
        $root.CornerRadius = New-Object Windows.CornerRadius($top, $top, $bottom, $bottom)
        [void]$Ui.RunList.Children.Add($root)
        $row
    })
    $run.Seen = $null
    $Ui.RunListBox.Visibility = if ($steps) { 'Visible' } else { 'Collapsed' }
    $Ui.RunBar.Visibility = if ($run.Over) { 'Collapsed' } else { 'Visible' }
    $Ui.RunCard.Visibility = if ($run.Over) { 'Visible' } else { 'Collapsed' }
    if ($run.Over) { Update-RunCard }
    Update-StopButton
    Update-RunCount
    if ($Ui.Page -eq 'run') { Update-PageHeader }
}

function Update-RunCount {
    $run = $Ui.Run
    $counted = @(Get-CountedSteps)
    $run.Total = $counted.Count
    $run.Done = @($counted | Where-Object { $_.Status -notin 'pending', 'running' }).Count
    $Ui.RunBar.Value = 100 * $run.Done / [Math]::Max($run.Total, 1)
    # Before the steps are known the status says what is waited for.
    $wait = if ($run.Over -or $run.Steps) { '' } else { Convert-StatusText $Sync.Status }
    if ($Ui.RunWait.Text -cne $wait) { $Ui.RunWait.Text = $wait }
    $Ui.RunWait.Visibility = if ($wait) { 'Visible' } else { 'Collapsed' }
}

function Update-StopButton {
    $stopping = [bool]$Sync.Cancel
    Set-ButtonLabel $Ui.BtnStop $(if ($stopping) { Get-Text 'Stopping after this task' } else { Get-Text 'Stop after this task' }) 'stop'
    $Ui.BtnStop.IsEnabled = -not $stopping
}

# --- while it runs -----------------------------------------------------------

function Open-RunPage {
    param([string] $Kind)
    $from = if ($Ui.Page -eq 'run' -and $Ui.Run) { $Ui.Run.From } else { $Ui.Page }
    $Ui.Run = @{ Kind = $Kind; From = $from; Steps = $null; Rows = @(); Over = $false; Follow = $true; Offset = 0; Seen = $null; Done = 0; Total = 0 }
    Show-Page 'run'
    Update-RunPage
    $Ui.RunScroll.ScrollToTop()
    $Ui.Tabs.UpdateLayout()   # a page just opened cannot take the focus before
    [void]$Ui.RunScroll.Focus()
}

function Reset-RunView {
    # The page was opened: the list follows the run again.
    if ($Ui.Run) { $Ui.Run.Follow = $true; $Ui.Run.Seen = $null }
}

function Step-RunPage {
    # Called by the heartbeat: touches only what is different now.
    $run = $Ui.Run
    if (-not $run -or $run.Over) { return }
    $steps = $Sync.Steps
    if (-not $steps) { Update-RunCount; return }
    if (-not [object]::ReferenceEquals($steps, $run.Steps)) { $run.Steps = $steps; Update-RunPage }
    $changed = $null
    foreach ($row in $run.Rows) {
        $status = $row.Step.Status
        if ($status -ne $row.Status -or $row.Step.Retries -ne $row.Retries) { Set-RunRow $row $status; $changed = $row }
        elseif ($status -eq 'running') {
            $time = Get-StepTime $row.Step $status
            if ($time -cne $row.Shown) { $row.Time.Text = $row.Shown = $time }
        }
    }
    if ($changed) {
        Update-RunCount
        if ($Ui.Page -eq 'run') {
            Update-PageHeader
            Send-LiveText $Ui.PageSub ('{0}. {1}: {2}' -f $Ui.PageSub.Text, (Get-StepName $changed.Step), $changed.Word.Text)
        }
    }
    Show-RunningRow
}

function Show-RunningRow {
    # Scrolls to the running row, once per row and only when it is out of sight.
    $run = $Ui.Run
    if ($Ui.Page -ne 'run' -or -not $run.Follow) { return }
    $row = $null
    foreach ($one in $run.Rows) { if ($one.Status -eq 'running') { $row = $one } }
    if (-not $row -or $row -eq $run.Seen) { return }
    $scroll = $Ui.RunScroll
    $scroll.UpdateLayout()
    $view = $scroll.ViewportHeight
    if ($view -le 0) { return }
    $run.Seen = $row
    $top = $row.Root.TranslatePoint((New-Object Windows.Point(0, 0)), $scroll.Content).Y
    $height = $row.Root.ActualHeight
    # The next row should be in sight too.
    if ($top -ge $scroll.VerticalOffset -and $top + 2 * $height -le $scroll.VerticalOffset + $view) { return }
    $run.Offset = [Math]::Max(0, [Math]::Min($top - $view / 2, $scroll.ScrollableHeight))
    $scroll.ScrollToVerticalOffset($run.Offset)
    $scroll.UpdateLayout()
}

function Request-RunStop {
    if (-not $Ui.Running -or $Sync.Cancel) { return }
    $focused = $Ui.BtnStop.IsKeyboardFocusWithin
    Stop-ToolboxPlan
    Update-StopButton
    if ($focused) { [void]$Ui.RunScroll.Focus() }
}

function Step-Run {
    # Called by the heartbeat during a run.
    $over = -not $Sync.Busy   # before the last look at the steps
    $Ui.Bar.Value = $Sync.Progress
    Set-StatusBar $Sync.Status
    Step-RunPage
    if ($over) { Complete-GuiRun }
}

function Complete-GuiRun {
    Set-Busy $false
    Set-StatusBar $Sync.Status
    if ($Sync.Shell) { $Sync.Shell.Dispose(); $Sync.Shell = $null }
    $Ui.NeedsScan = $true      # installing is what makes markers stale
    Update-HistoryList
    Complete-PlanRun
    Complete-RunPage
    $close = $Ui.CloseWhenDone
    $Ui.CloseAsk = $Ui.CloseWhenDone = $false
    Update-CloseAsk
    if ($close) { $Ui.Window.Close() }
}

# --- the end -----------------------------------------------------------------

function Get-RestartNames {
    # What needs a restart: an installer said so, or the catalog does.
    param([hashtable] $Run)
    $names = @($Run.Summary.Restart)
    foreach ($step in @($Run.Steps | Where-Object { $_ -and $_.Status -eq 'ok' -and $_.Kind -in 'tweak', 'untweak', 'revert', 'script' })) {
        $entry = Get-StepEntry $step
        if ($entry -and $entry.restart -eq 'yes') { $names += $step.Name }
    }
    @($names | Select-Object -Unique)
}

function Complete-RunPage {
    $run = $Ui.Run
    if (-not $run) { return }
    $run.Over = $true
    $run.Status = [string]$Sync.Status
    $run.Trouble = [bool]($Sync.Failed -or $Sync.Cancel)   # also when there was no step to fail
    if ($Sync.OperationId) {
        try { $run.Operation = Read-Operation $Sync.OperationId }
        catch { Add-LogLine 'warn' "Cannot read $($Sync.OperationId): $($_.Exception.Message)" }
        # Its last save failed: the steps know more.
        if ($run.Operation.status -eq 'running') { $run.Operation = $null }
    }
    $run.Summary = if ($run.Operation) { Get-RunSummary -Operation $run.Operation } else { Get-RunSummary -Steps $run.Steps }
    $run.Restart = @(Get-RestartNames $run)
    $run.Undo = @($run.Operation.actions | Where-Object {
        $_ -and $_.kind -in 'tweak', 'untweak', 'revert' -and (Test-ActionRestorable $_) }).Count
    Update-RunPage
    $Ui.RunScroll.ScrollToTop()
    if ($Ui.Page -ne 'run') { Send-LiveText $Ui.StatusText; return }
    Send-LiveText $Ui.PageTitle ('{0}. {1}' -f $Ui.PageTitle.Text, (@(Get-RunNumbers | ForEach-Object { $_[0] }) -join ', '))
    # Whoever reads the log or searches is left there.
    if ($Ui.LogPanel.IsKeyboardFocusWithin -or $Ui.FindOpen) { return }
    $Ui.Tabs.UpdateLayout()
    foreach ($button in $run.Buttons) { if ($button.Focus()) { break } }
}

function Get-RunNumbers {
    # -> @(text, colour) for the first line of the summary.
    $sum = $Ui.Run.Summary
    if (-not ($sum.Ok + $sum.Failed + $sum.Skipped)) { return , @((Convert-StatusText $Ui.Run.Status), 'Fg') }
    , @((Get-PluralText $sum.Ok 'done' 'done'), 'Fg')
    if ($sum.Failed)  { , @((Get-PluralText $sum.Failed 'failed' 'failed'), 'Red') }
    if ($sum.Skipped) { , @((Get-PluralText $sum.Skipped 'skipped' 'skipped'), 'Muted') }
}

function Get-RunFacts {
    $sum = $Ui.Run.Summary
    $whole = [int][Math]::Round($sum.Seconds)
    , @((Get-Text 'Total time'), ('{0:00}:{1:00}' -f [int][Math]::Floor($whole / 60), ($whole % 60)))
    if ($sum.Installed)   { , @((Get-Text 'Installed'), "$($sum.Installed)") }
    if ($sum.Updated)     { , @((Get-Text 'Updated'), "$($sum.Updated)") }
    if ($sum.Uninstalled) { , @((Get-Text 'Uninstalled'), "$($sum.Uninstalled)") }
    if ($sum.Tweaks)      { , @((Get-Text 'System tweaks'), "$($sum.Tweaks)") }
    if ($sum.Scripts)     { , @((Get-Text 'Scripts'), "$($sum.Scripts)") }
    if ($sum.Point -eq 'created') { , @((Get-Text 'Restore point'), (Get-Text 'Created')) }
}

function Update-RunCard {
    $run = $Ui.Run
    $sum = $run.Summary
    $look = if ($sum.State -eq 'failed') { 'error-circle', 'Red' }
            elseif ($sum.State -ne 'done' -or $run.Restart -or $run.Trouble) { 'warning', 'Amber' } else { 'checkmark-circle', 'Ok' }
    $dock = New-Object Windows.Controls.DockPanel
    $icon = New-Glyph $look[0] $look[1] 30
    $icon.Margin = '0,0,14,0'
    $icon.VerticalAlignment = 'Top'
    [void]$dock.Children.Add($icon)
    $stack = New-Object Windows.Controls.StackPanel
    [void]$dock.Children.Add($stack)

    $numbers = New-Object Windows.Controls.WrapPanel
    $numbers.Margin = '0,2,0,0'
    foreach ($number in Get-RunNumbers) {
        $text = New-Text $number[0] 18 $number[1]
        $text.FontWeight = 'SemiBold'
        $text.Margin = '0,0,26,4'
        [void]$numbers.Children.Add($text)
    }
    [void]$stack.Children.Add($numbers)

    $facts = New-Object Windows.Controls.WrapPanel
    $facts.ItemWidth = 176
    $facts.Margin = '0,12,0,0'
    foreach ($fact in Get-RunFacts) {
        $cell = New-Object Windows.Controls.StackPanel
        $cell.Margin = '0,0,12,12'
        [void]$cell.Children.Add((New-Text $fact[0] 12 'Muted'))
        $value = New-Text $fact[1]
        $value.FontWeight = 'SemiBold'
        [void]$cell.Children.Add($value)
        [void]$facts.Children.Add($cell)
    }
    [void]$stack.Children.Add($facts)

    $run.Buttons = @(
        if ($run.Operation -and $sum.RetryCount) {
            # After a stop the rest was never tried: that is no retry.
            $text = if ($sum.RetryCount -le $sum.Failed) { Get-Text 'Retry failed {0}' $sum.RetryCount } else { Get-Text 'Run the rest {0}' $sum.RetryCount }
            New-LabelButton $text 'arrow-clockwise' 'retry' $true
        }
        if ($run.Undo) {
            # Slovak needs another case after the verb, and only one differs in it.
            $text = if ($run.Undo -eq 1) { Get-Text 'Undo 1 tweak' } else { Get-Text 'Undo {0}' (Get-PluralText $run.Undo 'tweak' 'tweaks') }
            New-LabelButton $text 'arrow-undo' 'undo'
        }
        New-LabelButton (Get-Text 'Show the log') 'document-text' 'log'
        New-LabelButton (Get-Text 'Close') 'dismiss' 'close'
    )
    $wrap = New-Object Windows.Controls.WrapPanel
    foreach ($button in $run.Buttons) { [void]$wrap.Children.Add($button) }
    [void]$stack.Children.Add($wrap)
    if ($run.Restart -and -not $run.Later) { [void]$stack.Children.Add((New-RestartStrip)) }
    $Ui.RunCard.Child = $dock
}

function New-RestartStrip {
    $strip = [Windows.Markup.XamlReader]::Parse(@"
<Border $XamlNamespaces Margin="0,18,0,0" Padding="0,8,0,0" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBlock Grid.Column="1" Margin="10,8,16,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <WrapPanel Grid.Column="2" Margin="0,0,-8,0"/>
  </Grid>
</Border>
"@)
    $icon = New-Glyph 'arrow-clockwise' 'Amber' 18
    $icon.Margin = '0,8,0,0'
    [void]$strip.Child.Children.Add($icon)
    $text = $strip.Child.Children[0]
    $text.Text = Get-Text 'A restart is needed to finish. Save your work first.'
    $Ui.Run.StripText = $text
    [void]$strip.Child.Children[1].Children.Add((New-LabelButton (Get-Text 'Restart later') 'clock' 'later'))
    [void]$strip.Child.Children[1].Children.Add((New-LabelButton (Get-Text 'Restart now') 'arrow-clockwise' 'restart'))
    $strip
}

function Start-PcRestart {
    # Not forced: a program with unsaved work can still ask. Any /t above 0 implies /f.
    [void](Invoke-CheckedCli (Join-Path ([Environment]::SystemDirectory) 'shutdown.exe') '/r /t 0')
}

function Set-ClipboardText {
    param([string] $Text)
    [Windows.Clipboard]::SetText($Text)
}

function Remove-PersonalText {
    # Profile folders, account and PC names do not belong in a copied error.
    param([string] $Text)
    foreach ($path in $env:USERPROFILE, "$env:USERPROFILE".Replace('\', '/')) {
        if ($path) { $Text = $Text -replace [regex]::Escape($path), '%USERPROFILE%' }
    }
    $Text = $Text -replace '[A-Za-z]:[\\/]+Users[\\/]+(?!Public[\\/])[^\\/:*?"<>|\r\n]+(?=[\\/])', '%USERPROFILE%'
    foreach ($name in 'COMPUTERNAME', 'USERNAME') {
        $value = [Environment]::GetEnvironmentVariable($name)
        if (-not $value) { continue }
        # A name of one or two letters may be a word: only where an account stands.
        $before = if ("$value".Length -gt 2) { '(?<![\w-])' } else { '(?<=[\w%-]\\)' }
        $Text = $Text -replace "$before$([regex]::Escape($value))(?![\w-])", "%$name%"
    }
    $Text -replace 'S-1-5-21[-\d]+', '%SID%'
}

function Get-ErrorReport {
    param([hashtable] $Step)
    $text = Get-FailureText $Step
    $lines = @(
        Get-StepName $Step
        Get-Text '{0}: {1}' (Get-Text 'Cause') $text.Cause
        if ($text.Code) { Get-Text '{0}: {1}' (Get-Text 'Exit code') $text.Code }
        if ($text.Message) { Get-Text 'Message: {0}' $text.Message }
    )
    (Remove-PersonalText ($lines -join "`r`n")) + "`r`nToolbox $($Toolbox.Version), Windows $([Environment]::OSVersion.Version)"
}

function Copy-StepError {
    param([hashtable] $Row)
    $colour = 'Ok'
    try { Set-ClipboardText (Get-ErrorReport $Row.Step); $said = Get-Text 'Copied' }
    catch { $colour = 'Red'; $said = Get-Text 'Could not be copied: {0}' $_.Exception.GetBaseException().Message }
    $Row.Note.Text = $said
    Set-ColourKey $Row.Note $colour
    Send-LiveText $Row.Note $said
}

function Close-RunPage {
    # Forgets the result. An emptied plan is no place to go back to.
    $page = $Ui.Run.From
    if ($page -eq 'plan' -and -not $Ui.Plan.Count) { $page = 'apps' }
    $Ui.Run = $null
    Show-Page $page
    Update-RunPage
    if ($page -eq 'plan') { Set-PlanFocus } else { [void]$Ui[(Get-NavName $page)].Focus() }
}

function Invoke-RunCommand {
    param([string] $Tag)
    $run = $Ui.Run
    if (-not $run.Over -or $Ui.Running) { return }
    $command, $value = $Tag -split '\|', 2
    switch ($command) {
        'retry' { Start-GuiPlan -Parameters @{ Retry = @{ Id = $run.Operation.id } } -Apps (Get-OperationApps $run.Operation) }
        'undo'  { Open-BackupRestore -Id $run.Operation.id }
        'log'   { Set-LogPanel $true }
        'close' { Close-RunPage }
        'copy'  { Copy-StepError $run.Rows[[int]$value] }
        'fix'   {
            $script = @($Toolbox.Manifest.scripts | Where-Object { $_.id -eq $value })[0]
            Add-GuiSteps (New-ActionSteps 'script' $script)
            Show-Page 'plan'
            Set-PlanFocus
        }
        'later' {
            $run.Later = $true
            Update-RunCard
            $Ui.Tabs.UpdateLayout()
            [void]$run.Buttons[-1].Focus()   # its own button is gone
        }
        'restart' {
            try { Start-PcRestart }
            catch {
                $run.StripText.Text = Get-Text 'The PC could not be restarted: {0}' $_.Exception.Message
                Set-ColourKey $run.StripText 'Red'
                Send-LiveText $run.StripText $run.StripText.Text
            }
        }
    }
}

# --- closing the window during a run -----------------------------------------

function Update-CloseAsk {
    if (-not $Ui.CloseText) { return }
    $Ui.CloseBox.Visibility = if ($Ui.CloseAsk) { 'Visible' } else { 'Collapsed' }
    $waiting = [bool]$Ui.CloseWhenDone
    $Ui.CloseText.Text = if ($waiting) { Get-Text 'Toolbox closes when this task ends.' } else { Get-Text 'A run is in progress.' }
    $Ui.BtnKeepRunning.Content = if ($waiting) { Get-Text 'Keep it open' } else { Get-Text 'Keep running' }
    $Ui.BtnStopClose.Visibility = if ($waiting) { 'Collapsed' } else { 'Visible' }
}

function Request-WindowClose {
    <#  The X, Alt+F4 and the taskbar all raise Closing, which can say no. The end
        of a Windows session does not come through here: it closes programs without
        a WM_CLOSE, so nothing holds it up. #>
    param($Request)
    if (-not $Ui.Running) { return }
    $Request.Cancel = $true
    if ($Ui.Window.WindowState -eq 'Minimized') { $Ui.Window.WindowState = if ($Ui.WasMaximized) { 'Maximized' } else { 'Normal' } }
    if (-not $Ui.CloseAsk) { $Ui.CloseFrom = [Windows.Input.Keyboard]::FocusedElement }
    $Ui.CloseAsk = $true
    Update-CloseAsk
    $Ui.CloseBox.UpdateLayout()
    [void]$Ui.BtnKeepRunning.Focus()
}

function Close-CloseAsk {
    # Goes on. What was stopped already stays stopped.
    $Ui.CloseAsk = $Ui.CloseWhenDone = $false
    Update-CloseAsk
    if ($Ui.CloseFrom -is [Windows.UIElement] -and $Ui.CloseFrom.IsVisible) { [void]$Ui.CloseFrom.Focus() }
    elseif ($Ui.Page -eq 'run') { [void]$Ui.RunScroll.Focus() }
}

# --- events ------------------------------------------------------------------

function Register-RunEvents {
    $click = [Windows.Controls.Primitives.ButtonBase]::ClickEvent
    foreach ($name in 'RunCard', 'RunList') {
        $Ui[$name].AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Invoke-RunCommand ([string]$e.OriginalSource.Tag) })
    }
    $Ui.BtnStop.Add_Click({    Request-RunStop })
    $Ui.BtnShowRun.Add_Click({
        Show-Page 'run'
        $Ui.Tabs.UpdateLayout()
        [void]$Ui.RunScroll.Focus()
    })
    $Ui.RunScroll.Add_ScrollChanged({
        param($scroll, $e)
        $run = $Ui.Run
        if (-not $run -or $run.Over) { return }
        if ($e.ViewportHeightChange -or $e.ExtentHeightChange) { $run.Seen = $null }   # the row may be out of sight now
        elseif ($e.VerticalChange -and [Math]::Abs($e.VerticalOffset - $run.Offset) -gt 1) { $run.Follow = $false }
    })
    $Ui.BtnKeepRunning.Add_Click({ Close-CloseAsk })
    $Ui.BtnStopClose.Add_Click({
        $Ui.CloseWhenDone = $true
        Request-RunStop
        Update-CloseAsk
        [void]$Ui.BtnKeepRunning.Focus()   # its own button is gone
    })
    $Ui.Window.Add_Closing({ param($control, $e) Request-WindowClose $e })
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if ($e.Key -eq 'Escape' -and $Ui.CloseAsk -and -not $Ui.CloseWhenDone) { Close-CloseAsk; $e.Handled = $true }
    })
}
