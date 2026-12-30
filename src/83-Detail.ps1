# =============================================================================
#  Toolbox :: app detail panel, and what is asked in the background for it
# =============================================================================
# Both queries here follow the rules of the update query (65-Updates.ps1): they
# are stopped before a run and on close, and the worker waits until they are gone.

# --- version of an app that is not installed ---------------------------------

function ConvertFrom-WingetSearch {
    <#  The version of one id in the table of 'winget search', or ''. Headings
        are localized, so only the row that holds the id counts. #>
    param([string] $Text, [string] $Id)
    if (-not $Text -or -not $Id) { return '' }
    $pattern = '(?i)(?:^|\s)' + [regex]::Escape($Id) + '\s+(?<version>(?:[<>]\s*)?\S*\d\S*)(?:\s+\S.*?)?\s*$'
    foreach ($line in ($Text -split "`r`n|`n|`r")) { if ($line -match $pattern) { return $Matches.version } }
    ''
}

function Start-VersionQuery {
    param([string] $Id)
    Start-UpdateQuery -Arguments "search --id $Id --exact --source winget --accept-source-agreements --disable-interactivity"
}

function Get-DetailApp {
    if (-not $Ui.DetailId) { return }
    foreach ($row in $Rows['apps']) { if ($row.Id -eq $Ui.DetailId) { return $row.Cb.Tag } }
}

function Get-VersionWanted {
    # -> the winget id whose version the open panel is waiting for, or nothing.
    $app = Get-DetailApp
    if (-not (Test-Online)) { return }
    if (-not $app -or $app['installed'] -or $app['update'] -or (Test-Debloat $app)) { return }
    $id = Get-AppWingetId $app
    # It becomes part of a command line.
    if ($id -cmatch '\A[A-Za-z0-9][A-Za-z0-9.+_-]*\z' -and -not $Ui.Versions.ContainsKey($id) -and $Ui.VersionFailed -ne $id) { $id }
}

function Stop-VersionQuery {
    if (-not $Ui.VersionQuery) { return }
    Stop-UpdateQuery $Ui.VersionQuery
    $Ui.VersionQuery = $null
}

function Step-VersionQuery {
    # Called by the heartbeat and when the panel opens. Never waits.
    if (-not $Ui.Versions) { return }
    $query = $Ui.VersionQuery
    if ($query) {
        if ($query.Id -ne $Ui.DetailId -and -not $query.Handle.IsCompleted) { Stop-VersionQuery; return }
        if (-not $query.Handle.IsCompleted) { return }
        $state = $query.State
        $query.Shell.Dispose()
        $Ui.VersionQuery = $null
        $version = if (-not $state.Error) { ConvertFrom-WingetSearch $state.Text $query.WingetId }
        if ($version) { $Ui.Versions[$query.WingetId] = $version }
        else { $Ui.VersionFailed = $query.WingetId }
        Update-Detail
        return
    }
    $id = Get-VersionWanted
    if (-not $id -or $Ui.Running -or $Sync.StoppedQueries) { return }
    $query = Start-VersionQuery $id
    if (-not $query) { return }
    $query.Id = $Ui.DetailId
    $query.WingetId = $id
    $Ui.VersionQuery = $query
}

# --- states of the tweaks ----------------------------------------------------

$TweakQueryFunctions = 'Get-ItemProp', 'ConvertTo-Hashtable', 'Write-Log', 'ConvertTo-ExitCode', 'Set-AttemptResult', 'Invoke-Cli', 'Invoke-CheckedCli', 'ConvertTo-RegData',
    'Get-RegComparable', 'Get-RegSnapshot', 'Get-ServiceDelayed', 'Get-ServiceState', 'Get-TaskParams', 'Get-TaskState', 'Get-PowerPlanState',
    'Get-HibernationState', 'Test-RegistryEntry', 'Get-TweakState'

function Start-TweakQuery {
    # Reads every tweak in a runspace of its own.
    $state = [hashtable]::Synchronized(@{ Stop = $false; Process = $null; Found = [hashtable]::Synchronized(@{}); Kind = 'states' })
    $prelude = ($TweakQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    $body = @'
foreach ($tweak in $Tweaks) {
    if ($State.Stop) { return }
    $State.Found[[string]$tweak.id] = try { Get-TweakState $tweak } catch { $null }
}
'@
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$State, `$Tweaks)`n`$ErrorActionPreference = 'Stop'`n`$ProgressPreference = 'SilentlyContinue'`n$prelude`n$body").
        AddArgument($state).AddArgument(@($Toolbox.Manifest.tweaks | Where-Object { $_ }))
    @{ State = $state; Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Update-TweakList {
    foreach ($row in $Rows['tweaks']) { Set-RowText $row }
    Update-Filter
    Update-Counts
    Update-PageHeader
    Update-PresetPages
    Update-Search
}

function Stop-TweakQuery {
    # What it has read so far is thrown away; it is due again.
    if (-not $Ui.TweakQuery) { return }
    Stop-UpdateQuery $Ui.TweakQuery
    $Ui.TweakQuery = $null
    $Ui.TweaksDue = $true
}

function Step-TweakQuery {
    # Called by the heartbeat. Never waits, never runs beside a plan.
    if ($Ui.TweakQuery) {
        if (-not $Ui.TweakQuery.Handle.IsCompleted) { return }
        $found = $Ui.TweakQuery.State.Found
        $Ui.TweakQuery.Shell.Dispose()
        $Ui.TweakQuery = $null
        $states = @{}
        foreach ($row in $Rows['tweaks']) { $states[$row.Id] = $found[$row.Id] }
        $Ui.TweakStates = $states
        Update-TweakList
        return
    }
    if ($Ui.TweaksDue -and -not $Ui.Running -and -not $Sync.StoppedQueries) {
        $Ui.TweaksDue = $false
        $Ui.TweakQuery = Start-TweakQuery
    }
}

# --- the panel ---------------------------------------------------------------

function Get-SourceText {
    param($Step)
    if ($Step -isnot [hashtable]) { return '' }
    $type = [string](Get-ItemProp $Step 'type' 'winget')
    $what = @($Step['id'], $Step['url'], $Step['path'], $Step['name']) | Where-Object { $_ } | Select-Object -First 1
    if ($what) { '{0}: {1}' -f $type, $what } else { $type }
}

function Get-DetailFields {
    # -> @( @(heading, value), ... ) of the open app.
    param([hashtable] $App)
    $info = Get-AppInfo $App
    $dash = [string][char]0x2014
    $debloat = Test-Debloat $App
    $version = if ($debloat) { $dash } elseif ($info.Version) { $info.Version } elseif ($info.Installed) { Get-Text 'Installed' } else { $info.State }
    , @((Get-Text 'Version'), $version)
    if ($info.Reason) { , @((Get-Text 'State'), "$($info.State)`n$($info.Reason)") }
    if ($info.Available) { , @((Get-Text 'Available version'), $info.Available) }
    elseif (-not $info.Installed -and -not $debloat) {
        $id = Get-AppWingetId $App
        $asking = ($Ui.VersionQuery -and $Ui.VersionQuery.WingetId -eq $id) -or (Get-VersionWanted)
        $available = if ($id -and $Ui.Versions.ContainsKey($id)) { $Ui.Versions[$id] }
                     elseif ($asking) { Get-Text 'Asking winget' } else { $dash }
        , @((Get-Text 'Available version'), $available)
    }
    $steps = @(Get-InstallSteps $App $Settings['manager'])
    if ($steps.Count) { , @((Get-Text 'Source'), (Get-SourceText $steps[0])) }
    if ($steps.Count -gt 1) { , @((Get-Text 'Fallback source'), (($steps[1..($steps.Count - 1)] | ForEach-Object { Get-SourceText $_ }) -join "`n")) }
    $category = [string](Get-ItemProp $App 'category' 'Other')
    , @((Get-Text 'Category'), (Get-Text $category))
    $all = @($Toolbox.Manifest.apps)
    $needs = @(Get-RequiredIds -Id ([string]$App['id']) -Apps $all | ForEach-Object {
        $id = $_
        $all | Where-Object { $_.id -eq $id } | ForEach-Object { Get-EntryName $_ }
    })
    $text = if ($needs -and $Settings['addNeeds'] -eq $false) { $needs -join ', ' }
            elseif ($needs) { Get-Text '{0}, added automatically' ($needs -join ', ') } else { Get-Text 'None' }
    , @((Get-Text 'Dependencies'), $text)
    # What TOOLBOX_APPS takes.
    , @((Get-Text 'ID'), [string]$App['id'])
}

function Get-WebLink {
    # Only http and https ever reach the shell.
    param([hashtable] $App)
    $uri = $null
    if ([Uri]::TryCreate([string]$App['link'], [UriKind]::Absolute, [ref]$uri) -and $uri.Scheme -in 'http', 'https') { $uri.AbsoluteUri }
}

function Open-WebLink {
    # Through Explorer, so that the browser does not run elevated.
    param([string] $Url)
    Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"{0}"' -f ($Url -replace '"', '%22'))
}

function Set-Favourite {
    param([string] $Id, [bool] $On)
    $list = @($Settings['favourites'] | Where-Object { $_ -and $_ -cne $Id })
    if ($On) { $list += $Id }
    [void](Set-Setting 'favourites' ([object[]]$list))
}

function Invoke-DetailCommand {
    # A button of the panel; its Tag says which.
    param([string] $Command)
    $app = Get-DetailApp
    if (-not $app) { return }
    switch ($Command) {
        'close'    { Close-Detail }
        'link'     { Open-WebLink (Get-WebLink $app) }
        'star'     {
            Set-Favourite ([string]$app.id) ($Settings['favourites'] -cnotcontains [string]$app.id)
            Update-Filter
            Update-Detail
        }
        default    { Switch-PlanAction $Command $app }
    }
}

function New-Glyph {
    param([string] $Icon, [string] $Colour, [double] $Size)
    $box = New-Object Windows.Controls.Viewbox
    $box.Width = $Size
    $box.Height = $Size
    $canvas = New-Object Windows.Controls.Canvas
    $canvas.Width = 20
    $canvas.Height = 20
    $path = New-Object Windows.Shapes.Path
    Set-Glyph $path $Icon $Colour
    [void]$canvas.Children.Add($path)
    $box.Child = $canvas
    $box
}

function New-IconButton {
    param($Button, [string] $Command, [string] $Name, [string] $Icon, [string] $Colour)
    $Button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'IconButton')
    $Button.Tag = $Command
    $Button.ToolTip = $Name
    [Windows.Automation.AutomationProperties]::SetName($Button, $Name)
    $Button.Content = New-Glyph $Icon $Colour 18
    $Button
}

function Update-Detail {
    # Builds the panel again from what is known now.
    if (-not $Ui.DetailPanel) { return }
    $app = Get-DetailApp
    if (-not $app) { return }
    $focused = $null
    if ($Ui.DetailPane.IsKeyboardFocusWithin) { $focused = [Windows.Input.Keyboard]::FocusedElement.Tag }
    $panel = $Ui.DetailPanel
    $panel.Children.Clear()

    $head = New-Object Windows.Controls.DockPanel
    $icon = New-Object Windows.Controls.Border
    Set-IconHost $icon $app 48
    $icon.Margin = '0,0,14,0'
    $icon.VerticalAlignment = 'Top'
    [Windows.Controls.DockPanel]::SetDock($icon, 'Left')
    [void]$head.Children.Add($icon)

    $close = New-IconButton (New-Object Windows.Controls.Button) 'close' (Get-Text 'Close') 'dismiss' 'Muted'
    [Windows.Controls.DockPanel]::SetDock($close, 'Right')
    [void]$head.Children.Add($close)
    $favourite = $Settings['favourites'] -ccontains [string]$app.id
    $star = New-IconButton (New-Object Windows.Controls.Primitives.ToggleButton) 'star' (Get-Text 'Favourite') `
        $(if ($favourite) { 'star-fill' } else { 'star' }) $(if ($favourite) { 'Amber' } else { 'Muted' })
    $star.IsChecked = $favourite
    [Windows.Controls.DockPanel]::SetDock($star, 'Right')
    [void]$head.Children.Add($star)

    $names = New-Object Windows.Controls.StackPanel
    $title = New-Text (Get-EntryName $app) 18
    $title.FontWeight = 'SemiBold'
    [void]$names.Children.Add($title)
    [void]$names.Children.Add((New-Text (Get-ItemText $app 'description') 14 'Muted'))
    [void]$head.Children.Add($names)
    [void]$panel.Children.Add($head)

    $actions = New-Object Windows.Controls.StackPanel
    $actions.Margin = '0,18,0,12'
    $valid = @(Get-AppActions $app)
    $commands = @(
        if ($valid -contains 'install') { 'install' }
        if ($valid -contains 'update') { 'update' }
        if ($valid -contains 'uninstall' -and -not (Test-Debloat $app) -and @($app['install'] | Where-Object { $_ }).Count) { 'reinstall' }
        if ($valid -contains 'uninstall') { 'uninstall' }
    )
    foreach ($command in $commands) {
        $button = New-Object Windows.Controls.Button
        $planned = Test-StepAction $Ui.PlanSteps["apps:$($app.id)"] $command
        $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty,
            $(if ($planned) { 'BtnPlanned' } elseif ($command -in 'install', 'update') { 'BtnPrimary' } else { 'Btn' }))
        $button.Height = 36
        $button.Margin = '0,0,0,8'
        $button.FontWeight = 'SemiBold'
        $button.Tag = $command
        $button.IsEnabled = -not $Ui.Running
        $verb = Get-KindVerb $command
        $button.Content = if ($planned) { Get-Text 'In plan: {0}' $verb } else { $verb }
        $button.ToolTip = if ($planned) { Get-Text 'In plan: {0}. Click to take it out.' $verb } else { Get-Text 'Add to plan: {0}' $verb }
        [void]$actions.Children.Add($button)
    }
    [void]$panel.Children.Add($actions)

    $fields = @(Get-DetailFields $app)
    $link = Get-WebLink $app
    if ($link) { $fields += , @((Get-Text 'Web page'), $link) }
    foreach ($field in $fields) {
        $line = New-Object Windows.Controls.Border
        $line.BorderThickness = '0,1,0,0'
        $line.Padding = '0,9'
        $line.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'Line')
        $block = New-Field $field[0] $field[1]
        $block.Margin = '0'
        if ($link -and $field[1] -eq $link) {
            $button = New-Object Windows.Controls.Button
            $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'LinkButton')
            $button.Tag = 'link'
            $button.Content = New-Text $link 14 'Acc'
            [Windows.Automation.AutomationProperties]::SetName($button, "$($field[0]): $link")
            $block.Children.RemoveAt(1)
            [void]$block.Children.Add($button)
        }
        $line.Child = $block
        [void]$panel.Children.Add($line)
    }
    [Windows.Automation.AutomationProperties]::SetName($Ui.DetailPane, (Get-EntryName $app))
    if ($focused) {
        foreach ($button in @($close, $star) + @($actions.Children)) { if ($button.Tag -eq $focused) { [void]$button.Focus() } }
    }
}

function Open-Detail {
    # The name of a row opens the panel; the open one closes it again.
    param([string] $Id)
    if ($Ui.DetailId -eq $Id) { Close-Detail; return }
    $Ui.DetailId = $Id
    $Ui.VersionFailed = $null
    $Ui.DetailPane.Visibility = 'Visible'
    Set-AppColumns
    Update-Counts
    Step-VersionQuery
    Update-Detail
    # The keyboard goes into the panel instead of through the whole list first.
    foreach ($button in $Ui.DetailPanel.Children[0].Children) { if ($button.Tag -eq 'close') { [void]$button.Focus() } }
}

function Close-Detail {
    if (-not $Ui.DetailId) { return }
    $id = $Ui.DetailId
    $focus = $Ui.DetailPane.IsKeyboardFocusWithin
    $Ui.DetailId = $null
    Stop-VersionQuery
    $Ui.DetailPane.Visibility = 'Collapsed'
    $Ui.DetailPanel.Children.Clear()
    Set-AppColumns
    Update-Counts
    # The keyboard goes back to the row it came from.
    if ($focus) { foreach ($row in $Rows['apps']) { if ($row.Id -eq $id) { [void]$row.Name.Focus() } } }
}

function Register-DetailEvents {
    $Ui.DetailPanel.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($panel, $e)
        $source = $e.OriginalSource
        if ($source.Tag -is [string] -and $source.Tag -ne 'star') { Invoke-DetailCommand $source.Tag }
    })
    # The star is a toggle: screen readers change it without a click.
    foreach ($toggle in [Windows.Controls.Primitives.ToggleButton]::CheckedEvent,
                        [Windows.Controls.Primitives.ToggleButton]::UncheckedEvent) {
        $Ui.DetailPanel.AddHandler($toggle, [Windows.RoutedEventHandler]{
            param($panel, $e)
            if ($e.OriginalSource.Tag -eq 'star') { Invoke-DetailCommand 'star' }
        })
    }
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if ($e.Key -eq 'Escape' -and $Ui.DetailId -and $Ui.Page -in 'apps', 'updates' -and
            -not $Ui.SearchBox.IsKeyboardFocused -and -not $Ui.CategoryBox.IsDropDownOpen) {
            Close-Detail
            $e.Handled = $true
        }
    })
}
