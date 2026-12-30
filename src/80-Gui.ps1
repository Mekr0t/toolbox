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
    'HistoryEmpty', 'HistoryScroll', 'HistoryCard', 'HistoryNote', 'BtnHistoryOlder', 'BtnHistoryPresets', 'LogBox', 'BtnClearLog', 'StatusText', 'Bar', 'BtnDetails',
    'LogPanel', 'RestartPending', 'Root', 'PageArea', 'PageTitle', 'PageSub', 'NavColumn', 'NavApps', 'NavUpdates',
    'NavTweaks', 'NavScripts', 'NavHistory', 'NavSettings', 'NavAppsText', 'NavUpdatesText', 'NavUpdatesBadge', 'NavTweaksText',
    'NavScriptsText', 'NavHistoryText', 'NavSettingsText', 'FootCatalog', 'FootCatalogIcon', 'FootCatalogText', 'FootAdmin',
    'FootAdminText', 'BtnMenu', 'BtnMinimize', 'BtnMaximize', 'MaximizeGlyph', 'BtnWindowClose', 'SettingsScroll', 'SetTheme',
    'SetLanguage', 'SetStart', 'SetCompact', 'BtnCheckCatalog', 'CatalogSource', 'CatalogResult', 'BtnOpenLogs', 'LogPath',
    'AboutName', 'AboutBuilt', 'SetPoint', 'SetRisk', 'PlanNoteText', 'PlanScroll', 'FailBox', 'PlanFailTitle', 'PlanFailDetail',
    'BtnPointRetry', 'BtnPointSkip', 'BtnPointCancel', 'PlanSide', 'PlanChecks', 'BoxPoint', 'BoxPointText', 'RiskArea',
    'BoxRisk', 'BoxRiskText', 'PlanGroups', 'PlanEmpty', 'BtnPlanPreset', 'BtnPlanApps', 'AskBox', 'PlanAskText', 'BtnAskKeep',
    'BtnAskDrop', 'BarBox', 'PlanButtons', 'BtnPlanClear', 'BtnPlanReview', 'BtnPlanRun', 'StatusBox', 'PlanBox', 'PlanBarTitle',
    'PlanBarText', 'BtnStop', 'BtnShowRun', 'RunBar', 'RunScroll', 'RunWait', 'RunCard', 'RunListBox', 'RunList', 'CloseBox',
    'CloseText', 'BtnKeepRunning', 'BtnStopClose',
    'NavBackups', 'NavBackupsText', 'BackupHead', 'BtnAddPoint', 'BtnAddDrivers', 'BtnAddList', 'BackupScroll',
    'BackupErrorBox', 'BackupErrorText', 'BackupTweaks', 'BtnBackupOlder', 'BtnSystemRestore', 'BackupPoints', 'BackupFiles',
    'BackupPane', 'BackupPanel', 'BtnBackupRestore'

$GuiElements += 'NavPresets', 'NavPresetsText', 'PresetHead', 'BtnPresetImport', 'BtnPresetPc', 'BtnPresetNew', 'PresetScroll', 'PresetGrid',
    'PresetErrorBox', 'PresetErrorText', 'PresetEmpty', 'PresetPane', 'PresetPanel', 'PresetAddNote', 'BtnPresetAdd', 'PresetMore',
    'EditName', 'EditNameHint', 'EditNameNote', 'EditTabApps', 'EditTabTweaks', 'EditTabScripts', 'EditFilter', 'EditFilterHint',
    'EditScroll', 'EditRows', 'EditNone', 'EditSum', 'EditReason', 'BtnEditSave', 'BtnEditCancel', 'EditChosen'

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
    # Installed since the last update check, which could not see it.
    if ($Ui.UpdatesKnown -and -not $Ui.UpdateFailed -and @($Rows['apps'] | ForEach-Object { $_.Cb.Tag } | Where-Object {
            $_['installed'] -and -not $_['update'] -and -not $_['updateChecked'] -and (Get-AppWingetId $_) }).Count) { $Ui.QueryDue = $true }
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
    $Ui.UpdatesKnown = $true
    foreach ($row in $Rows['apps']) {
        $app = $row.Cb.Tag
        $id = Get-AppWingetId $app
        if ($id -and $Found[$id]) { $app['update'] = $Found[$id] } else { $app.Remove('update') }
        # "Up to date" only for what winget could see: not an app that was absent.
        if ($id -and $false -ne $app['installed']) { $app['updateChecked'] = $true } else { $app.Remove('updateChecked') }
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
        if ($state.Error) {
            Add-LogLine 'dim' "Update check failed: $($state.Error)"
            # What was found stays; nothing else counts as checked any more.
            foreach ($row in $Rows['apps']) { $row.Cb.Tag.Remove('updateChecked') }
            Update-AppList
            return
        }
        $ids = @($Rows['apps'] | ForEach-Object { Get-AppWingetId $_.Cb.Tag } | Where-Object { $_ })
        $found = ConvertFrom-WingetUpgrade -Text $state.Text -Ids $ids
        Set-AvailableUpdates $found
        Sync-GuiPlan -Updates
        Add-LogLine 'dim' "Update check: $($found.Count) catalog app(s) have an update."
        return
    }
    if ($Ui.QueryDue -and -not $Ui.Running -and -not $Sync.StoppedQueries -and (Test-Online)) {
        $Ui.QueryDue = $false
        $Ui.Query = Start-UpdateQuery
        Update-AppList
    }
}

function Stop-GuiQuery {
    # Everything asked in the background. A stopped query is due again, once
    # nothing else runs.
    Stop-VersionQuery
    Stop-TweakQuery
    Stop-RecordQuery
    Stop-FileQuery
    Stop-PcQuery
    Stop-HistoryKeep
    if (-not $Ui.Query) { return }
    Stop-UpdateQuery $Ui.Query
    $Ui.Query = $null
    $Ui.QueryDue = $true
}

function Register-QueryShutdown {
    param($Window)
    # A close that waits for the end of a run stops nothing yet.
    $Window.Add_Closing({ param($control, $e) if ($e.Cancel) { return }; Stop-GuiQuery; $Ui.QueryDue = $false; $Ui.TweaksDue = $false; $Ui.RecordsDue = $Ui.FilesDue = $Ui.PcDue = $Ui.KeepDue = $false; $Ui.DetailId = $null })
}

function Start-GuiPlan {
    <#  Every run of the window starts here: the queries never run beside a plan.
        -Apps are the apps the run is about, their update markers go stale. #>
    param([hashtable] $Parameters, [object[]] $Apps)
    # Every step would count as gone from the catalog.
    if ($Toolbox.NoCatalog -and $Parameters.ContainsKey('Retry')) { Add-LogLine 'warn' 'A retry needs the catalog.'; return }
    Stop-GuiQuery
    $Toolbox.Reinstall = $false   # a step says so itself
    if (-not (Start-ToolboxPlan @Parameters -Options (Get-RunOptions))) { return }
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
        if ($ids -contains $row.Id) { $row.Cb.Tag.Remove('update'); $row.Cb.Tag.Remove('updateChecked') }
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
        $unsure = @(Get-UnexportableApps $Toolbox.Manifest.apps)
        if ($unsure) { Add-LogLine 'warn' "Left out of the export, it is not known whether they are installed: $($unsure -join ', ')" }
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

# --- shared by the pages -----------------------------------------------------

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

function Set-Busy {
    param([bool] $Busy)
    $Ui.Running = $Busy
    foreach ($name in 'BtnInstall', 'BtnUninstall', 'BtnUpdate', 'BtnUpdateAll', 'BtnTweakApply', 'BtnTweakUndo',
                      'BtnRunScripts', 'BtnLists') {
        $Ui[$name].IsEnabled = -not $Busy
    }
    Update-PlanViews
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

function Build-CatalogPanels {
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        Build-Panel -Kind $kind -Items @($Toolbox.Manifest[$kind]) -Panel $Ui[$kind.Substring(0, 1).ToUpper() + $kind.Substring(1) + 'Panel']
    }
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
    if ($Toolbox.NoCatalog) { $Ui.CheckResult = @{ Error = $Toolbox.NoCatalog } }

    $Ui.LogBox.Document.Blocks.Clear()
    $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))

    Build-CatalogPanels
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
    Reset-Records
    Update-CategoryList
    Update-SortHeaders

    Register-SearchEvents    # it is on top of everything, so its keys come first
    Register-ListEvents
    Register-PlanEvents      # its Esc comes before that of the detail panel
    Register-DetailEvents
    Register-RunEvents       # its question comes before the window saves its size and closes
    Register-HistoryEvents
    Register-BackupEvents
    Register-PresetEvents
    Register-OverviewEvents
    Register-GuiEvents
    Register-FrameEvents
    Register-SettingsEvents
    Register-RunSettingEvents
    Register-OfflineEvents
    Set-WindowPlacement
    Sync-SettingControls
    Update-WindowState
    Update-CatalogStatus
    Update-Filter
    Set-StatusBar ''
    Show-Page $(if ($Toolbox.NoCatalog) { 'home' } else { $Settings['start'] })
    $Ui.Applying = $false
    $window
}

function Clear-Log {
    $Ui.LogBox.Document.Blocks.Clear()
    $Ui.LogBox.Document.Blocks.Add((New-Object Windows.Documents.Paragraph))
}

function Register-GuiEvents {
    $Ui.BtnClearLog.Add_Click({ Clear-Log })
}

function Show-Toolbox {
    try { $Toolbox.Manifest = Get-ToolboxManifest } catch { Set-NoCatalog $_ }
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
            $Ui.RecordsDue = $Ui.RecordsLook = $true
            # The taskbar asks for the icon while the window is still busy starting,
            # and again when a tweak has restarted Explorer. Offer it once more.
            $Ui.Window.Icon = New-WindowIcon (Resolve-Theme $Settings['theme'])
            Add-LogLine 'dim' ("Scanned {0} installed programs: {1} of {2} catalog apps already present ({3} ms)" -f
                $found.Entries, $found.Installed, $found.Total, $found.Ms)
            $Ui.RestartPending.Visibility = if (Test-RestartPending) { 'Visible' } else { 'Collapsed' }
        }
        Step-Connection
        Step-OfflineCopy
        Step-UpdateQuery
        Step-TweakQuery
        Step-VersionQuery
        Step-CatalogCheck
        Step-LocalIcons
        Step-PlanCheck
        Step-RecordQuery
        Step-FileQuery
        Step-Overview
        Step-HistoryKeep

        if ($Ui.Running) { Step-Run }
    })
    $timer.Start()

    Set-Busy $false
    Update-HistoryList
    $Ui.NeedsIcons = $true
    $Ui.NeedsScan = $true
    # They start with the first tick, after the window is up.
    $Ui.QueryDue = $Ui.TweaksDue = $Ui.CopyDue = -not $Toolbox.NoCatalog
    Update-EmptyTexts       # "looking", not "up to date", until the first tick
    Add-LogLine 'step' "Toolbox v$($Toolbox.Version) ready. Catalog: $($Toolbox.BaseUrl)"
    Add-LogLine 'dim'  "Log file: $($Toolbox.LogFile)"
    if ($Toolbox.NoCatalog) { Add-LogLine 'err' "The catalog could not be loaded: $($Toolbox.NoCatalog)" }
    elseif ($Toolbox.Offline) { Add-LogLine 'warn' "The server does not answer, the catalog is a saved copy: $($Toolbox.WebError)" }

    try { [void]$window.ShowDialog() }
    finally { $timer.Stop(); Stop-GuiQuery; Close-UpdateQueries; Stop-CatalogCheck; Stop-SourceCheck; Stop-OfflineCopy }
}
