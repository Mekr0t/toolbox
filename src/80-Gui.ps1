# =============================================================================
#  Toolbox :: GUI
# =============================================================================
# NOTE: WPF event handlers cannot see a function's local variables, so all UI
# state lives in these script-level containers and is only ever mutated.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

# The named elements of the window, each in $Ui under its name.
$GuiElements = 'SearchBox', 'SearchHint', 'SearchArea', 'Tabs', 'AppsTab', 'UpdatesTab', 'AppsView', 'AppsPanel', 'TweaksPanel',
    'ScriptsPanel', 'AppChips', 'ChipAll', 'ChipInstalled', 'ChipMissing', 'ChipFavourites', 'ChipPreinstalled', 'ChipSelected',
    'CategoryBox', 'BtnInstall', 'BtnUpdate', 'BtnUninstall', 'BtnUpdateAll', 'BtnAppsNone', 'AppsCount', 'BtnLists', 'AppHead',
    'AppsAll', 'SortName', 'SortVersion', 'SortAvailable', 'SortState', 'AppsEmpty', 'DetailPane', 'DetailPanel', 'ChipTweakAll',
    'ChipTweakActive', 'ChipTweakLow', 'ChipTweakAdvanced', 'ChipTweakHigh', 'BtnTweakApply', 'BtnTweakUndo',
    'BtnTweaksNone', 'TweaksCount', 'TweaksEmpty', 'BtnRunScripts', 'BtnScriptsNone', 'ScriptsCount', 'ScriptsEmpty', 'HistoryList',
    'HistoryEmpty', 'BtnRestore', 'BtnHistoryRefresh', 'LogBox', 'BtnClearLog', 'StatusText', 'Bar', 'BtnDetails',
    'LogPanel', 'BtnRetry', 'RestartPending', 'Root', 'PageArea', 'PageTitle', 'PageSub', 'NavColumn', 'NavApps', 'NavUpdates',
    'NavTweaks', 'NavScripts', 'NavHistory', 'NavSettings', 'NavAppsText', 'NavUpdatesText', 'NavUpdatesBadge', 'NavTweaksText',
    'NavScriptsText', 'NavHistoryText', 'NavSettingsText', 'FootCatalog', 'FootCatalogIcon', 'FootCatalogText', 'FootAdmin',
    'FootAdminText', 'BtnMenu', 'BtnMinimize', 'BtnMaximize', 'MaximizeGlyph', 'BtnWindowClose', 'SettingsScroll', 'SetTheme',
    'SetLanguage', 'SetStart', 'SetCompact', 'BtnCheckCatalog', 'CatalogSource', 'CatalogResult', 'BtnOpenLogs', 'LogPath',
    'AboutName', 'AboutBuilt', 'SetPoint', 'SetRisk', 'PlanNoteText', 'PlanScroll', 'FailBox', 'PlanFailTitle', 'PlanFailDetail',
    'BtnPointRetry', 'BtnPointSkip', 'BtnPointCancel', 'PlanSide', 'PlanChecks', 'BoxPoint', 'BoxPointText', 'RiskArea',
    'BoxRisk', 'BoxRiskText', 'PlanGroups', 'PlanEmpty', 'BtnPlanPreset', 'BtnPlanApps', 'AskBox', 'PlanAskText', 'BtnAskKeep',
    'BtnAskDrop', 'BarBox', 'PlanButtons', 'BtnPlanClear', 'BtnPlanReview', 'BtnPlanRun', 'StatusBox', 'PlanBox', 'PlanBarTitle',
    'PlanBarText', 'BtnStop', 'BtnShowRun', 'RunBar', 'RunScroll', 'RunWait', 'RunCard', 'RunListBox', 'RunList', 'CloseBox',
    'CloseText', 'BtnKeepRunning', 'BtnStopClose'

$Ui   = @{}
$Rows = @{ apps = @(); tweaks = @(); scripts = @() }

# Log level -> colour of the theme.
$LogColour = @{ info = 'Fg'; ok = 'Ok'; warn = 'Amber'; err = 'Red'; step = 'Acc'; dim = 'Muted' }

function Add-LogLine {
    param([string] $Level, [string] $Text)
    $run = New-Object Windows.Documents.Run($Text)
    $key = $LogColour[$Level]
    if (-not $key) { $key = 'Fg' }
    Set-ColourKey $run $key
    if ($Level -eq 'step') { $run.FontWeight = 'Bold' }
    $para = $Ui.LogBox.Document.Blocks.LastBlock
    $para.Inlines.Add($run)
    $para.Inlines.Add((New-Object Windows.Documents.LineBreak))
    $Ui.LogBox.ScrollToEnd()
}

function Sync-InstalledMarkers {
    <#  Rescans Add/Remove Programs and repaints the markers. Called once after
        the window is up (so startup stays instant) and again after every plan,
        because installing something is exactly what makes the markers stale. #>
    $summary = Update-InstalledState
    Set-RowIcons -Changed
    Reset-FailedIcons
    Update-AppList
    Update-PageHeader
    $summary
}

# --- updates -----------------------------------------------------------------

function Set-AvailableUpdates {
    <#  $Found = winget id -> update, from the query. #>
    param([hashtable] $Found)
    foreach ($row in $Rows['apps']) {
        $app = $row.Cb.Tag
        $id = Get-AppWingetId $app
        if ($id -and $Found[$id]) { $app['update'] = $Found[$id] } else { $app.Remove('update') }
    }
    Update-AppList
}

function Step-UpdateQuery {
    <#  Called by the heartbeat: starts a query that is due, takes the result
        of a finished one. Never waits. #>
    if ($Sync.StoppedQueries) { Clear-StoppedQueries }
    if ($Ui.Query) {
        if (-not $Ui.Query.Handle.IsCompleted) { return }
        $state = $Ui.Query.State
        $Ui.Query.Shell.Dispose()
        $Ui.Query = $null
        $Ui.UpdateFailed = [bool]$state.Error
        if ($state.Error) { Add-LogLine 'dim' "Update check failed: $($state.Error)"; Update-EmptyTexts; return }
        $ids = @($Rows['apps'] | ForEach-Object { Get-AppWingetId $_.Cb.Tag } | Where-Object { $_ })
        $found = ConvertFrom-WingetUpgrade -Text $state.Text -Ids $ids
        Set-AvailableUpdates $found
        Sync-GuiPlan -Updates
        Add-LogLine 'dim' "Update check: $($found.Count) catalog app(s) have an update."
        return
    }
    if ($Ui.QueryDue -and -not $Ui.Running -and -not $Sync.StoppedQueries) {
        $Ui.QueryDue = $false
        $Ui.Query = Start-UpdateQuery
        Update-EmptyTexts
    }
}

function Stop-GuiQuery {
    # Everything asked in the background. A stopped query is due again, once
    # nothing else runs.
    Stop-VersionQuery
    Stop-TweakQuery
    if (-not $Ui.Query) { return }
    Stop-UpdateQuery $Ui.Query
    $Ui.Query = $null
    $Ui.QueryDue = $true
}

function Register-QueryShutdown {
    param($Window)
    # A close that waits for the end of a run stops nothing yet.
    $Window.Add_Closing({ param($control, $e) if ($e.Cancel) { return }; Stop-GuiQuery; $Ui.QueryDue = $false; $Ui.TweaksDue = $false; $Ui.DetailId = $null })
}

function Start-GuiPlan {
    <#  Every run of the window starts here: the queries never run beside a plan.
        -Apps are the apps the run is about, their update markers go stale. #>
    param([hashtable] $Parameters, [object[]] $Apps)
    Stop-GuiQuery
    $Toolbox.Reinstall = $false   # a step says so itself
    if (-not (Start-ToolboxPlan @Parameters)) { return }
    Set-Busy $true
    Open-RunPage $(if ($Parameters.ContainsKey('Retry')) { 'retry' } elseif ($Parameters.ContainsKey('Restore')) { 'restore' } else { 'plan' })
    # What the run changes is read again once it is over.
    $changed = @($Parameters.Plan | Where-Object { $_.Kind -in 'tweak', 'untweak' } | ForEach-Object { [string]$_.Item.id })
    $all = $Parameters.ContainsKey('Restore') -or $Parameters.ContainsKey('Retry')
    if ($changed -or $all) {
        $Ui.TweaksDue = $true
        if ($Ui.TweakStates) {
            if ($all) { $Ui.TweakStates = @{} } else { foreach ($id in $changed) { $Ui.TweakStates.Remove($id) } }
            Update-TweakList
        }
    }
    if ($Apps) { Clear-UpdateMarkers $Apps }
}

function Clear-UpdateMarkers {
    # A run touched these apps: winget is asked about their updates again.
    param([object[]] $Apps)
    $Ui.QueryDue = $true
    $ids = @($Apps | ForEach-Object { $_.id })
    foreach ($row in $Rows['apps']) {
        if ($ids -contains $row.Id) { $row.Cb.Tag.Remove('update') }
    }
    Update-AppList
}

# --- own lists ---------------------------------------------------------------

function Get-ExportSelection {
    # What is ticked. Nothing is: what the plan installs, applies and runs. Not
    # even that: the installed catalog apps.
    $list = @{ FromInstalled = $false }
    foreach ($kind in 'apps', 'tweaks', 'scripts') { $list[$kind] = @(Get-Checked $kind | ForEach-Object { $_.id }) }
    if (-not ($list.apps.Count + $list.tweaks.Count + $list.scripts.Count)) {
        foreach ($entry in @(@('apps', 'install'), @('tweaks', 'tweak'), @('scripts', 'script'))) {
            $list[$entry[0]] = @($Ui.Plan | Where-Object { $_ -and $_.Kind -eq $entry[1] } | ForEach-Object { $_.Item.id })
        }
    }
    if (-not ($list.apps.Count + $list.tweaks.Count + $list.scripts.Count)) {
        $list.apps = @(Get-ExportableApps $Toolbox.Manifest.apps)
        $list.FromInstalled = $true
    }
    $list
}

function Export-Selection {
    param([string] $Path, [hashtable] $List)
    try {
        Write-ListFile -Path $Path -Name ([IO.Path]::GetFileNameWithoutExtension($Path)) `
            -Apps $List.apps -Tweaks $List.tweaks -Scripts $List.scripts
        Add-LogLine 'ok' "Saved $($List.apps.Count) apps, $($List.tweaks.Count) tweaks, $($List.scripts.Count) scripts to $Path"
    } catch { Add-LogLine 'err' "Export failed: $($_.Exception.Message)" }
}

function Import-Selection {
    # Adds the entries of a list to the plan. Runs nothing.
    param([string] $Path)
    try { $list = Read-ListFile -Path $Path -Catalog $Toolbox.Manifest }
    catch { Add-LogLine 'err' "Import failed: $($_.Exception.Message)"; return }
    if ($list.Unknown) { Add-LogLine 'warn' "Not in this catalog, skipped: $($list.Unknown -join ', ')" }
    $name = if ($list.Name) { $list.Name } else { [IO.Path]::GetFileNameWithoutExtension($Path) }
    Add-ListToPlan -List $list -Name $name -Shown $name -Unknown $list.Unknown.Count
}

function New-ListDialog {
    param([string] $Type)
    $dialog = New-Object "Microsoft.Win32.$Type"
    $dialog.Filter = '{0} (*.json)|*.json|{1} (*.*)|*.*' -f (Get-Text 'Toolbox list'), (Get-Text 'All files')
    $dialog.DefaultExt = '.json'
    $dialog
}

function Start-ListExport {
    $list = Get-ExportSelection
    if ($list.FromInstalled) {
        if (-not $list.apps.Count) { Add-LogLine 'warn' 'Nothing is ticked and no installed catalog app was found.'; return }
        $answer = [Windows.MessageBox]::Show($Ui.Window,
            (Get-Text 'Nothing is ticked. Export the {0} installed catalog apps instead?' $list.apps.Count),
            (Get-Text 'Export'), 'OKCancel', 'Question')
        if ("$answer" -ne 'OK') { return }
    }
    $dialog = New-ListDialog 'SaveFileDialog'
    $dialog.FileName = 'toolbox-list.json'
    if ($dialog.ShowDialog($Ui.Window)) { Export-Selection -Path $dialog.FileName -List $list }
}

function Start-ListImport {
    $dialog = New-ListDialog 'OpenFileDialog'
    if ($dialog.ShowDialog($Ui.Window)) { Import-Selection $dialog.FileName }
}

# --- history tab -------------------------------------------------------------

function New-Text {
    param([string] $Text, [double] $Size = 14, [string] $Colour = 'Fg')
    $block = New-Object Windows.Controls.TextBlock
    $block.Text = $Text
    $block.FontSize = $Size
    $block.TextWrapping = 'Wrap'
    Set-ColourKey $block $Colour
    $block
}

function Get-KindVerb {
    param([string] $Kind)
    switch ($Kind) {
        'install'   { Get-Text 'Install' }
        'reinstall' { Get-Text 'Reinstall' }
        'uninstall' { Get-Text 'Uninstall' }
        'update'    { Get-Text 'Update' }
        'tweak'     { Get-Text 'Apply' }
        'untweak'   { Get-Text 'Undo' }
        'script'    { Get-Text 'Run' }
        'revert'    { Get-Text 'Restore' }
    }
}

function Get-StatusWord {
    param([string] $Status)
    switch ($Status) {
        'ok'          { Get-Text 'ok' }
        'done'        { Get-Text 'Done' }          # one key, not two that differ in case
        'failed'      { Get-Text 'failed' }
        'running'     { Get-Text 'running' }
        'pending'     { Get-Text 'pending' }
        'skipped'     { Get-Text 'skipped' }
        'cancelled'   { Get-Text 'Cancelled' }
        'interrupted' { Get-Text 'interrupted' }
        default       { $Status }
    }
}

function Get-CountText {
    param([int] $Count, [string] $Noun)
    switch ($Noun) {
        'app'    { Get-PluralText $Count 'app' 'apps' }
        'tweak'  { Get-PluralText $Count 'tweak' 'tweaks' }
        'script' { Get-PluralText $Count 'script' 'scripts' }
    }
}

function Get-OperationCountsText {
    param([hashtable] $Operation)
    $parts = foreach ($part in (Get-OperationCounts $Operation) -split ', ') {
        if ($part -match '^(\d+) (app|tweak|script)s?$') { Get-CountText ([int]$Matches[1]) $Matches[2] }
    }
    $parts -join ', '
}

function Get-OperationTitleText {
    # The file keeps English. A title made by Get-PlanTitle is translated here,
    # any other one, such as a preset name, is shown as it is.
    param([string] $Title)
    if ($Title -match '^(Restore|Retry): (.+)$') {
        $rest = $Matches[2]
        if ($Matches[1] -eq 'Restore') { return Get-Text 'Restore: {0}' (Get-OperationTitleText $rest) }
        return Get-Text 'Retry: {0}' (Get-OperationTitleText $rest)
    }
    $kinds = @{ Install = 'install'; Uninstall = 'uninstall'; Update = 'update'; Apply = 'tweak'; Undo = 'untweak'; Run = 'script'; Restore = 'revert' }
    $pattern = '^(Install|Uninstall|Update|Apply|Undo|Run|Restore) (\d+) (app|tweak|script)s?$'
    $pieces = $Title -split ', '
    if (@($pieces | Where-Object { $_ -notmatch $pattern }).Count) { return $Title }
    $parts = @(foreach ($part in $pieces) {
        [void]($part -match $pattern)
        $kind = $kinds[$Matches[1]]
        $count = [int]$Matches[2]
        Get-Text '{0}: {1}' (Get-KindVerb $kind) (Get-CountText $count $Matches[3])
    })
    $parts -join ', '
}

function Get-ActionName {
    # The history keeps the English name; the catalog has the translation.
    param([hashtable] $Action)
    $section = switch ($Action.kind) { { $_ -in 'install', 'uninstall', 'update' } { 'apps' } 'script' { 'scripts' } default { 'tweaks' } }
    $id = [string](Get-ItemProp $Action.item 'id' '')
    $entry = if ($id -and $Toolbox.Manifest) { @($Toolbox.Manifest[$section]) | Where-Object { $_.id -eq $id } | Select-Object -First 1 }
    if ($entry -and $TextState.Language -ne 'en') { return Get-ItemText $entry 'name' }
    [string](Get-ItemProp $Action.item 'name' '?')
}

function New-HistoryRow {
    param([hashtable] $Operation)
    $row = New-Object Windows.Controls.ListBoxItem
    $row.Tag = $Operation.id
    $stack = New-Object Windows.Controls.StackPanel
    $row.Content = $stack

    if ($Operation.unreadable) {
        [void]$stack.Children.Add((New-Text (Get-Text '{0} - unreadable' $Operation.id)))
        [void]$stack.Children.Add((New-Text (Get-Text 'The file is kept. {0}' $Operation.reason) 12 'Muted'))
        $row.IsEnabled = $false
        return $row
    }

    $head = New-Object Windows.Controls.DockPanel
    $state = Get-RestoreState $Operation
    if ($state) {
        $word = if ($state -eq 'restored') { Get-Text 'restored' } else { Get-Text 'partly restored' }
        $marker = New-Text $word 12 $(if ($state -eq 'restored') { 'Ok' } else { 'Amber' })
        $marker.Margin = '10,2,0,0'
        [Windows.Controls.DockPanel]::SetDock($marker, 'Right')
        [void]$head.Children.Add($marker)
    }
    $title = New-Text (Get-OperationTitleText $Operation.title)
    $title.FontWeight = 'SemiBold'
    [void]$head.Children.Add($title)
    [void]$stack.Children.Add($head)

    $info = '{0}   |   {1}   |   {2}' -f (Get-OperationTime $Operation), (Get-OperationCountsText $Operation),
        (Get-StatusWord (Get-OperationStatus $Operation))
    [void]$stack.Children.Add((New-Text $info 13 'Muted'))

    $list = New-Object Windows.Controls.StackPanel
    $list.Margin = '18,4,0,0'
    $colours = @{ ok = 'Ok'; failed = 'Red'; running = 'Amber' }
    foreach ($action in @($Operation.actions)) {
        $line = New-Object Windows.Controls.DockPanel
        $line.Background = [Windows.Media.Brushes]::Transparent
        $words = @(if ($action.reason -eq 'installed') { Get-Text 'already installed' } else { Get-StatusWord ([string]$action.status) })
        if ($action.restored) { $words += Get-Text 'restored' }
        if ($action.reboot) { $words += Get-Text 'restart needed' }
        $colour = $colours[[string]$action.status]
        if (-not $colour) { $colour = 'Muted' }
        $tag = New-Text ($words -join ', ') 12 $colour
        $tag.Margin = '10,1,0,0'
        [Windows.Controls.DockPanel]::SetDock($tag, 'Right')
        [void]$line.Children.Add($tag)
        $label = '{0}: {1}' -f (Get-KindVerb ([string]$action.kind)), (Get-ActionName $action)
        if ($action.versionBefore -and $action.versionAfter) {
            $label += '  ({0} {1} {2})' -f $action.versionBefore, [char]0x2192, $action.versionAfter
        }
        $text = New-Text $label 13
        [void]$line.Children.Add($text)
        if ($action.error) { $line.ToolTip = [string]$action.error }
        [void]$list.Children.Add($line)
    }
    $expander = New-Object Windows.Controls.Expander
    $expander.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'PlainExpander')
    $expander.Header = Get-Text 'Actions'
    $expander.IsExpanded = $false
    $expander.FontSize = 12
    $expander.Margin = '0,6,0,0'
    $expander.Content = $list
    [void]$stack.Children.Add($expander)
    $row
}

function Update-HistoryList {
    $selected = if ($Ui.HistoryList.SelectedItem) { $Ui.HistoryList.SelectedItem.Tag }
    $open = @{}
    foreach ($row in $Ui.HistoryList.Items) {
        if (@($row.Content.Children).Count -gt 2 -and $row.Content.Children[2].IsExpanded) { $open[[string]$row.Tag] = $true }
    }
    $scroll = if ($Ui.HistoryList.Template) { $Ui.HistoryList.Template.FindName('Scroll', $Ui.HistoryList) }
    $offset = if ($scroll) { $scroll.VerticalOffset }
    $Ui.HistoryList.Items.Clear()
    $Ui.Retryable = @{}
    foreach ($operation in @(Get-OperationList)) {
        if (@(Get-RetryActions $operation).Count) { $Ui.Retryable[$operation.id] = $true }
        $row = New-HistoryRow $operation
        [void]$Ui.HistoryList.Items.Add($row)
        if ($row.IsEnabled -and $row.Tag -eq $selected) { $row.IsSelected = $true }
        if ($open[[string]$row.Tag]) { $row.Content.Children[2].IsExpanded = $true }
    }
    if ($offset) { $scroll.ScrollToVerticalOffset($offset) }
    $Ui.HistoryEmpty.Visibility = if ($Ui.HistoryList.Items.Count) { 'Collapsed' } else { 'Visible' }
    Update-RetryButton
}

function Update-RetryButton {
    if (-not $Ui.BtnRetry) { return }
    $row = $Ui.HistoryList.SelectedItem
    $Ui.BtnRetry.IsEnabled = [bool](-not $Ui.Running -and $row -and $Ui.Retryable[[string]$row.Tag])
}

function Start-HistoryRetry {
    $row = $Ui.HistoryList.SelectedItem
    if (-not $row -or -not $Ui.Retryable[[string]$row.Tag]) { Add-LogLine 'warn' 'Select an operation with something to retry.'; return }
    try { $operation = Read-Operation $row.Tag }
    catch { Add-LogLine 'err' "Cannot read $($row.Tag): $($_.Exception.Message)"; return }
    Start-GuiPlan -Parameters @{ Retry = @{ Id = $operation.id } } -Apps (Get-OperationApps $operation)
}

function Get-OperationApps {
    param([hashtable] $Operation)
    @($Operation.actions | Where-Object { $_.kind -in 'install', 'uninstall', 'update' } | ForEach-Object { $_.item })
}

function Start-HistoryRestore {
    $row = $Ui.HistoryList.SelectedItem
    if (-not $row -or -not $row.IsEnabled) { Add-LogLine 'warn' 'Select an operation first.'; return }
    try { $operation = Read-Operation $row.Tag }
    catch { Add-LogLine 'err' "Cannot read $($row.Tag): $($_.Exception.Message)"; return }

    $summary = Get-RestoreSummary $operation
    $answer = [Windows.MessageBox]::Show($Ui.Window, $summary.Text, (Get-Text 'Restore'), $summary.Buttons,
        $(if ($summary.Count) { 'Question' } else { 'Information' }), $summary.Default)
    if (-not $summary.Count -or "$answer" -in 'Cancel', 'None') { return }
    $withApps = "$answer" -eq 'Yes'
    Start-GuiPlan -Parameters @{ Restore = @{ Id = $operation.id; Apps = $withApps } } `
        -Apps $(if ($withApps) { Get-OperationApps $operation })
}

function Set-Busy {
    param([bool] $Busy)
    $Ui.Running = $Busy
    foreach ($name in 'BtnInstall', 'BtnUninstall', 'BtnUpdate', 'BtnUpdateAll', 'BtnTweakApply', 'BtnTweakUndo',
                      'BtnRunScripts', 'BtnLists', 'BtnRestore', 'BtnHistoryRefresh', 'BtnPlanPreset') {
        $Ui[$name].IsEnabled = -not $Busy
    }
    Update-PlanViews
    Update-RetryButton
    if (-not $Busy) { Set-StatusBar '' }
}

function Set-StatusBar {
    # Keeps the English report, so that a change of language can show it again.
    param([string] $Status)
    $new = $Status -cne $Ui.Status
    $Ui.Status = $Status
    $Ui.StatusText.Text = Convert-StatusText $Status
    # The page of the run speaks for itself.
    if ($new -and $Ui.Running -and $Ui.Page -ne 'run') { Send-LiveText $Ui.StatusText }
}

function New-ToolboxWindow {
    <#  The window with its lists and handlers, ready to be shown. Needs the
        manifest and the settings. #>
    $reader = New-Object System.Xml.XmlNodeReader ([xml]$Xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)
    $Ui.Clear()
    $Ui['Window'] = $window
    foreach ($name in $GuiElements) {
        $Ui[$name] = $window.FindName($name)
        # x:Uid marks texts that are not translated and would become the id instead.
        if ($Ui[$name] -is [Windows.UIElement]) { [Windows.Automation.AutomationProperties]::SetAutomationId($Ui[$name], $name) }
    }
    # While only the fixed English texts exist.
    $Ui.Texts = @(Find-WindowTexts $window)
    $Ui.Applying = $true
    Set-TextLanguage $Settings['language']
    Set-WindowTheme $Settings['theme']
    Set-WindowTexts
    $window.Icon = New-WindowIcon (Resolve-Theme $Settings['theme'])

    $Ui.LogBox.Document.Blocks.Clear()
    $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))

    Build-Panel -Kind 'apps'    -Items @($Toolbox.Manifest.apps)    -Panel $Ui.AppsPanel
    Build-Panel -Kind 'tweaks'  -Items @($Toolbox.Manifest.tweaks)  -Panel $Ui.TweaksPanel
    Build-Panel -Kind 'scripts' -Items @($Toolbox.Manifest.scripts) -Panel $Ui.ScriptsPanel
    $Ui.SortBy = 'name'
    $Ui.SortDown = $false
    $Ui.AppFilter = 'all'
    $Ui.TweakFilter = 'all'
    $Ui.Versions = @{}
    $Ui.Page = 'apps'
    $Ui.Narrow = $false
    $Ui.AppLayout = 'full'
    $Ui.Plan = @()
    $Ui.PlanSteps = @{}
    Update-CategoryList
    Update-SortHeaders

    Register-ListEvents
    Register-PlanEvents      # its Esc comes before that of the detail panel
    Register-DetailEvents
    Register-RunEvents       # its question comes before the window saves its size and closes
    Register-GuiEvents
    Register-FrameEvents
    Register-SettingsEvents
    Set-WindowPlacement
    Sync-SettingControls
    Update-WindowState
    Update-CatalogStatus
    Update-Filter
    Set-StatusBar ''
    Show-Page $Settings['start']
    $Ui.Applying = $false
    $window
}

function Clear-Log {
    $Ui.LogBox.Document.Blocks.Clear()
    $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))
}

function Register-GuiEvents {
    $Ui.BtnRestore.Add_Click({        Start-HistoryRestore })
    $Ui.BtnHistoryRefresh.Add_Click({ Update-HistoryList })
    $Ui.BtnRetry.Add_Click({          Start-HistoryRetry })
    $Ui.HistoryList.Add_SelectionChanged({ Update-RetryButton })
    $Ui.BtnClearLog.Add_Click({       Clear-Log })
}

function Show-Toolbox {
    $Toolbox.Manifest = Get-ToolboxManifest
    Read-Settings

    Set-TaskbarIdentity
    $window = New-ToolboxWindow
    Register-QueryShutdown $window

    # --- UI heartbeat: drains the worker's log queue and mirrors its progress ---
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({
        if ($Ui.NeedsIcons) { $Ui.NeedsIcons = $false; Set-RowIcons }
        $line = ''
        while ($Sync.LogQueue.TryDequeue([ref]$line)) {
            $split = $line.IndexOf('|')
            Add-LogLine $line.Substring(0, $split) $line.Substring($split + 1)
        }
        if ($Ui.NeedsScan) {
            $Ui.NeedsScan = $false
            $found = Sync-InstalledMarkers
            Sync-GuiPlan
            # The taskbar asks for the icon while the window is still busy starting,
            # and again when a tweak has restarted Explorer. Offer it once more.
            $Ui.Window.Icon = New-WindowIcon (Resolve-Theme $Settings['theme'])
            Add-LogLine 'dim' ("Scanned {0} installed programs: {1} of {2} catalog apps already present ({3} ms)" -f
                $found.Entries, $found.Installed, $found.Total, $found.Ms)
            $Ui.RestartPending.Visibility = if (Test-RestartPending) { 'Visible' } else { 'Collapsed' }
        }
        Step-UpdateQuery
        Step-TweakQuery
        Step-VersionQuery
        Step-CatalogCheck
        Step-LocalIcons
        Step-PlanCheck

        if ($Ui.Running) { Step-Run }
    })
    $timer.Start()

    Set-Busy $false
    Update-HistoryList
    $Ui.NeedsIcons = $true
    $Ui.NeedsScan = $true
    $Ui.QueryDue = $true    # starts with the first tick, after the window is up
    $Ui.TweaksDue = $true
    Update-EmptyTexts       # "looking", not "up to date", until the first tick
    Add-LogLine 'step' "Toolbox v$($Toolbox.Version) ready. Catalog: $($Toolbox.BaseUrl)"
    Add-LogLine 'dim'  "Log file: $($Toolbox.LogFile)"

    try { [void]$window.ShowDialog() }
    finally { $timer.Stop(); Stop-GuiQuery; Close-UpdateQueries; Stop-CatalogCheck; Stop-SourceCheck }
}
