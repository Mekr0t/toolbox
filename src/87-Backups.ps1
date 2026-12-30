# =============================================================================
#  Toolbox :: Backups page - three lists, the restore panel, deleting
# =============================================================================
# The records come from 86-History.ps1. $Ui.Points and $Ui.Files are what
# Get-RestorePointList and Get-SavedFileList found ($null: not known yet).
# $Ui.BackupId is the operation in the panel, $Ui.BackupReady whether it was
# compared with the PC since, $Ui.BackupOff the indexes that were unticked.
# The panel is the confirmation: its button restores at once. The plan could not
# hold it, because undoing a tweak there goes back to its very first state.

$BackupScripts = [ordered]@{ BtnAddPoint = 'restore-point'; BtnAddDrivers = 'export-drivers'; BtnAddList = 'winget-export' }

# --- the slow lists ----------------------------------------------------------

function Start-BackupShell {
    # -> a job with the data functions and $Toolbox. Nothing in it ever holds up a run.
    param([string] $Body, [hashtable] $Values)
    $prelude = ($BackupQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Toolbox, `$Values)`n`$ErrorActionPreference = 'Stop'`n`$ProgressPreference = 'SilentlyContinue'`n$prelude`n$Body").
        AddArgument($Toolbox).AddArgument($Values)
    @{ Shell = $shell; Handle = $shell.BeginInvoke(); Values = $Values }
}

function Start-FileQuery {
    $Ui.FilesDue = $false
    $Ui.FileQuery = Start-BackupShell -Values ([hashtable]::Synchronized(@{ Apps = @($Toolbox.Manifest.apps) })) -Body @'
$Values.Points = try { Get-RestorePointList } catch { @{ Items = @(); Error = [string]$_.Exception.Message } }
$Values.Files = @(Get-SavedFileList -Apps $Values.Apps)
'@
}

function Stop-FileQuery {
    if (-not $Ui.FileQuery) { return }
    [void]$Ui.FileQuery.Shell.BeginStop($null, $null)
    $Ui.FileQuery = $null
    $Ui.FilesDue = $true
}

function Step-FileQuery {
    # Called by the heartbeat. Never waits.
    foreach ($path in @($Ui.FileJobs.Keys)) {
        $job = $Ui.FileJobs[$path]
        if (-not $job.Handle.IsCompleted) { continue }
        $result = try { @($job.Shell.EndInvoke($job.Handle)) | Select-Object -Last 1 }
                  catch { @{ Ok = $false; Error = [string]$_.Exception.GetBaseException().Message } }
        $job.Shell.Dispose()
        $Ui.FileJobs.Remove($path)
        if ($result.Ok) { $Ui.Files = @($Ui.Files | Where-Object { $_.Path -ne $path }) } else { Set-BackupError $job.Name $result.Error }
        Update-BackupFiles
    }
    $query = $Ui.FileQuery
    if ($query) {
        $ended = $query.Handle.IsCompleted
        $problem = ''
        # The restore points are there first, the size of a folder may take a minute.
        if ($query.Values.Points) { $Ui.Points = $query.Values.Points; $query.Values.Points = $null; Update-BackupPoints }
        if (-not $ended) { return }
        try { [void]$query.Shell.EndInvoke($query.Handle) } catch { $problem = [string]$_.Exception.GetBaseException().Message }
        $Ui.Files = @($query.Values.Files | Where-Object { $_ })
        $query.Shell.Dispose()
        $Ui.FileQuery = $null
        Update-BackupFiles
        $Ui.FilesError = $problem
        if ($problem) { Set-BackupError (Get-Text 'Saved files') $problem }
    } elseif ($Ui.FilesDue -and ($Ui.Page -eq 'backups' -or (Test-OverviewOpen)) -and -not $Ui.Running -and -not $Ui.FileJobs.Count) { Start-FileQuery }
}

# --- rows --------------------------------------------------------------------

function New-BackupRow {
    # Buttons: @(text, icon, tag, what it is about). A tag "open|..." works during a run.
    param([string] $Icon, [string] $Title, [string] $Text, [object[]] $Buttons)
    $row = New-Object Windows.Controls.Border
    $row.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'Row')
    $line = New-Object Windows.Controls.DockPanel
    $wrap = New-Object Windows.Controls.StackPanel
    $wrap.Orientation = 'Horizontal'
    $wrap.VerticalAlignment = 'Center'
    foreach ($entry in $Buttons | Where-Object { $_ }) {
        $button = New-GlyphButton $entry[0] $entry[1] $entry[2] "$($entry[0]): $($entry[3])"
        $button.Margin = '8,0,0,0'
        $button.IsEnabled = -not $Ui.Running -or $entry[2] -like 'open|*'
        [void]$wrap.Children.Add($button)
    }
    [Windows.Controls.DockPanel]::SetDock($wrap, 'Right')
    [void]$line.Children.Add($wrap)
    $glyph = New-Glyph $Icon 'Muted' 20
    $glyph.Margin = '0,0,15,0'
    $glyph.VerticalAlignment = 'Center'
    [void]$line.Children.Add($glyph)
    $stack = New-Object Windows.Controls.StackPanel
    $stack.VerticalAlignment = 'Center'
    $head = New-Text $Title
    $head.FontWeight = 'SemiBold'
    [void]$stack.Children.Add($head)
    if ($Text) { [void]$stack.Children.Add((New-Text $Text 13 'Muted')) }
    [void]$line.Children.Add($stack)
    $row.Child = $line
    $row
}

function New-BackupNote {
    # A single line in place of rows.
    param([string] $Text)
    $row = New-Object Windows.Controls.Border
    $row.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'Row')
    $row.Child = New-Text $Text 14 'Muted'
    $row.Child.VerticalAlignment = 'Center'
    $row
}

function Get-RowButtons {
    # Every button in the rows of a group, from top to bottom.
    param($Panel)
    foreach ($row in $Panel.Children) { if ($row.Child -is [Windows.Controls.DockPanel]) { $row.Child.Children[0].Children } }
}

function Set-BackupFocus {
    # After a row is gone or its buttons are: to the one that took its place.
    param($Panel, [int] $Index)
    $Panel.UpdateLayout()
    $buttons = @(Get-RowButtons $Panel)
    if ($Ui.Page -ne 'backups') { return }
    if ($buttons) { [void]$buttons[[Math]::Max(0, [Math]::Min($Index, $buttons.Count - 1))].Focus() } else { [void]$Ui.BackupScroll.Focus() }
}

function Set-GroupRows {
    # New rows for a group; the keyboard stays on the same button.
    param($Panel, [object[]] $Roots)
    $focused = $null
    $at = 0
    if ($Panel.IsKeyboardFocusWithin) {
        $focused = [Windows.Input.Keyboard]::FocusedElement
        $at = [Array]::IndexOf(@(Get-RowButtons $Panel), $focused)
    }
    Set-PanelRows $Panel $Roots
    if (-not $focused -or $focused.IsKeyboardFocused) { return }
    $same = @(Get-RowButtons $Panel | Where-Object { $_.Tag -eq $focused.Tag })[0]
    if ($same) { $Panel.UpdateLayout(); [void]$same.Focus() } else { Set-BackupFocus $Panel $at }
}

function Set-BackupTweakRow {
    param([hashtable] $Record)
    $backup = $Record.Backup
    if (-not $backup) { return }
    $title = Get-RecordTitle $Record
    $time = Get-MomentText $Record.Started
    $about = "$title, $time"
    $buttons = @(
        # The record alone may promise more than the PC still allows.
        if ($backup.State -eq 'restorable' -and (-not $Record.Preview -or $Record.Sum.UndoTweaks)) {
            , @((Get-Text 'Restore'), 'arrow-undo', "restore|$($Record.Id)", $about)
        }
        , @((Get-Text 'Delete'), 'delete', "delete|$($Record.Id)", $about))
    $facts = @($time
        if ($backup.State -ne 'unreadable') { Get-CountText $backup.Tweaks 'tweak' }
        if ($backup.State -eq 'restored') { Get-Text 'already restored' }
        elseif ($buttons.Count -eq 1 -and $backup.State -ne 'unreadable') { Get-Text 'nothing to restore' })
    $Ui.BackupRows[$Record.Id] = New-BackupRow 'options' $title ($facts -join ', ') $buttons
}

function Update-BackupTweaks {
    if (-not $Ui.BackupTweaks) { return }
    $roots = @(foreach ($record in Get-ShownRecords) {
        if (-not $record.Backup) { continue }
        if (-not $Ui.BackupRows[$record.Id]) { Set-BackupTweakRow $record }
        $Ui.BackupRows[$record.Id]
    })
    if (-not $roots) { $roots = @(New-BackupNote $(if (Test-RecordsLoading) { Get-Text 'Loading' } else { Get-Text 'No tweak was changed yet.' })) }
    Set-GroupRows $Ui.BackupTweaks $roots
}

function Update-BackupPoints {
    $Ui.HomeDue = $true
    $points = $Ui.Points
    $rows = @(foreach ($point in $points.Items) {
        $name = if ($point.Name) { $point.Name } else { [string]$point.Sequence }
        New-BackupRow 'shield-checkmark' $name (Get-MomentText $point.Created)
    })
    if (-not $rows) {
        $rows = @(New-BackupNote $(
            if (-not $points) { if ($Ui.Running) { Get-Text 'This is read after the run.' } else { Get-Text 'Loading' } }
            else {
                switch ($points.Error) {
                    ''       { Get-Text 'There is no restore point yet.' }
                    'off'    { Get-Text 'System protection is off, so Windows creates none.' }
                    'denied' { Get-Text 'Windows shows them only to an administrator.' }
                    default  { Get-Text 'Windows did not list them: {0}' $points.Error }
                }
            }))
    }
    Set-GroupRows $Ui.BackupPoints $rows
    $Ui.BtnSystemRestore.Visibility = if ($points.Items) { 'Visible' } else { 'Collapsed' }
}

function Get-SizeText {
    param($Bytes)
    if ($null -eq $Bytes) { return Get-Text 'unknown size' }
    $unit = if ($Bytes -ge 1GB) { 'GB' } elseif ($Bytes -ge 1MB) { 'MB' } else { 'KB' }
    $number = [Math]::Max(0.1, $Bytes / "1$unit")
    $number.ToString($(if ($number -ge 10) { '0' } else { '0.#' }), [Globalization.CultureInfo]::GetCultureInfo($TextState.Language)) + " $unit"
}

function Get-FileTitle {
    param([hashtable] $File)
    if ($File.Kind -eq 'drivers') { Get-Text 'Drivers' } else { Get-Text 'App list' }
}

function Update-BackupFiles {
    $Ui.HomeDue = $true
    $rows = @(for ($i = 0; $i -lt @($Ui.Files).Count; $i++) {
        $file = @($Ui.Files)[$i]
        if (-not $file) { continue }
        $drivers = $file.Kind -eq 'drivers'
        $title = Get-FileTitle $file
        $day = Get-DayText $file.Created
        $icon = if ($drivers) { 'archive' } else { 'document-text' }
        if ($Ui.FileJobs[$file.Path]) { New-BackupRow $icon $title (Get-Text 'Deleting'); continue }
        $facts = @($day
            if ($file.Computer -ne $env:COMPUTERNAME) { Get-ShownText $file.Computer }
            if ($file.State -ne 'ok') { Get-Text 'cannot be read' }
            elseif ($drivers) { (Get-PluralText $file.Packages 'package' 'packages'), (Get-SizeText $file.Bytes) }
            else { (Get-PluralText $file.Packages 'program' 'programs'), (Get-PluralText $file.Known '{0} is in the catalog' '{0} are in the catalog') })
        $about = "$title, $($facts[0..([Math]::Min(1, $facts.Count - 1))] -join ', ')"
        New-BackupRow $icon $title ($facts -join ', ') @(
            if ($drivers) { , @((Get-Text 'Open folder'), 'folder-open', "open|$i", $about) }
            elseif ($file.State -eq 'ok' -and $file.Known) { , @((Get-Text 'Install again'), 'add', "again|$i", $about) }
            , @((Get-Text 'Delete'), 'delete', "delete|$i", $about))
    })
    if (-not $rows) {
        $rows = @(New-BackupNote $(
            if ($null -ne $Ui.Files) { Get-Text 'Nothing was saved yet. The buttons above add it to the plan.' }
            elseif ($Ui.Running) { Get-Text 'This is read after the run.' } else { Get-Text 'Loading' }))
    }
    Set-GroupRows $Ui.BackupFiles $rows
}

function Update-BackupHead {
    # What a run would save, as in the lists: pressed when it is planned.
    $labels = @{ BtnAddPoint = (Get-Text 'Restore point'); BtnAddDrivers = (Get-Text 'Drivers'); BtnAddList = (Get-Text 'App list') }
    foreach ($name in $BackupScripts.Keys) {
        $button = $Ui[$name]
        $item = Get-CatalogEntry 'scripts' $BackupScripts[$name]
        $button.Visibility = if ($item) { 'Visible' } else { 'Collapsed' }
        $planned = [bool]$Ui.PlanSteps["scripts:$($BackupScripts[$name])"]
        $button.Content = $labels[$name]
        $button.Tag = if ($planned) { 'planned' }
        $button.IsEnabled = -not $Ui.Running
        $verb = Get-Text 'Run'
        $button.ToolTip = if ($planned) { Get-Text 'In plan: {0}. Click to take it out.' $verb } else { Get-Text 'Add to plan: {0}' $verb }
        [Windows.Automation.AutomationProperties]::SetName($button, $(
            if ($planned) { Get-Text '{0}: in plan, {1}' $labels[$name] $verb } else { Get-Text '{0}: {1}, add to plan' $labels[$name] $verb }))
    }
}

function Update-BackupPage {
    Update-BackupHead
    Update-BackupTweaks
    Update-BackupPoints
    Update-BackupFiles
    Update-BackupError
}

# --- what went wrong ---------------------------------------------------------

function Convert-BackupError {
    # The sentences of 62-Backups.ps1 in the window's language. What Windows
    # itself said is shown as it is.
    param([string] $Text)
    switch -Regex ($Text) {
        '^This is not a history entry$'                { return Get-Text 'This is not a history entry' }
        '^This history entry was deleted$'             { return Get-Text 'This history entry was deleted' }
        '^The history could not be read$'              { return Get-Text 'The history could not be read' }
        '^A dry run changes nothing$'                  { return Get-Text 'A dry run changes nothing' }
        '^Another Toolbox operation is running$'       { return Get-Text 'Another Toolbox operation is running' }
        '^The history is behind a link$'               { return Get-Text 'The history is behind a link' }
        '^This is not a file that Toolbox saved$'      { return Get-Text 'This is not a file that Toolbox saved' }
        '^Another program is using it$'                { return Get-Text 'Another program is using it' }
        '^Windows did not delete it \(code (-?\d+)\)$' { return Get-Text 'Windows did not delete it (code {0})' $Matches[1] }
        '^Its size could not be read, so it is not certain that the Recycle Bin takes it$' {
            return Get-Text 'Its size could not be read, so it is not certain that the Recycle Bin takes it' }
        '^The Recycle Bin is switched off$'            { return Get-Text 'The Recycle Bin is switched off' }
        '^The Recycle Bin of this drive could not be checked$' { return Get-Text 'The Recycle Bin of this drive could not be checked' }
        '^It is too big for the Recycle Bin$'          { return Get-Text 'It is too big for the Recycle Bin' }
    }
    Get-ShownText $Text 300
}

function Set-BackupError {
    # -Name says what it is about; without an error the box goes away.
    param([string] $Name, [string] $Problem)
    $Ui.BackupError = if ($Problem) { @{ Name = $Name; Problem = $Problem } }
    Update-BackupError
    if ($Problem) { $Ui.BackupScroll.ScrollToTop() }
}

function Update-BackupError {
    $problem = $Ui.BackupError
    $Ui.BackupErrorBox.Visibility = if ($problem) { 'Visible' } else { 'Collapsed' }
    if (-not $problem) { return }
    $text = Convert-BackupError $problem.Problem
    $Ui.BackupErrorText.Text = if ($problem.Name) { '{0}: {1}' -f $problem.Name, $text } else { $text }
}

# --- the restore panel -------------------------------------------------------

function Open-BackupRestore {
    # The Backups page with the panel of one operation. For other pages too.
    param([string] $Id)
    if (-not (Test-OperationId $Id)) { return }
    $Ui.BackupId = $Id
    $Ui.BackupReady = $false
    $Ui.BackupOff = @{}
    Set-BackupError
    # The PC may have changed since it was last looked at.
    if ($Ui.Records[$Id]) { $Ui.Records[$Id].Key = '' }
    Stop-RecordQuery
    $Ui.RecordsDue = $Ui.RecordsLook = $true
    Show-Page 'backups'
    $Ui.BackupPane.Visibility = 'Visible'
    Set-BackupLayout
    Update-BackupPanel
    $Ui.Tabs.UpdateLayout()
    [void](Get-PanelClose).Focus()
}

function Get-PanelClose { $Ui.BackupPanel.Children[0].Children[0] }

function Close-BackupRestore {
    if (-not $Ui.BackupId) { return }
    $id = $Ui.BackupId
    $focus = $Ui.BackupPane.IsKeyboardFocusWithin
    $Ui.BackupId = $null
    $Ui.BackupPane.Visibility = 'Collapsed'
    $Ui.BackupPanel.Children.Clear()
    Set-BackupLayout
    if (-not $focus) { return }
    # The keyboard goes back to the row it came from.
    $button = @(Get-RowButtons $Ui.BackupTweaks | Where-Object { $_.Tag -like "*|$id" })[0]
    if ($button) { [void]$button.Focus() } else { [void]$Ui.BackupScroll.Focus() }
}

function Set-BackupLayout {
    # The panel stands beside the lists, or on top of them when there is no room.
    # The keyboard then does not go to what it covers.
    if (-not $Ui.BackupPane) { return }
    $over = $Ui.Width - $Ui.NavColumn.Width.Value -lt 950
    [Windows.Controls.Grid]::SetColumn($Ui.BackupPane, [int](-not $over))
    [Windows.Controls.Grid]::SetColumnSpan($Ui.BackupPane, $(if ($over) { 2 } else { 1 }))
    [Windows.Input.KeyboardNavigation]::SetTabNavigation($Ui.BackupScroll, $(if ($over -and $Ui.BackupId) { 'None' } else { 'Continue' }))
}

function Get-PreviewReason {
    # Why a tweak cannot be restored.
    param([string] $State)
    switch ($State) {
        'changed'   { Get-Text 'changed later, stays' }
        'same'      { Get-Text 'already as before' }
        'restored'  { Get-Text 'already restored' }
        'otheruser' { Get-Text 'set by another account' }
        'nothing'   { Get-Text 'had no effect' }
        default     { Get-Text 'state unknown' }
    }
}

function Get-RestoreIndexes {
    # The ticked tweaks that can be restored, as numbers of the run's actions.
    $preview = $Ui.Records[$Ui.BackupId].Preview
    @($preview | Where-Object { $_.State -eq 'restorable' -and $_.Kind -in 'tweak', 'untweak', 'revert' -and -not $Ui.BackupOff[$_.Index] } |
        ForEach-Object { [int]$_.Index })
}

function Update-RestoreButton {
    $n = if ($Ui.BackupReady) { @(Get-RestoreIndexes).Count } else { 0 }
    $Ui.BtnBackupRestore.Content = if ($n) { Get-PluralText $n 'Restore {0} tweak' 'Restore {0} tweaks' } else { Get-Text 'Restore' }
    $Ui.BtnBackupRestore.IsEnabled = $n -and -not $Ui.Running
}

function Update-BackupPanel {
    if (-not $Ui.BackupId) { return }
    $record = $Ui.Records[$Ui.BackupId]
    $panel = $Ui.BackupPanel
    $focused = if ($panel.IsKeyboardFocusWithin) { [Windows.Input.Keyboard]::FocusedElement.Tag }
    $panel.Children.Clear()

    $head = New-Object Windows.Controls.DockPanel
    $head.Margin = '0,0,0,10'
    $close = New-IconButton (New-Object Windows.Controls.Button) 'close' (Get-Text 'Close') 'dismiss' 'Muted'
    [Windows.Controls.DockPanel]::SetDock($close, 'Right')
    [void]$head.Children.Add($close)
    $names = New-Object Windows.Controls.StackPanel
    $name = if ($record) { Get-RecordTitle $record } else { Get-Text 'Restore' }
    $title = New-Text $name 18
    $title.FontWeight = 'SemiBold'
    [void]$names.Children.Add($title)
    if ($record.Started) { [void]$names.Children.Add((New-Text (Get-Text 'Back to the state before {0}' (Get-MomentText $record.Started)) 13 'Muted')) }
    [void]$head.Children.Add($names)
    [void]$panel.Children.Add($head)
    [Windows.Automation.AutomationProperties]::SetName($Ui.BackupPane, $name)

    if (-not $Ui.BackupReady) {
        [void]$panel.Children.Add((New-Text $(if ($Ui.Running) { Get-Text 'This is read after the run.' } else { Get-Text 'Checking' }) 14 'Muted'))
    } elseif ($record.Op.unreadable) {
        [void]$panel.Children.Add((New-Text (Get-RecordText $record) 14 'Muted'))
    } else {
        $tweaks = @($record.Preview | Where-Object { $_.Kind -in 'tweak', 'untweak', 'revert' })
        foreach ($entry in $tweaks) { [void]$panel.Children.Add((New-RestoreLine $entry)) }
        if (-not @($tweaks | Where-Object { $_.State -eq 'restorable' }).Count) {
            $none = New-Text (Get-Text 'Nothing left to restore') 14 'Muted'
            $none.Margin = '0,12,0,0'
            [void]$panel.Children.Add($none)
        }
    }
    Update-RestoreButton
    if ($null -ne $focused) {
        $panel.UpdateLayout()
        $box = @($panel.Children | Where-Object { $_ -is [Windows.Controls.Grid] } | ForEach-Object { $_.Children[0] } |
            Where-Object { $_.IsEnabled -and "$($_.Tag)" -eq "$focused" })[0]
        if ($box) { [void]$box.Focus() } else { [void]$close.Focus() }
    }
}

function New-RestoreLine {
    # A tweak with its box and "now -> before", or why it stays.
    param([hashtable] $Entry)
    $item = Get-CatalogEntry 'tweaks' ([string]$Entry.Item.id)
    $words = if ($item) { $item } else { @{} }   # without its own words: On, Off
    $name = Get-ActionName @{ kind = 'tweak'; item = $Entry.Item }
    $can = $Entry.State -eq 'restorable'
    $line = New-Object Windows.Controls.Grid
    $line.Margin = '0,3,0,3'
    foreach ($width in 1.35, 1) {
        $column = New-Object Windows.Controls.ColumnDefinition
        $column.Width = [Windows.GridLength]::new($width, 'Star')
        $line.ColumnDefinitions.Add($column)
    }
    $about = if (-not $can) { Get-PreviewReason $Entry.State }
             elseif ($Entry.After -ne $Entry.Before) {
                 '{0} {1} {2}' -f (Get-StateWord $words $Entry.After), [char]0x2192, (Get-StateWord $words $Entry.Before)
             }
    if ($can -and $Entry.Partly) { $about = "$about`n$(Get-Text 'only a part can be put back')".Trim() }
    $box = New-Object Windows.Controls.CheckBox
    $box.Content = New-Text $name
    $box.Tag = [int]$Entry.Index
    $box.IsChecked = $can -and -not $Ui.BackupOff[[int]$Entry.Index]
    $box.IsEnabled = $can -and -not $Ui.Running
    [Windows.Automation.AutomationProperties]::SetName($box, $(if ($about) { "$name, $($about -replace "`n", ', ')" } else { $name }))
    [void]$line.Children.Add($box)
    if ($about) {
        $text = New-Text $about 13 'Muted'
        $text.TextAlignment = 'Right'
        $text.VerticalAlignment = 'Center'
        $text.Margin = '10,0,0,0'
        [Windows.Controls.Grid]::SetColumn($text, 1)
        [void]$line.Children.Add($text)
    }
    $line
}

function Start-BackupRestore {
    if ($Ui.Running -or -not $Ui.BackupReady) { return }
    $only = @(Get-RestoreIndexes)
    if ($only) { Start-GuiPlan -Parameters @{ Restore = @{ Id = $Ui.BackupId; Apps = $false; Only = $only } } }
}

# --- deleting ----------------------------------------------------------------

function Request-BackupDelete {
    # What: 'record' with an operation id, or 'file' with an entry of the list.
    param([string] $What, $Entry, [string] $Name)
    if ($Ui.Running) { return }
    $from = [Windows.Input.Keyboard]::FocusedElement
    $panel = if ($What -eq 'record') { $Ui.BackupTweaks } else { $Ui.BackupFiles }
    $Ui.PlanAsk = @{ Kind = 'delete'; What = $What; Entry = $Entry; Name = $Name; From = $from
                     Index = [Array]::IndexOf(@(Get-RowButtons $panel), $from) }
    Update-PlanAsk
    [void]$Ui.BtnAskKeep.Focus()
}

function Get-DeleteText {
    param([hashtable] $Ask)
    $text = if ($Ask.What -eq 'file') { Get-Text 'It goes to the Recycle Bin.' }
            else { Get-Text 'This also removes it from History. The tweaks of this run can then no longer be restored from here; Undo on the System tweaks page still works.' }
    (Get-Text 'Delete {0}?' $Ask.Name) + ' ' + $text
}

function Remove-BackupEntry {
    # The question was answered with yes.
    param([hashtable] $Ask)
    $Ui.PlanAsk = $null
    Update-PlanAsk
    if ($Ui.Running) { return }
    Set-BackupError
    if ($Ask.What -eq 'record') {
        $result = Remove-HistoryEntry $Ask.Entry
        if ($result.Ok) {
            if ($Ui.BackupId -eq $Ask.Entry) { Close-BackupRestore }
            Remove-Record $Ask.Entry
            $Ui.RecordsDue = $true   # an older one may take its place
            Update-BackupTweaks
        } else { Set-BackupError $Ask.Name $result.Error }
        Set-BackupFocus $Ui.BackupTweaks $Ask.Index
        return
    }
    $path = $Ask.Entry.Path
    if (-not $Ui.FileJobs[$path]) {
        Stop-FileQuery   # it may be counting that very folder
        $job = Start-FileDelete $path
        $job.Name = $Ask.Name
        $Ui.FileJobs[$path] = $job
    }
    Update-BackupFiles
    Set-BackupFocus $Ui.BackupFiles $Ask.Index
}

function Start-FileDelete {
    param([string] $Path)
    Start-BackupShell -Values @{ Path = $Path } -Body 'Remove-SavedFile $Values.Path'
}

# --- events ------------------------------------------------------------------

function Add-FileList {
    # The programs of a saved list that the catalog has and the PC does not.
    param([hashtable] $File)
    $found = Get-AppListSteps $File $Toolbox.Manifest.apps -Reinstall:(Test-ReinstallLists)
    $name = '{0}, {1}' -f (Get-FileTitle $File), (Get-DayText $File.Created)
    Add-GuiSteps $found.Steps -Note @{ Kind = 'list'; Values = $name, $found.Steps.Count, $found.Installed, $found.Unknown.Count }
    Show-Page 'plan'
    Set-PlanFocus
}

function Invoke-BackupAction {
    # A button of a row. Tag: "<command>|<operation id, or number of the file>".
    param([string] $Tag)
    $command, $key = $Tag -split '\|'
    if ($Ui.Running -and $command -ne 'open') { return }
    if (Test-OperationId $key) {
        if ($command -eq 'restore') { Open-BackupRestore $key; return }
        $record = $Ui.Records[$key]
        if ($record) { Request-BackupDelete 'record' $key ('{0}, {1}' -f (Get-RecordTitle $record), (Get-MomentText $record.Started)) }
        return
    }
    $file = @($Ui.Files)[[int]$key]
    if (-not $file) { return }
    $name = '{0}, {1}' -f (Get-FileTitle $file), (Get-DayText $file.Created)
    switch ($command) {
        'open'   { $result = Open-SavedFolder $file.Path; Set-BackupError $name $result.Error }
        'again'  { Add-FileList $file }
        'delete' { Request-BackupDelete 'file' $file $name }
    }
}

function Register-BackupEvents {
    $click = [Windows.Controls.Primitives.ButtonBase]::ClickEvent
    foreach ($name in 'BackupTweaks', 'BackupFiles') {
        $Ui[$name].AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Invoke-BackupAction ([string]$e.OriginalSource.Tag) })
    }
    foreach ($name in $BackupScripts.Keys) {
        $Ui[$name].Add_Click({
            param($button)
            $item = Get-CatalogEntry 'scripts' $BackupScripts[$button.Name]
            if ($item) { Switch-PlanAction 'script' $item }
        })
    }
    $Ui.BackupPanel.AddHandler($click, [Windows.RoutedEventHandler]{
        param($panel, $e)
        if ("$($e.OriginalSource.Tag)" -eq 'close') { Close-BackupRestore }
    })
    # Not Click: screen readers tick a box without one.
    foreach ($toggle in [Windows.Controls.Primitives.ToggleButton]::CheckedEvent,
                        [Windows.Controls.Primitives.ToggleButton]::UncheckedEvent) {
        $Ui.BackupPanel.AddHandler($toggle, [Windows.RoutedEventHandler]{
            param($panel, $e)
            $Ui.BackupOff[[int]$e.OriginalSource.Tag] = -not $e.OriginalSource.IsChecked
            Update-RestoreButton
        })
    }
    $Ui.BtnBackupRestore.Add_Click({ Start-BackupRestore })
    $Ui.BtnBackupOlder.Add_Click({   Show-OlderRecords })
    $Ui.BtnSystemRestore.Add_Click({ $result = Open-SystemRestore; Set-BackupError (Get-Text 'Windows restore points') $result.Error })
    # After the question in the strip, which was registered before.
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if ($e.Key -eq 'Escape' -and $Ui.BackupId -and $Ui.Page -eq 'backups') { Close-BackupRestore; $e.Handled = $true }
    })
}
