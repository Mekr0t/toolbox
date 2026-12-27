# =============================================================================
#  Toolbox :: GUI
# =============================================================================
# NOTE: WPF event handlers cannot see a function's local variables, so all UI
# state lives in these script-level containers and is only ever mutated.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

$Ui   = @{}
$Rows = @{ apps = @(); tweaks = @(); scripts = @() }

$LogBrush = @{
    info = '#C7CDD9'; ok = '#5BD68A'; warn = '#E8B04B'
    err  = '#F0736A'; step = '#4C8DFF'; dim = '#6F7787'
}

function Add-LogLine {
    param([string] $Level, [string] $Text)
    $run = New-Object Windows.Documents.Run($Text)
    $hex = $LogBrush[$Level]
    if (-not $hex) { $hex = $LogBrush['info'] }
    $run.Foreground = New-Object Windows.Media.SolidColorBrush(
        [Windows.Media.ColorConverter]::ConvertFromString($hex))
    if ($Level -eq 'step') { $run.FontWeight = 'Bold' }
    $para = $Ui.LogBox.Document.Blocks.LastBlock
    $para.Inlines.Add($run)
    $para.Inlines.Add((New-Object Windows.Documents.LineBreak))
    $Ui.LogBox.ScrollToEnd()
}

function New-ItemRow {
    <#  One catalog entry -> a CheckBox with a name line and a muted description. #>
    param([hashtable] $Item, [string] $Kind)

    $cb = New-Object Windows.Controls.CheckBox
    $cb.Tag = $Item
    $cb.IsChecked = [bool](Get-ItemProp $Item 'default' $false)

    $stack = New-Object Windows.Controls.StackPanel

    $titleRow = New-Object Windows.Controls.StackPanel
    $titleRow.Orientation = 'Horizontal'
    $title = New-Object Windows.Controls.TextBlock
    $title.Text = ('' + (Get-ItemProp $Item 'name' (Get-ItemProp $Item 'id' '?')))
    $title.FontSize = 13
    [void]$titleRow.Children.Add($title)

    # Filled in by Set-RowMarker once detection has run.
    $marker = New-Object Windows.Controls.TextBlock
    $marker.FontSize = 11
    $marker.Margin = '8,1,0,0'
    $marker.VerticalAlignment = 'Center'
    $marker.Visibility = 'Collapsed'
    $marker.Foreground = New-Object Windows.Media.SolidColorBrush(
        [Windows.Media.ColorConverter]::ConvertFromString('#5BD68A'))
    [void]$titleRow.Children.Add($marker)
    [void]$stack.Children.Add($titleRow)

    $desc = Get-ItemProp $Item 'description' ''
    if ($desc) {
        $sub = New-Object Windows.Controls.TextBlock
        $sub.Text = $desc
        $sub.FontSize = 11
        $sub.TextWrapping = 'Wrap'
        $sub.Foreground = New-Object Windows.Media.SolidColorBrush(
            [Windows.Media.ColorConverter]::ConvertFromString('#8B93A5'))
        [void]$stack.Children.Add($sub)
    }
    $cb.Content = $stack

    $tip = @(Get-ItemProp $Item 'id' ''; Get-ItemProp $Item 'link' '') | Where-Object { $_ }
    if ($tip) { $cb.ToolTip = ($tip -join '  ') }

    $cb.Add_Checked({   Update-Counts }) | Out-Null
    $cb.Add_Unchecked({ Update-Counts }) | Out-Null

    @{ Cb = $cb; Marker = $marker }
}

function Set-RowMarker {
    param($Row)
    $item = $Row.Cb.Tag
    $update = Get-ItemProp $item 'update' $null
    $colour = '#5BD68A'
    if ($update) {
        $colour = '#E8B04B'
        $Row.Marker.Text = 'installed {0}  {1}  {2}' -f $update.Current, [char]0x2192, $update.Available
    } elseif (Get-ItemProp $item 'installed' $false) {
        $version = '' + (Get-ItemProp $item 'installedVersion' '')
        $Row.Marker.Text = if ($version) { "installed $version" } else { 'installed' }
    } else {
        $Row.Marker.Visibility = 'Collapsed'
        return
    }
    $Row.Marker.Foreground = New-Object Windows.Media.SolidColorBrush(
        [Windows.Media.ColorConverter]::ConvertFromString($colour))
    $Row.Marker.Visibility = 'Visible'
}

function Sync-InstalledMarkers {
    <#  Rescans Add/Remove Programs and repaints the markers. Called once after
        the window is up (so startup stays instant) and again after every plan,
        because installing something is exactly what makes the markers stale. #>
    $summary = Update-InstalledState
    foreach ($row in $Rows['apps']) { Set-RowMarker $row }
    Update-Filter
    $summary
}

function Build-Panel {
    <#  Fills one tab: category expanders, each holding its item checkboxes. #>
    # NB: the local must not share a name with the script-level Rows table --
    # PowerShell is case-insensitive, so it would shadow it.
    param([string] $Kind, [object[]] $Items, $Panel)
    $built = @()
    $Panel.Children.Clear()
    foreach ($group in (Group-ByCategory $Items)) {
        $exp = New-Object Windows.Controls.Expander
        $exp.Header = ('{0}  ({1})' -f $group.Name, @($group.Items).Count)
        $inner = New-Object Windows.Controls.StackPanel
        $inner.Margin = '18,6,0,6'
        foreach ($item in $group.Items) {
            $row = New-ItemRow -Item $item -Kind $Kind
            [void]$inner.Children.Add($row.Cb)
            $built += @{
                Cb       = $row.Cb
                Marker   = $row.Marker
                Expander = $exp
                Haystack = (('{0} {1} {2} {3}' -f (Get-ItemProp $item 'name' ''),
                                                  (Get-ItemProp $item 'id' ''),
                                                  (Get-ItemProp $item 'description' ''),
                                                  (Get-ItemProp $item 'category' '')).ToLower())
            }
        }
        $exp.Content = $inner
        [void]$Panel.Children.Add($exp)
    }
    $Rows[$Kind] = $built
}

function Get-Checked {
    param([string] $Kind)
    @($Rows[$Kind] | Where-Object { $_.Cb.IsChecked } | ForEach-Object { $_.Cb.Tag })
}

function Clear-Checked {
    param([string] $Kind)
    foreach ($row in $Rows[$Kind]) { $row.Cb.IsChecked = $false }
}

function Update-Counts {
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $n   = @(Get-Checked $kind).Count
        $key = ($kind.Substring(0,1).ToUpper() + $kind.Substring(1) + 'Count')
        if ($Ui[$key]) { $Ui[$key].Text = if ($n) { "   $n selected" } else { '' } }
    }
}

function Update-Filter {
    $needle = ('' + $Ui.SearchBox.Text).Trim().ToLower()
    $Ui.SearchHint.Visibility = if ($needle) { 'Collapsed' } else { 'Visible' }
    $hideInstalled = [bool]($Ui.HideInstalled -and $Ui.HideInstalled.IsChecked)
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $seen = @{}
        foreach ($row in $Rows[$kind]) {
            $hit = (-not $needle) -or $row.Haystack.Contains($needle)
            if ($hit -and $hideInstalled -and $kind -eq 'apps' -and
                (Get-ItemProp $row.Cb.Tag 'installed' $false)) { $hit = $false }
            $row.Cb.Visibility = if ($hit) { 'Visible' } else { 'Collapsed' }
            if ($hit) { $seen[$row.Expander] = $true }
        }
        foreach ($row in $Rows[$kind]) {
            $row.Expander.Visibility = if ($seen[$row.Expander]) { 'Visible' } else { 'Collapsed' }
            if ($needle -and $seen[$row.Expander]) { $row.Expander.IsExpanded = $true }
        }
    }
}

# --- updates -----------------------------------------------------------------

function Set-AvailableUpdates {
    <#  $Rows = winget id -> update, from the query. #>
    param([hashtable] $Found)
    foreach ($row in $Rows['apps']) {
        $app = $row.Cb.Tag
        $id = Get-AppWingetId $app
        if ($id -and $Found[$id]) { $app['update'] = $Found[$id] } else { $app.Remove('update') }
        Set-RowMarker $row
    }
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
        if ($state.Error) { Add-LogLine 'dim' "Update check failed: $($state.Error)"; return }
        $ids = @($Rows['apps'] | ForEach-Object { Get-AppWingetId $_.Cb.Tag } | Where-Object { $_ })
        $found = ConvertFrom-WingetUpgrade -Text $state.Text -Ids $ids
        Set-AvailableUpdates $found
        Add-LogLine 'dim' "Update check: $($found.Count) catalog app(s) have an update."
        return
    }
    if ($Ui.QueryDue -and -not $Ui.Running -and -not $Sync.StoppedQueries) {
        $Ui.QueryDue = $false
        $Ui.Query = Start-UpdateQuery
    }
}

function Stop-GuiQuery {
    # A stopped query is due again, once nothing else runs.
    if (-not $Ui.Query) { return }
    Stop-UpdateQuery $Ui.Query
    $Ui.Query = $null
    $Ui.QueryDue = $true
}

function Register-QueryShutdown {
    param($Window)
    $Window.Add_Closing({ Stop-GuiQuery; $Ui.QueryDue = $false })
}

function Start-GuiPlan {
    <#  Every run of the window starts here: the query never runs beside a plan.
        -Apps are the apps the run is about, their update markers go stale. #>
    param([hashtable] $Parameters, [object[]] $Apps, [bool] $Reinstall)
    Stop-GuiQuery
    $Toolbox.Reinstall = $Reinstall
    if (-not (Start-ToolboxPlan @Parameters)) { return }
    Set-Busy $true
    if (-not $Apps) { return }
    $Ui.QueryDue = $true
    $ids = @($Apps | ForEach-Object { $_.id })
    foreach ($row in $Rows['apps']) {
        if ($ids -contains $row.Cb.Tag.id) { $row.Cb.Tag.Remove('update'); Set-RowMarker $row }
    }
}

function Start-UpdateSelection {
    $ticked = @(Get-Checked 'apps')
    if (-not $ticked) { Add-LogLine 'warn' 'Nothing selected.'; return }
    $known = @($ticked | Where-Object { $_['update'] })
    $rest = @($ticked | Where-Object { -not $_['update'] } | ForEach-Object { $_.name })
    if ($rest) { Add-LogLine 'dim' "Left out, no known update: $($rest -join ', ')" }
    if (-not $known) {
        $why = if ($Ui.Query -or $Ui.QueryDue) { ' The update check is still running.' }
        Add-LogLine 'warn' "No ticked app has a known update.$why"
        return
    }
    $plan = @($known | ForEach-Object { @{ Kind = 'update'; Item = $_ } })
    Start-GuiPlan -Parameters @{ Plan = $plan } -Apps $known
}

function Select-Updates {
    $n = 0
    foreach ($row in $Rows['apps']) {
        $row.Cb.IsChecked = [bool]$row.Cb.Tag['update']
        if ($row.Cb.IsChecked) { $n++ }
    }
    Update-Counts
    Add-LogLine 'info' "$n app(s) with an update ticked."
}

# --- own lists ---------------------------------------------------------------

function Get-ExportSelection {
    # What is ticked, or the installed catalog apps when nothing is.
    $list = @{ FromInstalled = $false }
    foreach ($kind in 'apps', 'tweaks', 'scripts') { $list[$kind] = @(Get-Checked $kind | ForEach-Object { $_.id }) }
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
    # Replaces the ticks. Installs nothing.
    param([string] $Path)
    try { $list = Read-ListFile -Path $Path -Catalog $Toolbox.Manifest }
    catch { Add-LogLine 'err' "Import failed: $($_.Exception.Message)"; return }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($row in $Rows[$kind]) { $row.Cb.IsChecked = $list[$kind] -contains $row.Cb.Tag.id }
    }
    Update-Counts
    if ($list.Unknown) { Add-LogLine 'warn' "Not in this catalog, skipped: $($list.Unknown -join ', ')" }
    Add-LogLine 'info' "List '$($list.Name)' ticked: $($list.apps.Count) apps, $($list.tweaks.Count) tweaks, $($list.scripts.Count) scripts. Nothing was installed."
}

function New-ListDialog {
    param([string] $Type)
    $dialog = New-Object "Microsoft.Win32.$Type"
    $dialog.Filter = 'Toolbox list (*.json)|*.json|All files (*.*)|*.*'
    $dialog.DefaultExt = '.json'
    $dialog
}

function Start-ListExport {
    $list = Get-ExportSelection
    if ($list.FromInstalled) {
        if (-not $list.apps.Count) { Add-LogLine 'warn' 'Nothing is ticked and no installed catalog app was found.'; return }
        $answer = [Windows.MessageBox]::Show($Ui.Window,
            "Nothing is ticked. Export the $($list.apps.Count) installed catalog apps instead?", 'Export', 'OKCancel', 'Question')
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
    param([string] $Text, [double] $Size = 12, [string] $Colour = '#E6E9EF')
    $block = New-Object Windows.Controls.TextBlock
    $block.Text = $Text
    $block.FontSize = $Size
    $block.TextWrapping = 'Wrap'
    $block.Foreground = New-Object Windows.Media.SolidColorBrush(
        [Windows.Media.ColorConverter]::ConvertFromString($Colour))
    $block
}

function New-HistoryRow {
    param([hashtable] $Operation)
    $row = New-Object Windows.Controls.ListBoxItem
    $row.Tag = $Operation.id
    $stack = New-Object Windows.Controls.StackPanel
    $row.Content = $stack

    if ($Operation.unreadable) {
        [void]$stack.Children.Add((New-Text "$($Operation.id) - unreadable" 13))
        [void]$stack.Children.Add((New-Text "The file is kept. $($Operation.reason)" 11 '#8B93A5'))
        $row.IsEnabled = $false
        return $row
    }

    $head = New-Object Windows.Controls.DockPanel
    $state = Get-RestoreState $Operation
    if ($state) {
        $marker = New-Text $state 11 $(if ($state -eq 'restored') { '#5BD68A' } else { '#E8B04B' })
        $marker.Margin = '10,2,0,0'
        [Windows.Controls.DockPanel]::SetDock($marker, 'Right')
        [void]$head.Children.Add($marker)
    }
    $title = New-Text $Operation.title 13
    $title.FontWeight = 'SemiBold'
    [void]$head.Children.Add($title)
    [void]$stack.Children.Add($head)

    $info = '{0}   |   {1}   |   {2}' -f (Get-OperationTime $Operation), (Get-OperationCounts $Operation), (Get-OperationStatus $Operation)
    [void]$stack.Children.Add((New-Text $info 11 '#8B93A5'))

    $list = New-Object Windows.Controls.StackPanel
    $list.Margin = '22,4,0,0'
    $colours = @{ ok = '#5BD68A'; failed = '#F0736A'; running = '#E8B04B' }
    $verbs = @{ install = 'Install'; uninstall = 'Uninstall'; update = 'Update'; tweak = 'Apply'; untweak = 'Undo'; script = 'Run'; revert = 'Restore' }
    foreach ($action in @($Operation.actions)) {
        $line = New-Object Windows.Controls.DockPanel
        $status = [string]$action.status
        if ($action.reason -eq 'installed') { $status = 'already installed' }
        if ($action.restored) { $status += ', restored' }
        if ($action.reboot) { $status += ', restart needed' }
        $colour = $colours[[string]$action.status]
        if (-not $colour) { $colour = '#8B93A5' }
        $tag = New-Text $status 11 $colour
        $tag.Margin = '10,1,0,0'
        [Windows.Controls.DockPanel]::SetDock($tag, 'Right')
        [void]$line.Children.Add($tag)
        $label = '{0}: {1}' -f $verbs[[string]$action.kind], (Get-ItemProp $action.item 'name' '?')
        if ($action.versionBefore -and $action.versionAfter) {
            $label += '  ({0} {1} {2})' -f $action.versionBefore, [char]0x2192, $action.versionAfter
        }
        $text = New-Text $label
        $text.FontWeight = 'Normal'
        [void]$line.Children.Add($text)
        if ($action.error) { $line.ToolTip = [string]$action.error }
        [void]$list.Children.Add($line)
    }
    $expander = New-Object Windows.Controls.Expander
    $expander.Header = 'Actions'
    $expander.IsExpanded = $false
    $expander.FontWeight = 'Normal'
    $expander.FontSize = 11
    $expander.Margin = '0,6,0,0'
    $expander.Content = $list
    [void]$stack.Children.Add($expander)
    $row
}

function Update-HistoryList {
    $selected = if ($Ui.HistoryList.SelectedItem) { $Ui.HistoryList.SelectedItem.Tag }
    $Ui.HistoryList.Items.Clear()
    $Ui.Retryable = @{}
    foreach ($operation in @(Get-OperationList)) {
        if (@(Get-RetryActions $operation).Count) { $Ui.Retryable[$operation.id] = $true }
        $row = New-HistoryRow $operation
        [void]$Ui.HistoryList.Items.Add($row)
        if ($row.IsEnabled -and $row.Tag -eq $selected) { $row.IsSelected = $true }
    }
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
    $answer = [Windows.MessageBox]::Show($Ui.Window, $summary.Text, 'Restore', $summary.Buttons,
        $(if ($summary.Count) { 'Question' } else { 'Information' }), $summary.Default)
    if (-not $summary.Count -or "$answer" -in 'Cancel', 'None') { return }
    $withApps = "$answer" -eq 'Yes'
    Start-GuiPlan -Parameters @{ Restore = @{ Id = $operation.id; Apps = $withApps } } `
        -Apps $(if ($withApps) { Get-OperationApps $operation })
}

function Set-Busy {
    param([bool] $Busy)
    $Ui.Running = $Busy
    foreach ($name in 'BtnInstall', 'BtnUninstall', 'BtnTweakApply', 'BtnTweakUndo', 'BtnRunScripts', 'BtnApplyPreset',
                      'BtnRestore', 'BtnHistoryRefresh', 'BtnUpdate', 'BtnSelectUpdates', 'BtnImport', 'BtnExport') {
        $Ui[$name].IsEnabled = -not $Busy
    }
    Update-RetryButton
    $Ui.BtnCancel.IsEnabled = $Busy
    if (-not $Busy) { $Ui.StatusText.Text = 'Ready' }
}

function Start-Selection {
    <#  Turns the checked boxes of one tab into a plan and hands it to the worker. #>
    param([string] $Kind, [string] $Action)
    $items = Get-Checked $Kind
    if (-not $items) { Add-LogLine 'warn' 'Nothing selected.'; return }
    $plan = @($items | ForEach-Object { @{ Kind = $Action; Item = $_ } })
    Start-GuiPlan -Parameters @{ Plan = $plan } -Apps $(if ($Kind -eq 'apps') { $items }) `
        -Reinstall ($Action -eq 'install' -and [bool]$Ui.Reinstall.IsChecked)
}

function Show-Toolbox {
    $Toolbox.Manifest = Get-ToolboxManifest

    $reader = New-Object System.Xml.XmlNodeReader ([xml]$Xaml)
    $window = [Windows.Markup.XamlReader]::Load($reader)
    $Ui['Window'] = $window

    foreach ($name in @(
        'SubTitle', 'PresetCombo', 'BtnApplyPreset', 'SearchBox', 'SearchHint', 'Tabs',
        'AppsPanel', 'TweaksPanel', 'ScriptsPanel',
        'BtnInstall', 'BtnUninstall', 'BtnAppsNone', 'AppsCount',
        'BtnTweakApply', 'BtnTweakUndo', 'BtnTweaksNone', 'TweaksCount',
        'BtnRunScripts', 'BtnScriptsNone', 'ScriptsCount',
        'HistoryList', 'HistoryEmpty', 'BtnRestore', 'BtnHistoryRefresh',
        'LogBox', 'BtnClearLog', 'StatusText', 'Bar', 'BtnCancel', 'BtnClose', 'HideInstalled',
        'BtnUpdate', 'BtnSelectUpdates', 'Reinstall', 'BtnImport', 'BtnExport', 'BtnRetry', 'RestartPending')) {
        $Ui[$name] = $window.FindName($name)
    }

    $Ui.LogBox.Document.Blocks.Clear()
    $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))

    $Ui.SubTitle.Text = '{0}   |   v{1}   |   {2} apps  {3} tweaks  {4} scripts' -f
        $Toolbox.BaseUrl, $Toolbox.Version,
        @($Toolbox.Manifest.apps).Count, @($Toolbox.Manifest.tweaks).Count, @($Toolbox.Manifest.scripts).Count

    Build-Panel -Kind 'apps'    -Items @($Toolbox.Manifest.apps)    -Panel $Ui.AppsPanel
    Build-Panel -Kind 'tweaks'  -Items @($Toolbox.Manifest.tweaks)  -Panel $Ui.TweaksPanel
    Build-Panel -Kind 'scripts' -Items @($Toolbox.Manifest.scripts) -Panel $Ui.ScriptsPanel

    foreach ($preset in @($Toolbox.Manifest.presets)) {
        [void]$Ui.PresetCombo.Items.Add((Get-ItemProp $preset 'name' (Get-ItemProp $preset 'id' '?')))
    }
    if ($Ui.PresetCombo.Items.Count) { $Ui.PresetCombo.SelectedIndex = 0 }

    # --- events ---------------------------------------------------------------
    $Ui.SearchBox.Add_TextChanged({ Update-Filter })
    $Ui.HideInstalled.Add_Click({ Update-Filter })
    $Ui.BtnInstall.Add_Click({      Start-Selection 'apps'    'install'   })
    $Ui.BtnUninstall.Add_Click({    Start-Selection 'apps'    'uninstall' })
    $Ui.BtnTweakApply.Add_Click({   Start-Selection 'tweaks'  'tweak'     })
    $Ui.BtnTweakUndo.Add_Click({    Start-Selection 'tweaks'  'untweak'   })
    $Ui.BtnRunScripts.Add_Click({   Start-Selection 'scripts' 'script'    })
    $Ui.BtnAppsNone.Add_Click({     Clear-Checked 'apps';    Update-Counts })
    $Ui.BtnTweaksNone.Add_Click({   Clear-Checked 'tweaks';  Update-Counts })
    $Ui.BtnScriptsNone.Add_Click({  Clear-Checked 'scripts'; Update-Counts })
    $Ui.BtnCancel.Add_Click({       Stop-ToolboxPlan })
    $Ui.BtnRestore.Add_Click({        Start-HistoryRestore })
    $Ui.BtnHistoryRefresh.Add_Click({ Update-HistoryList })
    $Ui.BtnClose.Add_Click({        $Ui.Window.Close() })
    $Ui.BtnUpdate.Add_Click({         Start-UpdateSelection })
    $Ui.BtnSelectUpdates.Add_Click({  Select-Updates })
    $Ui.BtnImport.Add_Click({         Start-ListImport })
    $Ui.BtnExport.Add_Click({         Start-ListExport })
    $Ui.BtnRetry.Add_Click({          Start-HistoryRetry })
    $Ui.HistoryList.Add_SelectionChanged({ Update-RetryButton })
    Register-QueryShutdown $window
    $Ui.BtnClearLog.Add_Click({
        $Ui.LogBox.Document.Blocks.Clear()
        $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))
    })

    $Ui.BtnApplyPreset.Add_Click({
        $wanted = '' + $Ui.PresetCombo.SelectedItem
        $preset = @($Toolbox.Manifest.presets) |
                    Where-Object { (Get-ItemProp $_ 'name' (Get-ItemProp $_ 'id' '')) -eq $wanted } |
                    Select-Object -First 1
        if (-not $preset) { return }
        foreach ($kind in 'apps', 'tweaks', 'scripts') {
            $ids = @(Get-ItemProp $preset $kind @())
            foreach ($row in $Rows[$kind]) {
                if ($ids -contains (Get-ItemProp $row.Cb.Tag 'id' '')) { $row.Cb.IsChecked = $true }
            }
        }
        Update-Counts
        Add-LogLine 'info' "Preset '$wanted' selected."
    })

    # --- UI heartbeat: drains the worker's log queue and mirrors its progress ---
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(150)
    $timer.Add_Tick({
        $line = ''
        while ($Sync.LogQueue.TryDequeue([ref]$line)) {
            $split = $line.IndexOf('|')
            Add-LogLine $line.Substring(0, $split) $line.Substring($split + 1)
        }
        if ($Ui.NeedsScan) {
            $Ui.NeedsScan = $false
            $found = Sync-InstalledMarkers
            Add-LogLine 'dim' ("Scanned {0} installed programs: {1} of {2} catalog apps already present ({3} ms)" -f
                $found.Entries, $found.Installed, $found.Total, $found.Ms)
            $Ui.RestartPending.Visibility = if (Test-RestartPending) { 'Visible' } else { 'Collapsed' }
        }
        Step-UpdateQuery

        if ($Ui.Running) {
            $Ui.Bar.Value       = $Sync.Progress
            $Ui.StatusText.Text = $Sync.Status
            if (-not $Sync.Busy) {
                Set-Busy $false
                $Ui.StatusText.Text = $Sync.Status
                if ($Sync.Shell) { $Sync.Shell.Dispose(); $Sync.Shell = $null }
                $Ui.NeedsScan = $true      # installing is what makes markers stale
                Update-HistoryList
            }
        }
    })
    $timer.Start()

    Set-Busy $false
    Update-Counts
    Update-HistoryList
    $Ui.NeedsScan = $true
    $Ui.QueryDue = $true    # starts with the first tick, after the window is up
    Add-LogLine 'step' "Toolbox v$($Toolbox.Version) ready. Catalog: $($Toolbox.BaseUrl)"
    Add-LogLine 'dim'  "Log file: $($Toolbox.LogFile)"

    try { [void]$window.ShowDialog() }
    finally { $timer.Stop(); Stop-GuiQuery; Close-UpdateQueries }
}
