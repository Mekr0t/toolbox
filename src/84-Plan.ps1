# =============================================================================
#  Toolbox :: the change plan in the window - page, check, bar and start
# =============================================================================
# $Ui.Plan holds the steps (59-Plan.ps1) and $Ui.PlanSteps the same by key. Only
# Set-GuiPlan changes them. $Ui.PlanPoint is the choice about the restore point
# for this plan ($null: as in the settings), $Ui.PlanAgreed the accepted risk,
# $Ui.PlanAsk an open question (also those of other pages), $Ui.PlanFail why there is no restore point.

$SourceUrl = 'https://cdn.winget.microsoft.com/cache/source.msix'
$SourceMinutes = 5

# --- the plan ----------------------------------------------------------------

function Get-StepAction {
    param([hashtable] $Step)
    if ($Step.Reinstall) { 'reinstall' } else { $Step.Kind }
}

function Test-StepAction {
    param([hashtable] $Step, [string] $Action)
    [bool]$Step -and (Get-StepAction $Step) -eq $Action
}

function New-ActionSteps {
    param([string] $Action, [object[]] $Items)
    foreach ($item in $Items) {
        if ($Action -eq 'reinstall') { @{ Kind = 'install'; Item = $item; Reinstall = $true } } else { @{ Kind = $Action; Item = $item } }
    }
}

function Get-HighRiskSteps {
    @($Ui.Plan | Where-Object { $_ -and (Get-PlanMeta $_).Risk -eq 'high' })
}

function Set-GuiPlan {
    # Changes the plan and everything that shows it. Not during a run.
    param([object[]] $Plan, [hashtable] $Note)
    if ($Ui.Running) { return }
    $risky = { @(Get-HighRiskSteps | ForEach-Object { "$($_.Kind) $(Get-PlanKey $_)" }) }
    $before = & $risky
    $Ui.Plan = @($Plan | Where-Object { $_ })
    $steps = @{}
    foreach ($step in $Ui.Plan) { $steps[(Get-PlanKey $step)] = $step }
    $Ui.PlanSteps = $steps
    # What was accepted did not include a step that is new.
    $after = @(& $risky)
    if (-not $after -or @($after | Where-Object { $before -notcontains $_ }).Count) { $Ui.PlanAgreed = $false }
    if (-not $Ui.Plan.Count) { $Ui.PlanPoint = $null }
    $Ui.PlanAsk = $null
    $Ui.PlanFail = $null
    $Ui.PlanNote = $Note
    Update-PlanViews
}

function Add-GuiSteps {
    param([object[]] $Steps, [hashtable] $Note)
    Set-GuiPlan -Plan @(Add-PlanSteps -Plan $Ui.Plan -Steps $Steps -Apps $Toolbox.Manifest.apps -NoNeeds:($Settings['addNeeds'] -eq $false)) -Note $Note
}

function Request-PlanRemoval {
    # Takes one step out, or asks first when planned installs need it.
    param([string] $Key)
    $step = $Ui.PlanSteps[$Key]
    if ($Ui.Running -or -not $step) { return }
    $users = @(if ($step.Kind -eq 'install' -and -not (Test-PlanAppPresent $step.Item)) { Get-PlanUsers -Plan $Ui.Plan -Id $step.Item.id })
    if (-not $users) { Set-GuiPlan -Plan @(Remove-PlanSteps -Plan $Ui.Plan -Keys $Key); return }
    $Ui.PlanAsk = @{ Key = $Key; Users = $users; From = [Windows.Input.Keyboard]::FocusedElement }
    Update-PlanAsk
    [void]$Ui.BtnAskKeep.Focus()
}

function Close-PlanAsk {
    param([switch] $Remove)
    $ask = $Ui.PlanAsk
    if (-not $ask) { return }
    if ($Remove -and $ask.Kind -eq 'delete') { Remove-BackupEntry $ask; return }
    if ($Remove -and $ask.Kind -eq 'keep') { Complete-KeepAsk $ask; return }
    if ($Remove -and $ask.Kind -like 'preset-*') { Complete-PresetAsk $ask; return }
    if ($Remove) { Set-GuiPlan -Plan @(Remove-PlanSteps -Plan $Ui.Plan -Keys (@($ask.Key) + @($ask.Users | ForEach-Object { Get-PlanKey $_ }))) }
    else { $Ui.PlanAsk = $null; Update-PlanAsk }
    # Back to where the question came from, if that is still there.
    if ($ask.From -is [Windows.UIElement] -and $ask.From.IsVisible) { [void]$ask.From.Focus() } else { Set-PlanFocus }
}

function Set-PlanFocus {
    # The page itself: the arrows scroll it and Tab goes to its first control.
    if ($Ui.Page -ne 'plan') { return }
    $Ui.Tabs.UpdateLayout()   # a page just opened cannot take the focus before
    [void]$Ui.PlanScroll.Focus()
}

function Switch-PlanAction {
    # Adds the action, or takes it out when it is the planned one.
    param([string] $Action, [hashtable] $Item)
    $step = @(New-ActionSteps $Action $Item)[0]
    $key = Get-PlanKey $step
    if (Test-StepAction $Ui.PlanSteps[$key] $Action) { Request-PlanRemoval $key } else { Add-GuiSteps $step }
}

function Switch-RowPlan {
    # A click in a list. -> $true when it was the button of a row.
    param([string] $Kind, $Button)
    foreach ($row in $Rows[$Kind]) {
        if ($row.Act -ne $Button) { continue }
        $step = $Ui.PlanSteps["${Kind}:$($row.Id)"]
        $action = if ($step) { Get-StepAction $step } else { Get-RowAction $row }
        if ($action) { Switch-PlanAction $action $row.Cb.Tag }
        return $true
    }
    $false
}

function Sync-GuiPlan {
    # After a scan, or with -Updates after winget has listed the updates.
    param([switch] $Updates)
    if ($Ui.Running -or -not $Ui.Plan) { return }
    $found = Sync-PlanWithPc -Plan $Ui.Plan -Apps $Toolbox.Manifest.apps -Updates:$Updates
    if ($found.Dropped) {
        Add-LogLine 'info' "Already as planned, taken out of the plan: $(@($found.Dropped | ForEach-Object { $_.Item.name }) -join ', ')"
        Set-GuiPlan -Plan $found.Plan
    } else { Update-PlanViews }
}

function Update-PlanViews {
    if (-not $Ui.BarBox) { return }
    if ($Ui.Running) { $Ui.PlanAsk = $null }
    foreach ($kind in 'apps', 'tweaks', 'scripts') { foreach ($row in $Rows[$kind]) { Set-RowButton $row } }
    Update-SelectionLines
    Update-Detail
    Update-PlanAsk
    Update-PlanBar
    Set-RecordLocks
    Update-PresetPages
    $Ui.HomeDue = $true
    Update-Search
    if ($Ui.Page -eq 'plan') { Update-PlanPage; Update-PageHeader }
}

# --- texts -------------------------------------------------------------------

function Get-ShortList {
    # "A, B and 3 more"
    param([string[]] $Names, [int] $Most = 3)
    if ($Names.Count -le $Most) { return $Names -join ', ' }
    Get-Text '{0} and {1} more' ($Names[0..($Most - 2)] -join ', ') ($Names.Count - $Most + 1)
}

function Get-StepNames {
    param([object[]] $Steps)
    @($Steps | ForEach-Object { Get-EntryName $_.Item })
}

function Get-PlanCountsText {
    # "2 installs, 1 update"
    $n = @{}
    foreach ($step in $Ui.Plan) { $n[$step.Kind]++ }
    $tweaks = $n['tweak'] + $n['untweak']
    $parts = @(
        if ($n['install'])   { Get-PluralText $n['install'] 'install' 'installs' }
        if ($n['update'])    { Get-PluralText $n['update'] 'update' 'updates' }
        if ($n['uninstall']) { Get-PluralText $n['uninstall'] 'removal' 'removals' }
        if ($tweaks)         { Get-PluralText $tweaks 'tweak' 'tweaks' }
        if ($n['script'])    { Get-PluralText $n['script'] 'script' 'scripts' }
    )
    $parts -join ', '
}

function Get-StepNote {
    # What stands beside the name in the plan.
    param([hashtable] $Step)
    $id = [string]$Step.Item.id
    if ($Step.Kind -in 'install', 'uninstall') {
        $users = @($Ui.Plan | Where-Object { $_.Kind -eq 'install' -and @($_.Item.requires) -contains $id })
        if ($users.Count -eq 1) { return Get-Text 'needed by {0}' (Get-EntryName $users[0].Item) }
        if ($users) { return Get-Text 'needed by {0} and other apps' (Get-EntryName $users[0].Item) }
    }
    if ($Step.Reinstall) { return Get-Text 'installed again' }
    if ($Step.Kind -eq 'script' -and $id -eq 'restore-point') { return Get-Text 'runs first' }
    if ($Step.Kind -eq 'update') {
        $info = Get-AppInfo $Step.Item
        # The no-break space keeps the arrow with the new version.
        if ($info.Version -and $info.Available) { '{0} {1}{2}{3}' -f $info.Version, [char]0x2192, [char]0x00A0, $info.Available }
    }
}

function Get-GroupTitle {
    param([string] $Kind, [int] $Count)
    switch ($Kind) {
        'install'   { Get-Text 'Install ({0})' $Count }
        'update'    { Get-Text 'Update ({0})' $Count }
        'uninstall' { Get-Text 'Uninstall ({0})' $Count }
        'tweak'     { Get-Text 'Apply tweaks ({0})' $Count }
        'untweak'   { Get-Text 'Undo tweaks ({0})' $Count }
        'script'    { Get-Text 'Run scripts ({0})' $Count }
    }
}

function Get-NoteText {
    # What the last change of the plan was, or why a run did not start.
    $note = $Ui.PlanNote
    if (-not $note) { return '' }
    if ($note.Kind -eq 'status') { return Convert-StatusText $note.Values }
    $text = Get-Text '{0}: added {1}, already in place {2}.' $note.Values[0] $note.Values[1] $note.Values[2]
    if ($note.Values[3]) { $text += ' ' + (Get-Text 'Not in this catalog: {0}.' $note.Values[3]) }
    $text
}

# --- what holds the plan up --------------------------------------------------

function Test-PlanPoint {
    # Whether this plan creates a restore point first.
    if ($Ui.PlanSteps['scripts:restore-point']) { return $true }
    if ($null -ne $Ui.PlanPoint) { $Ui.PlanPoint } else { [bool]$Settings['restorePoint'] }
}

function Get-OnlineSteps {
    # What cannot work without the internet.
    @($Ui.Plan | Where-Object { $_ -and $_.Kind -in 'install', 'update' })
}

function Test-PlanOffline { $Ui.PlanEnv -and $Ui.PlanEnv.Online -eq $false }

function Get-PlanBlock {
    # -> why the plan cannot start: 'conflict', 'offline', 'risk', or ''.
    if (@(Get-PlanConflicts -Plan $Ui.Plan -Apps $Toolbox.Manifest.apps).Count) { return 'conflict' }
    if ((Test-PlanOffline) -and (Get-OnlineSteps)) { return 'offline' }
    if ($Settings['confirmRisk'] -and -not $Ui.PlanAgreed -and (Get-HighRiskSteps)) { return 'risk' }
    ''
}

function Update-PlanEnvironment {
    # -> $true when something the page shows is different now.
    param([switch] $Force, [int] $Seconds = 3)
    $old = $Ui.PlanEnv
    if (-not $Force -and $old -and ([DateTime]::UtcNow - $old.At).TotalSeconds -lt $Seconds) { return }
    $Ui.PlanEnv = Get-PlanEnvironment -NoWinget
    $Ui.PlanEnv.At = [DateTime]::UtcNow
    Set-NetworkState $Ui.PlanEnv.Online   # the banner says the same
    if ($old -and $old.Online -eq $Ui.PlanEnv.Online) { return }
    $Ui.SourceResult = $null   # it was about another connection
    $true
}

# --- are the install sources there -------------------------------------------

function Start-SourceCheck {
    # Looks for winget and asks its server for the headers of one file, in a
    # runspace of its own; the window stays free.
    if ($Ui.SourceCheck) { return }
    $body = @'
$found = @{ Winget = $null; Choco = [bool](Get-Command choco -CommandType Application -ErrorAction SilentlyContinue); Error = '' }
try { $found.Winget = [bool](Get-WingetPath) } catch { }
try {
    $request = [Net.WebRequest]::Create($Url)
    $request.Method = 'HEAD'
    $request.Timeout = 10000
    $request.GetResponse().Close()
} catch { $found.Error = [string]$_.Exception.GetBaseException().Message }
$found
'@
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Url)`nfunction Get-WingetPath {`n$((Get-Command Get-WingetPath -CommandType Function).Definition)`n}`n$body").
        AddArgument($SourceUrl)
    $Ui.SourceCheck = @{ Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Stop-SourceCheck {
    if (-not $Ui.SourceCheck) { return }
    [void]$Ui.SourceCheck.Shell.BeginStop($null, $null)
    $Ui.SourceCheck = $null
}

function Step-PlanCheck {
    # Called by the heartbeat. Never waits. Asks only for an open page with a
    # plan that installs something, and again after five minutes at the earliest.
    $check = $Ui.SourceCheck
    if ($check -and $check.Handle.IsCompleted) {
        $found = try { @($check.Shell.EndInvoke($check.Handle)) | Select-Object -Last 1 }
                 catch { @{ Error = [string]$_.Exception.GetBaseException().Message } }
        if ($found -isnot [hashtable]) { $found = @{ Error = 'no answer' } }
        $check.Shell.Dispose()
        $Ui.SourceCheck = $null
        $found.At = [DateTime]::UtcNow
        $Ui.SourceResult = $found
        if ($found.Error) { Add-LogLine 'dim' "Install sources: $($found.Error)" }
        if ($Ui.Page -eq 'plan') { Update-PlanCheck }
    }
    if ($Ui.Page -ne 'plan' -or $Ui.Running -or -not $Ui.Plan) { return }
    if (Update-PlanEnvironment -Seconds 5) { Update-PlanCheck; Update-PlanBar }
    if ($Ui.SourceCheck -or (Test-PlanOffline) -or -not (Get-OnlineSteps)) { return }
    if (-not $Ui.SourceResult -or ([DateTime]::UtcNow - $Ui.SourceResult.At).TotalMinutes -ge $SourceMinutes) {
        $Ui.SourceResult = $null
        Start-SourceCheck
        Update-PlanCheck
    }
}

# --- buttons with an icon ----------------------------------------------------

function Set-ButtonLabel {
    # The name is for screen readers, when the text alone does not say enough.
    param($Button, [string] $Text, [string] $Icon, [string] $Colour = 'Fg', [string] $Name = $Text)
    $content = New-Object Windows.Controls.DockPanel
    $glyph = New-Glyph $Icon $Colour 14
    $glyph.Margin = '0,0,8,0'
    [void]$content.Children.Add($glyph)
    [void]$content.Children.Add((New-Text $Text 13 $Colour))
    $Button.Content = $content
    [Windows.Automation.AutomationProperties]::SetName($Button, $Name)
}

function New-GlyphButton {
    # The text is a TextBlock, so an underscore in it is no access key.
    param([string] $Text, [string] $Icon, [string] $Tag, [string] $Name = $Text, [switch] $Primary)
    $button = New-Object Windows.Controls.Button
    $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, $(if ($Primary) { 'BtnPrimary' } else { 'Btn' }))
    Set-ButtonLabel $button $Text $Icon $(if ($Primary) { 'OnBtn' } else { 'Fg' }) $Name
    $button.FontWeight = 'SemiBold'
    $button.Tag = $Tag
    $button
}

function New-LabelButton {
    # One of several that may wrap.
    param([string] $Text, [string] $Icon, [string] $Tag, [bool] $Primary, [string] $Name = $Text)
    $button = New-GlyphButton $Text $Icon $Tag $Name -Primary:$Primary
    $button.Margin = '0,8,8,0'
    $button
}

# --- plan check --------------------------------------------------------------

function New-PlanCheck {
    # Rank 0 blocks, 1 warns, 2 is fine. Buttons: @(text, icon, choice, primary).
    param([int] $Rank, [string] $Title, [string] $Text, [object[]] $Buttons, $Data, [string] $Icon, [string] $Colour)
    $look = @(@('error-circle', 'Red'), @('warning', 'Amber'), @('checkmark-circle', 'Ok'))[$Rank]
    @{ Rank = $Rank; Title = $Title; Text = $Text; Buttons = @($Buttons | Where-Object { $_ }); Data = $Data
       Icon = $(if ($Icon) { $Icon } else { $look[0] }); Colour = $(if ($Colour) { $Colour } else { $look[1] }) }
}

function Get-PlanChecks {
    # Problems first, then warnings, then what is fine.
    $environment = if ($Ui.PlanEnv) { $Ui.PlanEnv } else { @{} }
    $checks = @(
        foreach ($conflict in @(Get-PlanConflicts -Plan $Ui.Plan -Apps $Toolbox.Manifest.apps)) {
            $app = Get-EntryName $conflict.App
            $need = Get-EntryName $conflict.Need
            if ($conflict.Type -eq 'missing') {
                New-PlanCheck 0 (Get-Text 'Missing dependency') (Get-Text '{0} needs {1}.' $app $need) `
                    @(, @((Get-Text 'Add {0}' $need), 'add', 'add', $true)) $conflict
                continue
            }
            # An app on this PC goes with what it needs; another one is not installed.
            $drop = if (Test-PlanAppPresent $conflict.App) { Get-Text 'Also uninstall {0}' $app } else { Get-Text 'Drop {0}' $app }
            New-PlanCheck 0 (Get-Text 'Dependency conflict') (Get-Text '{0} needs {1}, which you want to uninstall.' $app $need) `
                @(@((Get-Text 'Keep {0}' $need), 'checkmark', 'keep', $true), @($drop, 'dismiss', 'drop', $false)) $conflict
        }

        $online = @(Get-OnlineSteps)
        if ($online -and (Test-PlanOffline)) {
            New-PlanCheck 0 (Get-PluralText $online.Count 'item needs the internet' 'items need the internet') `
                (Get-ShortList (Get-StepNames $online) 6) @(, @((Get-Text 'Remove them'), 'dismiss', 'remove', $false)) $online
        } elseif ($online) {
            $source = $Ui.SourceResult
            if (-not $source) { New-PlanCheck 2 (Get-Text 'Checking install sources') -Icon 'circle' -Colour 'Muted' }
            elseif ($source.Error) {
                New-PlanCheck 1 (Get-Text 'Install sources do not answer') (Get-Text 'The plan can start anyway.') `
                    @(, @((Get-Text 'Try again'), 'arrow-clockwise', 'sources', $false))
            } else { New-PlanCheck 2 (Get-Text 'Install sources are available') }
            # What each of them is tried with first. Updates know only winget.
            $first = @($online | ForEach-Object {
                if ($_.Kind -eq 'update') { 'winget' } else { [string](Get-ItemProp @(Get-InstallSteps $_.Item $Settings['manager'])[0] 'type' 'winget') }
            })
            if ($source -and $source.Winget -eq $false -and $first -contains 'winget') {
                New-PlanCheck 1 (Get-Text 'winget is missing, Toolbox installs it first')
            }
            if ($source -and $source.Choco -eq $false -and $first -contains 'choco') {
                New-PlanCheck 1 (Get-Text 'Chocolatey is missing, Toolbox installs it first')
            }
        }

        $restart = @($Ui.Plan | Where-Object { (Get-PlanMeta $_).Restart -eq 'yes' })
        if ($restart) {
            New-PlanCheck 1 (Get-PluralText $restart.Count 'operation needs a restart' 'operations need a restart') (Get-ShortList (Get-StepNames $restart) 6)
        }
        if ($null -ne $environment.FreeBytes) {
            $free = $environment.FreeBytes / 1GB
            $shown = if ($free -ge 10) { [string][Math]::Floor($free) }
                     else { ([Math]::Floor($free * 10) / 10).ToString('0.#', [Globalization.CultureInfo]::GetCultureInfo($TextState.Language)) }
            $text = Get-Text '{0} GB free on drive {1}' $shown $environment.Drive
            if ($free -ge 10) { New-PlanCheck 2 $text } else { New-PlanCheck 1 $text (Get-Text 'That may not be enough for installs.') }
        }
        if ($environment.Admin -eq $true) { New-PlanCheck 2 (Get-Text 'Toolbox runs as administrator') }
        elseif ($environment.Admin -eq $false) { New-PlanCheck 1 (Get-Text 'Toolbox does not run as administrator') (Get-Text 'Some changes may fail.') }
    )
    foreach ($rank in 0, 1, 2) { $checks | Where-Object { $_.Rank -eq $rank } }
}

function Invoke-PlanCheck {
    # A button of the check; its Tag is "<number of the check>|<choice>".
    param([string] $Tag)
    if ($Ui.Running) { return }
    $number, $choice = $Tag -split '\|'
    $check = $Ui.PlanCheckList[[int]$number]
    switch ($choice) {
        'sources' { $Ui.SourceResult = $null; Start-SourceCheck; Update-PlanCheck }
        'remove'  { Set-GuiPlan -Plan @(Remove-PlanSteps -Plan $Ui.Plan -Keys @($check.Data | ForEach-Object { Get-PlanKey $_ })) }
        default   { Set-GuiPlan -Plan @(Resolve-PlanConflict -Plan $Ui.Plan -Conflict $check.Data -Choice $choice -Apps $Toolbox.Manifest.apps -NoNeeds:($Settings['addNeeds'] -eq $false)) }
    }
}

function Update-PlanCheck {
    if (-not $Ui.PlanChecks) { return }
    $focused = $Ui.PlanChecks.IsKeyboardFocusWithin
    $Ui.PlanCheckList = @(Get-PlanChecks)
    $Ui.PlanChecks.Children.Clear()
    for ($i = 0; $i -lt $Ui.PlanCheckList.Count; $i++) {
        $check = $Ui.PlanCheckList[$i]
        $line = New-Object Windows.Controls.DockPanel
        $line.Margin = '0,12,0,0'
        $icon = New-Glyph $check.Icon $check.Colour 18
        $icon.Margin = '0,1,11,0'
        $icon.VerticalAlignment = 'Top'
        [void]$line.Children.Add($icon)
        $stack = New-Object Windows.Controls.StackPanel
        $title = New-Text $check.Title
        if ($check.Buttons) { $title.FontWeight = 'SemiBold' }
        [void]$stack.Children.Add($title)
        if ($check.Text) { [void]$stack.Children.Add((New-Text $check.Text 13 'Muted')) }
        if ($check.Buttons) {
            $wrap = New-Object Windows.Controls.WrapPanel
            foreach ($entry in $check.Buttons) {
                $button = New-LabelButton $entry[0] $entry[1] "$i|$($entry[2])" ([bool]$entry[3])
                $button.IsEnabled = -not $Ui.Running
                [void]$wrap.Children.Add($button)
            }
            [void]$stack.Children.Add($wrap)
        }
        [void]$line.Children.Add($stack)
        [void]$Ui.PlanChecks.Children.Add($line)
    }
    if ($focused) { Set-PlanFocus }   # its button is gone

    $locked = [bool]$Ui.PlanSteps['scripts:restore-point']
    $risky = @(Get-HighRiskSteps)
    $applying = $Ui.Applying
    $Ui.Applying = $true
    $Ui.BoxPoint.IsChecked = [bool](Test-PlanPoint)
    $Ui.BoxRisk.IsChecked = [bool]$Ui.PlanAgreed
    $Ui.Applying = $applying
    $Ui.BoxPoint.IsEnabled = -not $locked -and -not $Ui.Running
    $Ui.BoxPointText.Text = if ($locked) { Get-Text 'Already in the plan, created only once.' } else { Get-Text 'The state of tweaks is saved either way.' }
    $Ui.BoxRisk.IsEnabled = -not $Ui.Running
    $Ui.BoxRiskText.Text = (Get-StepNames $risky) -join ', '
    $Ui.RiskArea.Visibility = if ($risky -and $Settings['confirmRisk']) { 'Visible' } else { 'Collapsed' }
}

# --- page --------------------------------------------------------------------

$PlanRowXaml = @'
<Border BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0">
  <Grid Margin="18,0,8,0" MinHeight="42">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/>
      <ColumnDefinition Width="112"/><ColumnDefinition Width="96"/><ColumnDefinition Width="36"/>
    </Grid.ColumnDefinitions>
    <Border Width="22" Height="22" Margin="0,0,12,0" VerticalAlignment="Center"/>
    <TextBlock Grid.Column="1" Margin="0,4,12,4" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <DockPanel Grid.Column="2" VerticalAlignment="Center">
      <Viewbox DockPanel.Dock="Left" Width="15" Height="15" Margin="0,0,6,0"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
      <TextBlock FontSize="13"/>
    </DockPanel>
    <TextBlock Grid.Column="3" FontSize="13" Margin="0,0,8,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <TextBlock Grid.Column="4" FontSize="13" Margin="0,0,4,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <Button Grid.Column="5"/>
  </Grid>
</Border>
'@

function New-PlanGroup {
    # A card with the heading and one row per step.
    param([string] $Kind, [object[]] $Steps)
    $card = New-Object Windows.Controls.Border
    $card.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'CardBox')
    $card.Margin = '0,0,0,14'
    $stack = New-Object Windows.Controls.StackPanel
    $card.Child = $stack
    $head = [Windows.Markup.XamlReader]::Parse(@"
<Grid $XamlNamespaces Margin="18,0,8,0" Height="41">
  <Grid.ColumnDefinitions>
    <ColumnDefinition Width="*"/><ColumnDefinition Width="104"/><ColumnDefinition Width="112"/><ColumnDefinition Width="96"/><ColumnDefinition Width="36"/>
  </Grid.ColumnDefinitions>
  <TextBlock FontWeight="SemiBold" VerticalAlignment="Center"/>
  <TextBlock Grid.Column="1" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Center"/>
  <TextBlock Grid.Column="2" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Center"/>
  <TextBlock Grid.Column="3" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Center"/>
</Grid>
"@)
    $texts = @((Get-GroupTitle $Kind $Steps.Count), (Get-Text 'Risk'), (Get-Text 'Reversible'), (Get-Text 'Restart'))
    for ($i = 0; $i -lt 4; $i++) { $head.Children[$i].Text = $texts[$i] }
    [void]$stack.Children.Add($head)

    $parsed = Read-RowXaml $PlanRowXaml $Steps.Count
    foreach ($step in $Steps) {
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $cells = $root.Child.Children
        $key = Get-PlanKey $step
        if ($key -like 'apps:*') { Set-IconHost $cells[0] $step.Item 22 } else { $cells[0].Visibility = 'Collapsed' }
        $name = Get-EntryName $step.Item
        $cells[1].Inlines.Add((New-Object Windows.Documents.Run($name)))
        $note = Get-StepNote $step
        if ($note) {
            $run = New-Object Windows.Documents.Run("  $note")
            $run.FontSize = 13
            Set-ColourKey $run 'Muted'
            $cells[1].Inlines.Add($run)
        }
        $meta = Get-PlanMeta $step
        if ($RiskLook[$meta.Risk]) { Set-Glyph $cells[2].Children[0].Child.Children[0] $RiskLook[$meta.Risk][0] $RiskLook[$meta.Risk][1] }
        $cells[2].Children[1].Text = Get-RiskText $meta.Risk
        $cells[3].Text = Get-ReversibleText $meta.Reversible
        $cells[4].Text = Get-RestartText $meta.Restart
        $button = New-IconButton $cells[5] $key (Get-Text 'Remove from plan: {0}' $name) 'dismiss' 'Muted'
        $button.Content.Width = $button.Content.Height = 14
        $button.VerticalAlignment = 'Center'
        $button.IsEnabled = -not $Ui.Running
        [void]$stack.Children.Add($root)
    }
    $card
}

function Get-RemoveButtons {
    foreach ($card in $Ui.PlanGroups.Children) { $card.Child.Children | Select-Object -Skip 1 | ForEach-Object { $_.Child.Children[5] } }
}

function Update-PlanGroups {
    # The keyboard stays on the row it was on, or on the one that took its place.
    $at = -1
    if ($Ui.PlanGroups.IsKeyboardFocusWithin) { $at = [Array]::IndexOf(@(Get-RemoveButtons), [Windows.Input.Keyboard]::FocusedElement) }
    $Ui.PlanGroups.Children.Clear()
    $ordered = @(Get-PlanOrder -Plan $Ui.Plan -Apps $Toolbox.Manifest.apps)
    foreach ($kind in 'install', 'update', 'uninstall', 'tweak', 'untweak', 'script') {
        $steps = @($ordered | Where-Object { $_.Kind -eq $kind })
        if ($steps) { [void]$Ui.PlanGroups.Children.Add((New-PlanGroup $kind $steps)) }
    }
    if ($at -lt 0) { return }
    $buttons = @(Get-RemoveButtons)
    if ($buttons) { $Ui.PlanGroups.UpdateLayout(); [void]$buttons[[Math]::Min($at, $buttons.Count - 1)].Focus() }
}

function Set-PlanLayout {
    # The check stands beside the groups, or above them when there is no room.
    if (-not $Ui.PlanSide) { return }
    $wide = $Ui.Width - $Ui.NavColumn.Width.Value -ge 1000
    $Ui.PlanSide.Width = if ($wide) { 328 } else { [double]::NaN }
    $Ui.PlanSide.Margin = if ($wide) { '16,0,0,14' } else { '0,0,0,14' }
    [Windows.Controls.Grid]::SetColumn($Ui.PlanSide, [int]$wide)
    [Windows.Controls.Grid]::SetColumnSpan($Ui.PlanSide, $(if ($wide) { 1 } else { 2 }))
    [Windows.Controls.Grid]::SetRow($Ui.PlanGroups, [int](-not $wide))
    [Windows.Controls.Grid]::SetColumnSpan($Ui.PlanGroups, $(if ($wide) { 1 } else { 2 }))
}

function Test-PointPolicy {
    $value = try {
        (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore' -ErrorAction Stop).DisableSR
    } catch { $null }
    $value -eq 1
}

function Get-PointFailText {
    # The reason in plain words. The original message is shown under it.
    param([string] $Message)
    if ((Test-PointPolicy) -or $Message -match 'policy') { return Get-Text 'A policy of this PC keeps System Restore off' }
    # 0x80070422: the service is disabled; the code is there in every language.
    if ($Message -match '0x80070422|turned off|is disabled') { return Get-Text 'System protection is off and could not be turned on' }
    Get-Text 'Windows did not create the restore point'
}

function Update-PlanPage {
    if (-not $Ui.PlanGroups) { return }
    $any = [bool]$Ui.Plan.Count
    $Ui.PlanScroll.Visibility = if ($any) { 'Visible' } else { 'Collapsed' }
    $Ui.PlanEmpty.Visibility = if ($any) { 'Collapsed' } else { 'Visible' }
    $Ui.PlanNoteText.Text = Get-NoteText
    $Ui.PlanNoteText.Visibility = if ($Ui.PlanNoteText.Text) { 'Visible' } else { 'Collapsed' }
    $failed = $any -and $Ui.PlanFail -and -not $Ui.Running
    $Ui.FailBox.Visibility = if ($failed) { 'Visible' } else { 'Collapsed' }
    if ($failed) {
        $Ui.PlanFailTitle.Text = Get-PointFailText $Ui.PlanFail
        $Ui.PlanFailDetail.Text = Get-Text 'Message: {0}' $Ui.PlanFail
        # Without the script nothing would be left to run.
        $others = @($Ui.Plan | Where-Object { (Get-PlanKey $_) -ne 'scripts:restore-point' }).Count
        $Ui.BtnPointSkip.Visibility = if ($others) { 'Visible' } else { 'Collapsed' }
    }
    Update-PlanGroups
    Update-PlanCheck
}

# --- question and bar --------------------------------------------------------

function Update-PlanAsk {
    if (-not $Ui.PlanAskText) { return }
    $ask = $Ui.PlanAsk
    $Ui.AskBox.Visibility = if ($ask) { 'Visible' } else { 'Collapsed' }
    if (-not $ask) { return }
    $Ui.BtnAskKeep.Content = Get-Text 'Keep'
    if ($ask.Kind -like 'preset-*') { Set-PresetAsk $ask; return }
    if ($ask.Kind -eq 'keep') { Set-KeepAsk $ask; return }
    if ($ask.Kind -eq 'delete') {
        $Ui.PlanAskText.Text = Get-DeleteText $ask
        $Ui.BtnAskDrop.Content = Get-Text 'Delete'
        return
    }
    $users = Get-ShortList (Get-StepNames $ask.Users)
    $Ui.PlanAskText.Text = Get-Text '{1} cannot be installed without {0}.' (Get-EntryName $Ui.PlanSteps[$ask.Key].Item) $users
    $Ui.BtnAskDrop.Content = Get-Text 'Also remove {0}' $users
}

function Update-BarShown {
    # Gone where it has nothing to say: beside the editor, which needs the room,
    # and on the page that stands in for a missing catalog.
    $quiet = ($Ui.Page -eq 'preset-edit' -and $Ui.LogPanel.Visibility -ne 'Visible') -or ($Toolbox.NoCatalog -and $Ui.Page -notin $PlainPages)
    $Ui.BarBox.Visibility = if ($quiet -and -not $Ui.Running) { 'Collapsed' } else { 'Visible' }
}

function Update-PlanBar {
    # Two modes: the plan, or the status of a run and of the window. The page of
    # the run says all that itself; elsewhere a button leads back to it.
    if (-not $Ui.BarBox) { return }
    $n = $Ui.Plan.Count
    $away = $Ui.Page -ne 'run'
    Update-BarShown
    $on = $n -and -not $Ui.Running -and $away
    foreach ($name in 'PlanBox', 'PlanButtons') { $Ui[$name].Visibility = if ($on) { 'Visible' } else { 'Collapsed' } }
    $Ui.StatusBox.Visibility = if ($on -or -not $away) { 'Collapsed' } else { 'Visible' }
    $Ui.BtnShowRun.Visibility = if ($Ui.Run -and $away) { 'Visible' } else { 'Collapsed' }
    $Ui.BtnShowRun.Content = if ($Ui.Running) { Get-Text 'Show progress' } else { Get-Text 'Show result' }
    $Ui.BarBox.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, $(if ($on) { 'Sel' } else { 'Card' }))
    if (-not $on) { return }
    $page = $Ui.Page -eq 'plan'
    $Ui.BtnPlanReview.Visibility = if ($page) { 'Collapsed' } else { 'Visible' }
    $Ui.BtnPlanRun.Visibility = if ($page) { 'Visible' } else { 'Collapsed' }
    if (-not $page) {
        $Ui.PlanBarTitle.Text = Get-PluralText $n 'planned change' 'planned changes'
        $Ui.PlanBarText.Text = Get-PlanCountsText
        return
    }
    $block = Get-PlanBlock
    $Ui.PlanBarTitle.Text = Get-PluralText $n 'change ready' 'changes ready'
    $Ui.PlanBarText.Text = switch ($block) {
        'conflict' { Get-Text 'Resolve the conflict in the plan check first' }
        'offline'  { Get-Text 'Waiting for an internet connection' }
        'risk'     { Get-Text 'Confirm the higher risk first' }
        default    { Get-Text 'Order: apps, tweaks, scripts' }
    }
    $Ui.BtnPlanRun.Content = Get-Text 'Run {0}' (Get-PluralText $n 'change' 'changes')
    $Ui.BtnPlanRun.IsEnabled = -not $block
    [Windows.Automation.AutomationProperties]::SetHelpText($Ui.BtnPlanRun, $Ui.PlanBarText.Text)
}

# --- run ---------------------------------------------------------------------

function Start-PlanRun {
    param([switch] $NoPoint)
    if ($Ui.Running -or -not $Ui.Plan) { return }
    # Once more: the button may be older than what is true now.
    [void](Update-PlanEnvironment -Force)
    if (Get-PlanBlock) { Update-PlanViews; return }
    $steps = @(Get-PlanOrder -Plan $Ui.Plan -Apps $Toolbox.Manifest.apps)
    if ($NoPoint) { $steps = @($steps | Where-Object { (Get-PlanKey $_) -ne 'scripts:restore-point' }) }
    if (-not $steps) { return }
    $Ui.PlanFail = $null
    $Ui.PlanNote = $null
    $Ui.PlanRun = $true
    Start-GuiPlan -Parameters @{ Plan = $steps; RestorePoint = [bool](-not $NoPoint -and (Test-PlanPoint)) }
    if (-not $Ui.Running) { $Ui.PlanRun = $false }
}

function Complete-PlanRun {
    # Called by the heartbeat after every run; restore and retry are not plans.
    if (-not $Ui.PlanRun) { return }
    $Ui.PlanRun = $false
    $Ui.SourceResult = $null   # the run may have brought winget
    if ($Sync.Started) {
        $apps = @($Ui.Plan | Where-Object { $_.Kind -in 'install', 'uninstall', 'update' } | ForEach-Object { $_.Item })
        Set-GuiPlan -Plan @()
        if ($apps) { Clear-UpdateMarkers $apps }
        return
    }
    # Nothing was changed: the plan stays and its page says why. There is no
    # result to show.
    $led = $Ui.Page -eq 'run'
    $Ui.Run = $null
    if ($led) { Show-Page 'plan' }
    if ($Sync.RestorePoint -eq 'failed') { $Ui.PlanFail = if ($Sync.RestorePointError) { [string]$Sync.RestorePointError } else { '?' } }
    else { $Ui.PlanNote = @{ Kind = 'status'; Values = [string]$Sync.Status } }
    Update-PlanViews
    if ($Ui.Page -ne 'plan') { return }
    if ($Ui.PlanFail) { $Ui.PlanScroll.ScrollToTop(); $Ui.Tabs.UpdateLayout(); [void]$Ui.BtnPointRetry.Focus() } elseif ($led) { Set-PlanFocus }
}

# --- events ------------------------------------------------------------------

function Register-PlanEvents {
    $click = [Windows.Controls.Primitives.ButtonBase]::ClickEvent
    $Ui.PlanGroups.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Request-PlanRemoval ([string]$e.OriginalSource.Tag) })
    $Ui.PlanChecks.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Invoke-PlanCheck ([string]$e.OriginalSource.Tag) })
    foreach ($name in 'BoxPoint', 'BoxRisk') {
        # Not Click: screen readers toggle a box without one.
        $change = {
            param($box)
            if ($Ui.Applying) { return }
            $Ui[$(if ($box -eq $Ui.BoxPoint) { 'PlanPoint' } else { 'PlanAgreed' })] = [bool]$box.IsChecked
            Update-PlanBar
        }
        $Ui[$name].Add_Checked($change)
        $Ui[$name].Add_Unchecked($change)
    }
    $Ui.BtnPlanApps.Add_Click({    Show-Page 'apps' })
    $Ui.BtnPlanClear.Add_Click({   Set-GuiPlan -Plan @() })
    $Ui.BtnPlanReview.Add_Click({  Show-Page 'plan'; Set-PlanFocus })
    $Ui.BtnPlanRun.Add_Click({     Start-PlanRun })
    # It takes the place of "Review plan": a double click there must not run anything.
    $Ui.BtnPlanRun.Add_PreviewMouseLeftButtonDown({ param($control, $e) if ($e.ClickCount -gt 1) { $e.Handled = $true } })
    # "Try again" is about the restore point, whatever the box says by now.
    $Ui.BtnPointRetry.Add_Click({  $Ui.PlanPoint = $true; Start-PlanRun })
    $Ui.BtnPointSkip.Add_Click({   Start-PlanRun -NoPoint })
    $Ui.BtnPointCancel.Add_Click({ $Ui.PlanFail = $null; Update-PlanViews })
    $Ui.BtnAskKeep.Add_Click({     Close-PlanAsk })
    $Ui.BtnAskDrop.Add_Click({     Close-PlanAsk -Remove })
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if ($e.Key -eq 'Escape' -and $Ui.PlanAsk) { Close-PlanAsk; $e.Handled = $true }
    })
}
