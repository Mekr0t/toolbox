# =============================================================================
#  Toolbox :: window frame - title bar, sidebar, status bar and settings
# =============================================================================

# In the order of the tabs; the sidebar has its own, and none for the plan, its run and the editor.
$PageNames = 'apps', 'tweaks', 'scripts', 'history', 'settings', 'updates', 'plan', 'run', 'backups', 'presets', 'preset-edit', 'home'
$NavPages = @($PageNames | Where-Object { $_ -notin 'plan', 'run', 'preset-edit' })

# --- pages -------------------------------------------------------------------

function Get-NavName {
    param([string] $Page)
    'Nav' + $Page.Substring(0, 1).ToUpper() + $Page.Substring(1)
}

function Get-CurrentPage {
    $PageNames[[Math]::Max($Ui.Tabs.SelectedIndex, 0)]
}

function Show-Page {
    param([string] $Name)
    $Ui.Tabs.SelectedIndex = [Math]::Max([Array]::IndexOf($PageNames, $Name), 0)
    Sync-Page
}

function Sync-Page {
    # The sidebar and the title follow the page that is shown.
    if (Test-PageHeld) { return }
    $page = Get-CurrentPage
    $marked = if ($page -eq 'preset-edit') { 'presets' } else { $page }
    $Ui.NavSync = $true   # marking is not a click
    foreach ($name in $NavPages) { $Ui[(Get-NavName $name)].IsChecked = $name -eq $marked }
    $Ui.NavSync = $false
    Update-PageHeader
}

function Set-PageContent {
    # Apps and Updates are one list: it moves to the page that is shown.
    param([string] $Page)
    $Ui.Page = $Page
    if ($Page -eq 'plan') { [void](Update-PlanEnvironment); Update-PlanPage }
    if ($Page -eq 'run') { Reset-RunView }
    Update-PlanBar
    if ($Page -in 'history', 'backups') { Open-RecordPage $Page }
    if ($Page -eq 'home') { Open-Overview }
    if ($Page -ne 'backups' -and $Ui.PlanAsk.Kind -eq 'delete') { $Ui.PlanAsk = $null; Update-PlanAsk }
    if ($Ui.PlanAsk.Kind -like 'preset-*' -or $Ui.PlanAsk.Kind -eq 'keep') { $Ui.PlanAsk = $null; Update-PlanAsk }
    if ($Page -ne 'preset-edit') { $Ui.PresetEdit = $null }
    Update-PresetPages
    if ($Page -notin 'apps', 'updates') { return }
    $target = if ($Page -eq 'apps') { $Ui.AppsTab } else { $Ui.UpdatesTab }
    if ($target.Content -ne $Ui.AppsView) {
        $Ui.AppsTab.Content = $null
        $Ui.UpdatesTab.Content = $null
        $target.Content = $Ui.AppsView
    }
    $Ui.AppChips.Visibility = if ($Page -eq 'apps') { 'Visible' } else { 'Hidden' }
    $Ui.CategoryBox.IsEnabled = $Page -eq 'updates' -or $Ui.AppFilter -ne 'preinstalled'
    Update-Filter
    Update-Counts
}

function Update-PageHeader {
    if (-not $Ui.PageTitle) { return }
    $page = Get-CurrentPage
    if ($Ui.Page -ne $page) { Set-PageContent $page }
    $sub = ''
    switch ($page) {
        'home' {
            $title = Get-Text 'Overview'
            $sub = @(@($env:COMPUTERNAME, $Ui.WindowsName) -ne '') -join ', '
        }
        'apps' {
            $title = Get-Text 'Apps'
            $apps = @($Toolbox.Manifest.apps | Where-Object { $_ -and (Get-ItemProp $_ 'category' '') -ne 'Debloat' })
            $installed = @($apps | Where-Object { Get-ItemProp $_ 'installed' $false }).Count
            $count = Get-PluralText $apps.Count 'app' 'apps'
            # A number that may be too low is not said.
            $sub = if (@($apps | Where-Object { Test-InstalledUnknown $_ }).Count) { Get-Text '{0} in the catalog' $count }
                   else { Get-Text '{0} in the catalog, {1}' $count (Get-PluralText $installed 'installed' 'installed') }
        }
        'updates' {
            $title = Get-Text 'Updates'
            $sub = Get-Text 'Apps in the catalog that have a newer version'
        }
        'tweaks' {
            $title = Get-Text 'System tweaks'
            $all = @($Toolbox.Manifest.tweaks | Where-Object { $_ }).Count
            $sub = if ($Ui.TweakStates -and $Ui.TweakStates.Count -ge $all) {
                Get-Text '{0} of {1} on' @($Ui.TweakStates.Values | Where-Object { $_ -eq 'on' }).Count $all
            } else { Get-PluralText $all 'tweak' 'tweaks' }
        }
        'scripts' {
            $title = Get-Text 'Scripts'
            $sub = Get-Text 'One-off tasks for upkeep and preparing the PC'
        }
        'history' {
            $title = Get-Text 'History'
            $sub = Get-Text 'What Toolbox did on this PC'
        }
        'backups' {
            $title = Get-Text 'Backups'
            $sub = Get-Text 'Everything you can go back to'
        }
        'presets' {
            $title = Get-Text 'Presets'
            $sub = Get-Text 'Ready-made sets of apps and tweaks'
        }
        'preset-edit' { $title = if ($Ui.PresetEdit.Id) { Get-Text 'Edit preset' } else { Get-Text 'New preset' } }
        'settings' { $title = Get-Text 'Settings' }
        'plan' {
            $title = Get-Text 'Change plan'
            $sub = Get-PlanCountsText
            if ($Ui.PlanFail) {
                $title = Get-Text 'The restore point could not be created'
                $sub = Get-Text 'Nothing was changed yet'
            }
        }
        'run' {
            $title = Get-RunTitle
            $sub = Get-RunProgressText
        }
    }
    $Ui.PageTitle.Text = $title
    $Ui.PageSub.Text = $sub
    # What Send-LiveText said there is over.
    foreach ($name in 'PageTitle', 'PageSub') { $Ui[$name].ClearValue([Windows.Automation.AutomationProperties]::NameProperty) }
    $Ui.BtnStop.Visibility = if ($page -eq 'run' -and $Ui.Running) { 'Visible' } else { 'Collapsed' }
    $Ui.PageSub.Visibility = if ($sub) { 'Visible' } else { 'Collapsed' }
    $Ui.SearchArea.Visibility = if ($page -in 'apps', 'updates', 'tweaks', 'scripts') { 'Visible' } else { 'Collapsed' }
    $Ui.BtnHomeRefresh.Visibility = if ($page -eq 'home') { 'Visible' } else { 'Collapsed' }
    $Ui.BackupHead.Visibility = if ($page -eq 'backups') { 'Visible' } else { 'Collapsed' }
    $Ui.PresetHead.Visibility = if ($page -eq 'presets') { 'Visible' } else { 'Collapsed' }
    Update-OfflineViews
}

# --- sidebar -----------------------------------------------------------------

function Update-Navigation {
    # Narrow windows collapse the sidebar; the button opens it for as long as
    # the window stays narrow. Otherwise the setting decides.
    param([double] $Width = $Ui.Root.ActualWidth)
    if ($Width -le 0) { $Width = $Ui.Window.Width }
    $Ui.Width = $Width
    $narrow = $Width -lt 1100
    if ($narrow -ne $Ui.Narrow) { $Ui.Narrow = $narrow; $Ui.NavPeek = $false }
    $open = if ($narrow) { [bool]$Ui.NavPeek } else { $Settings['navOpen'] }
    $Ui.NavOpen = $open
    $Ui.NavColumn.Width = New-Object Windows.GridLength($(if ($open) { 232 } else { 56 }))
    $shown = if ($open) { 'Visible' } else { 'Collapsed' }
    foreach ($page in $NavPages) {
        $name = Get-NavName $page
        $label = $Ui["${name}Text"]
        $label.Visibility = $shown
        $Ui[$name].ToolTip = if (-not $open) { $label.Text }
    }
    foreach ($name in 'FootCatalog', 'FootAdmin') {
        $text = $Ui["${name}Text"]
        $text.Visibility = $shown
        $Ui[$name].ToolTip = if (-not $open) { $text.Text }
    }
    Update-Badge
    Set-AppColumns
    Set-ItemColumns
    Set-PlanLayout
    Set-HistoryLayout
    Set-BackupLayout
    Set-PresetLayout
    Set-OverviewLayout
    $Ui.BtnMenu.ToolTip = if ($open) { Get-Text 'Collapse menu' } else { Get-Text 'Expand menu' }
    [Windows.Automation.AutomationProperties]::SetName($Ui.BtnMenu, $Ui.BtnMenu.ToolTip)
}

function Switch-Navigation {
    $open = -not $Ui.NavOpen
    if ($Ui.Narrow) { $Ui.NavPeek = $open }
    [void](Set-Setting 'navOpen' $open)
    Update-Navigation
}

function Test-WindowElevated {
    (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Update-WindowState {
    if (-not $Ui.BtnMaximize) { return }
    $maximized = $Ui.Window.WindowState -eq 'Maximized'
    # A minimised window goes back to the state it had before.
    if ($Ui.Window.WindowState -ne 'Minimized') { $Ui.WasMaximized = $maximized }
    $Ui.MaximizeGlyph.Data = [Windows.Media.Geometry]::Parse($(
        if ($maximized) { 'M0.5,2.5 H7.5 V9.5 H0.5 Z M2.5,2.5 V0.5 H9.5 V7.5 H7.5' } else { 'M0.5,0.5 H9.5 V9.5 H0.5 Z' }))
    [Windows.Automation.AutomationProperties]::SetName($Ui.BtnMaximize, $(
        if ($maximized) { Get-Text 'Restore down' } else { Get-Text 'Maximize' }))
    $Ui.FootAdminText.Text = if (Test-WindowElevated) { Get-Text 'Administrator' } else { Get-Text 'Not elevated' }
    Update-Navigation
}

# --- window size -------------------------------------------------------------

function Set-WindowPlacement {
    # The saved size, never larger than the screen's work area. A screen smaller
    # than the usual minimum lowers the minimum.
    $area = [Windows.SystemParameters]::WorkArea
    $window = $Ui.Window
    $window.MinWidth = [Math]::Min($SettingRules.width.Min, $area.Width)
    $window.MinHeight = [Math]::Min($SettingRules.height.Min, $area.Height)
    $window.Width = [Math]::Max($window.MinWidth, [Math]::Min($Settings['width'], $area.Width))
    $window.Height = [Math]::Max($window.MinHeight, [Math]::Min($Settings['height'], $area.Height))
    if ($Settings['maximized']) { $window.WindowState = 'Maximized' }
}

function Save-WindowPlacement {
    $window = $Ui.Window
    $width = $window.Width
    $height = $window.Height
    if ($window.WindowState -ne 'Normal') {
        $bounds = $window.RestoreBounds
        $width = $height = $null
        if (-not $bounds.IsEmpty) { $width = $bounds.Width; $height = $bounds.Height }
    }
    foreach ($entry in @(@('width', $width), @('height', $height))) {
        if (-not $entry[1]) { continue }
        $rule = $SettingRules[$entry[0]]
        [void](Set-Setting $entry[0] ([int][Math]::Max($rule.Min, [Math]::Min($rule.Max, $entry[1]))))
    }
    $maximized = if ($window.WindowState -eq 'Minimized') { [bool]$Ui.WasMaximized } else { $window.WindowState -eq 'Maximized' }
    [void](Set-Setting 'maximized' $maximized)
}

function Update-MaximizedInset {
    # A maximised window with its own title bar reaches past the screen by the
    # resize border; the content is moved in by what it really overhangs.
    $window = $Ui.Window
    $inset = New-Object Windows.Thickness(0)
    $source = [Windows.PresentationSource]::FromVisual($window)
    if ($window.WindowState -eq 'Maximized' -and $source) {
        Add-Type -AssemblyName System.Windows.Forms
        $handle = (New-Object Windows.Interop.WindowInteropHelper($window)).Handle
        $area = [Windows.Forms.Screen]::FromHandle($handle).WorkingArea
        $origin = $window.PointToScreen((New-Object Windows.Point(0, 0)))
        $scale = $source.CompositionTarget.TransformFromDevice
        $x = [Math]::Max(0, [Math]::Min(32, ($area.Left - $origin.X) * $scale.M11))
        $y = [Math]::Max(0, [Math]::Min(32, ($area.Top - $origin.Y) * $scale.M22))
        $inset = New-Object Windows.Thickness($x, $y, $x, $y)
    }
    $Ui.Root.Margin = $inset
}

function Request-MaximizedInset {
    # After Windows has moved the window.
    [void]$Ui.Window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Loaded, [Action]{ Update-MaximizedInset })
}

# --- status bar and log ------------------------------------------------------

function Set-LogPanel {
    param([bool] $Open)
    if (-not $Ui.LogPanel) { return }
    $Ui.LogPanel.Visibility = if ($Open) { 'Visible' } else { 'Collapsed' }
    if ($Open) { $Ui.LogBox.ScrollToEnd() }
}

# --- catalog -----------------------------------------------------------------

function Get-CatalogHost {
    $base = [string]$Toolbox.BaseUrl
    $uri = $null
    if ([Uri]::TryCreate($base, [UriKind]::Absolute, [ref]$uri) -and $uri.Scheme -in 'http', 'https') { $uri.Authority } else { $base }
}

function Get-CatalogSourceText { '{0}, {1}' -f (Get-CatalogHost), $Toolbox.Version }

function Update-CatalogStatus {
    if (-not $Ui.CatalogSource) { return }
    $Ui.CatalogSource.Text = Get-CatalogSourceText
    $Ui.LogPath.Text = [string]$Toolbox.DataDir
    $Ui.AboutName.Text = "Toolbox $($Toolbox.Version)"
    $Ui.AboutBuilt.Text = Get-Text 'Built {0}' $Toolbox.BuildDate

    $result = $Ui.CatalogResult
    $Ui.BtnCheckCatalog.IsEnabled = -not $Ui.Check
    $state = Get-ConnectionState
    $reachable = $state -eq 'ok'
    if ($Ui.Check) {
        $result.Text = Get-Text 'Checking the connection...'
        Set-ColourKey $result 'Muted'
    } elseif ($Ui.CheckResult -or -not $reachable) {
        $result.Text = switch ($state) {
            'ok'       { Get-Text 'Connected, the catalog was fetched.' }
            'offline'  { Get-Text 'You are offline.' }
            'mismatch' { Get-Text 'The catalog on the server does not match this Toolbox build.' }
            default    { Get-Text 'Not reachable: {0}' $(if ($Ui.CheckResult.Error) { $Ui.CheckResult.Error } else { $Toolbox.WebError }) }
        }
        Set-ColourKey $result $(if ($reachable) { 'Ok' } else { 'Red' })
    }
    $result.Visibility = if ($Ui.Check -or $Ui.CheckResult -or -not $reachable) { 'Visible' } else { 'Collapsed' }

    $icon = if ($reachable) { 'plug-connected' } else { 'cloud-off' }
    $Ui.FootCatalogIcon.Data = [Windows.Media.Geometry]::Parse('F1 ' + $IconData[$icon])
    $Ui.FootCatalogIcon.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $(if ($reachable) { 'Ok' } else { 'Amber' }))
    $Ui.FootCatalogText.Text = if ($reachable) { Get-Text 'Catalog connected' } else { Get-Text 'Catalog unavailable' }
    if ($Ui.FootCatalog.ToolTip) { $Ui.FootCatalog.ToolTip = $Ui.FootCatalogText.Text }
    $Ui.Connection = $state
    Update-OfflineViews
}

function Start-CatalogCheck {
    # Fetches the manifest again in a runspace of its own; the window stays free.
    # Asks the server, not the saved copy. A missing catalog is brought along.
    if ($Ui.Check) { return }
    $prelude = ('Read-WebBytes', 'Get-RemoteText', 'Remove-Bom', 'Get-TextHash', 'Assert-ContentHash', 'ConvertTo-Hashtable', 'ConvertTo-Catalog' | ForEach-Object {
        "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}"
    }) -join "`n"
    $body = @'
try {
    $text = Get-RemoteText 'manifest.json' -WebOnly
    if ($Toolbox.NoCatalog) { @{ Error = ''; Catalog = ConvertTo-Catalog $text } }
    else { [void]($text | ConvertFrom-Json); @{ Error = '' } }
} catch { @{ Error = [string]$_.Exception.GetBaseException().Message } }
'@
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Toolbox)`n`$ErrorActionPreference = 'Stop'`n`$ProgressPreference = 'SilentlyContinue'`n$prelude`n$body").
        AddArgument($Toolbox)
    $Ui.Check = @{ Shell = $shell; Handle = $shell.BeginInvoke() }
    Update-CatalogStatus
}

function Step-CatalogCheck {
    # Called by the heartbeat. Never waits.
    if (-not $Ui.Check -or -not $Ui.Check.Handle.IsCompleted) { return }
    if ($Toolbox.NoCatalog -and $Ui.Running) { return }   # the lists are built after the run
    $found = try { @($Ui.Check.Shell.EndInvoke($Ui.Check.Handle)) | Select-Object -Last 1 }
             catch { @{ Error = [string]$_.Exception.GetBaseException().Message } }
    if ($found -isnot [hashtable]) { $found = @{ Error = 'no answer' } }
    $Ui.Check.Shell.Dispose()
    $Ui.Check = $null
    Complete-CatalogCheck $found
}

function Stop-CatalogCheck {
    if (-not $Ui.Check) { return }
    [void]$Ui.Check.Shell.BeginStop($null, $null)
    $Ui.Check = $null
}

function Open-LogFolder {
    $folder = [string]$Toolbox.DataDir
    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { Add-LogLine 'warn' "No folder yet: $folder"; return }
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f $folder)
}

# --- settings page -----------------------------------------------------------

function Select-ComboTag {
    param($Combo, [string] $Tag)
    foreach ($item in $Combo.Items) { if ($item.Tag -eq $Tag) { $Combo.SelectedItem = $item } }
}

function Sync-SettingControls {
    $applying = $Ui.Applying
    $Ui.Applying = $true
    Select-ComboTag $Ui.SetTheme $Settings['theme']
    Select-ComboTag $Ui.SetLanguage $Settings['language']
    Select-ComboTag $Ui.SetStart $Settings['start']
    $Ui.SetCompact.IsChecked = $Settings['compact']
    $Ui.SetPoint.IsChecked = $Settings['restorePoint']
    $Ui.SetRisk.IsChecked = $Settings['confirmRisk']
    Sync-RunSettings
    $Ui.Applying = $applying
}

function Set-ThemeChoice {
    [void](Set-Setting 'theme' ([string]$Ui.SetTheme.SelectedItem.Tag))
    Set-WindowTheme $Settings['theme']
    $Ui.Window.Icon = New-WindowIcon (Resolve-Theme $Settings['theme'])
}

function Set-LanguageChoice {
    [void](Set-Setting 'language' ([string]$Ui.SetLanguage.SelectedItem.Tag))
    Set-WindowLanguage $Settings['language']
}

function Set-CompactChoice {
    [void](Set-Setting 'compact' ([bool]$Ui.SetCompact.IsChecked))
    foreach ($kind in 'apps', 'tweaks', 'scripts') { foreach ($row in $Rows[$kind]) { Set-RowText $row } }
}

function Set-PlanChoice {
    # What the plan asks for changes with it, at once.
    [void](Set-Setting 'restorePoint' ([bool]$Ui.SetPoint.IsChecked))
    [void](Set-Setting 'confirmRisk' ([bool]$Ui.SetRisk.IsChecked))
    Update-PlanViews
}

function Register-SettingsEvents {
    $Ui.SetTheme.Add_SelectionChanged({    if (-not $Ui.Applying -and $Ui.SetTheme.SelectedItem)    { Set-ThemeChoice } })
    $Ui.SetLanguage.Add_SelectionChanged({ if (-not $Ui.Applying -and $Ui.SetLanguage.SelectedItem) { Set-LanguageChoice } })
    $Ui.SetStart.Add_SelectionChanged({
        if (-not $Ui.Applying -and $Ui.SetStart.SelectedItem) { [void](Set-Setting 'start' ([string]$Ui.SetStart.SelectedItem.Tag)) }
    })
    $Ui.SetCompact.Add_Checked({   if (-not $Ui.Applying) { Set-CompactChoice } })
    $Ui.SetCompact.Add_Unchecked({ if (-not $Ui.Applying) { Set-CompactChoice } })
    foreach ($name in 'SetPoint', 'SetRisk') {
        $Ui[$name].Add_Checked({   if (-not $Ui.Applying) { Set-PlanChoice } })
        $Ui[$name].Add_Unchecked({ if (-not $Ui.Applying) { Set-PlanChoice } })
    }
    $Ui.BtnCheckCatalog.Add_Click({ Start-CatalogCheck })
    $Ui.BtnOpenLogs.Add_Click({     Open-LogFolder })
}

# --- events ------------------------------------------------------------------

function Register-FrameEvents {
    $window = $Ui.Window
    foreach ($page in $NavPages) {
        $Ui[(Get-NavName $page)].Add_Checked({
            param($control)
            if ($Ui.NavSync) { return }
            $Ui.Tabs.SelectedIndex = [Array]::IndexOf($PageNames, $control.Name.Substring(3).ToLower())
            Update-PageHeader
        })
    }
    # Lists and combo boxes inside the pages raise the same event.
    $Ui.Tabs.Add_SelectionChanged({
        param($control, $e)
        if ($e.OriginalSource -eq $Ui.Tabs) { Sync-Page }
    })
    $Ui.BtnMenu.Add_Click({        Switch-Navigation })
    $Ui.BtnMinimize.Add_Click({    $Ui.Window.WindowState = 'Minimized' })
    $Ui.BtnMaximize.Add_Click({
        $Ui.Window.WindowState = if ($Ui.Window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }
    })
    $Ui.BtnWindowClose.Add_Click({ $Ui.Window.Close() })
    $Ui.BtnDetails.Add_Click({     Set-LogPanel ($Ui.LogPanel.Visibility -ne 'Visible') })
    $Ui.Root.Add_SizeChanged({     Update-Navigation })
    $window.Add_StateChanged({     Update-WindowState; Request-MaximizedInset })
    $window.Add_LocationChanged({  if ($Ui.Window.WindowState -eq 'Maximized') { Request-MaximizedInset } })
    $window.Add_ContentRendered({  Request-MaximizedInset })
    $window.Add_Closing({          param($control, $e) if (-not $e.Cancel) { Save-WindowPlacement } })
    $window.Add_PreviewKeyDown({
        param($control, $e)
        if ($e.Key -eq 'F' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control' -and $Ui.SearchArea.Visibility -eq 'Visible') {
            [void]$Ui.SearchBox.Focus()
            $Ui.SearchBox.SelectAll()
            $e.Handled = $true
        } elseif ($e.Key -eq 'Escape' -and $Ui.SearchBox.IsKeyboardFocused) {
            $Ui.SearchBox.Text = ''
            $e.Handled = $true
        }
    })
}
