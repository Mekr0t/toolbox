# =============================================================================
#  Toolbox :: History page, and the records it shares with the Backups page
# =============================================================================
# Reading a record takes about 50 ms and comparing it with the PC half a second,
# so both happen in one runspace, newest first. $Ui.Records keeps what is known,
# by id: @{ Id; Stamp; Op; Started; Status; Backup; Apps; Tweaks; Sum; Preview;
# Key }. Preview and the undo numbers of Sum are missing until the PC was looked
# at; Key is what that look depended on, so that only what may have changed is
# looked at again.

$RecordStep = 50   # so many are shown, and so many more with "Show older"

# --- for the runspace, with $PreviewQueryFunctions ---------------------------

function Read-HistoryRecord {
    # Never throws: a file that cannot be read becomes a record that says so.
    param([string] $Id, [string] $Stamp)
    $record = @{ Id = $Id; Stamp = $Stamp; Status = ''; Apps = @(); Tweaks = $false; Preview = $null; Key = '' }
    try {
        $op = Read-Operation $Id
        $undo = @($op.actions | Where-Object { Test-ActionRestorable $_ })
        $record.Apps = @($undo | Where-Object { $_.kind -in 'install', 'uninstall' } | ForEach-Object { [string]$_.item.id })
        $record.Tweaks = $undo.Count -gt $record.Apps.Count
        $record.Status = Get-OperationStatus $op
        # The numbers that need no look at the PC.
        $record.Sum = Get-HistorySummary $op @($op.actions | ForEach-Object {
            @{ Kind = [string]$_.kind; Item = $_.item; State = $(if ($_.restored) { 'restored' }) }
        })
    } catch {
        $op = @{ id = $Id; unreadable = $true; reason = [string]$_.Exception.Message }
        $record.Sum = Get-HistorySummary $op
    }
    $record.Op = $op
    $record.Started = Get-OperationStart $op
    $record.Backup = Get-TweakBackupList $op
    $record
}

function Get-RecordKey {
    # -Epoch changes when a run may have changed tweaks.
    param([hashtable] $Record, [hashtable] $ById, [int] $Epoch)
    $parts = @('looked'; if ($Record.Tweaks) { $Epoch }
        foreach ($id in $Record.Apps) {
            $app = $ById[$id]
            '{0}={1}' -f $id, $(if ($app -and $app.ContainsKey('installed')) { Test-PlanAppPresent $app } else { '?' })
        })
    $parts -join '|'
}

$RecordQueryBody = @'
$byId = Get-PlanAppIndex $Apps
$records = foreach ($work in $Works) {
    if ($State.Stop) { return }
    $record = $work.Record
    if (-not $record) {
        $record = Read-HistoryRecord $work.Id $work.Stamp
        $State.Found.Enqueue(@{ Record = $record })
    }
    $record
}
if (-not $State.Look) { return }   # not beside a run
foreach ($record in $records) {
    if ($State.Stop) { return }
    $key = Get-RecordKey $record $byId $Epoch
    if ($record.Key -ceq $key -or $record.Op.unreadable) { continue }
    $preview = @(Get-RestorePreview $record.Op -Apps $Apps)
    $State.Found.Enqueue(@{ Id = $record.Id; Key = $key; Preview = $preview; Sum = Get-HistorySummary $record.Op $preview })
}
'@

# --- the query ---------------------------------------------------------------

function Reset-Records {
    # Before the first page of a new window.
    $Ui.Records = @{}
    $Ui.RecordIds = @()
    $Ui.RecordMost = $RecordStep
    $Ui.RecordEpoch = 0
    $Ui.HistoryRows = @{}
    $Ui.ActionsWidth = [double]::PositiveInfinity
    $Ui.HistoryOpen = @{}
    $Ui.BackupRows = @{}
    $Ui.BackupOff = @{}
    $Ui.FileJobs = @{}
}

function Update-HistoryList {
    # A run ended: every record is looked at again, once a page shows them.
    $Ui.RecordEpoch++
    $Ui.RecordsDue = $Ui.RecordsLook = $Ui.FilesDue = $true
}

function Get-RecordFiles {
    # The names of all records, newest first. An id starts with its local time.
    if (-not [IO.Directory]::Exists($Toolbox.HistoryDir)) { return }
    $files = [string[]]@([IO.Directory]::GetFiles($Toolbox.HistoryDir, '*.json') -match '\\\d{8}-\d{6}-[0-9a-f]{4}\.json\z')
    [Array]::Sort($files, [StringComparer]::OrdinalIgnoreCase)
    [Array]::Reverse($files)
    $files
}

function Start-RecordQuery {
    $Ui.RecordsDue = $false
    $files = @(Get-RecordFiles)
    $Ui.RecordTotal = $files.Count
    $names = @($files | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
    foreach ($id in @($Ui.Records.Keys)) { if ($names -notcontains $id) { Remove-Record $id } }
    if ($Ui.BackupId -and $names -notcontains $Ui.BackupId) {
        Close-BackupRestore
        Set-BackupError '' 'This history entry was deleted'
    }
    $newest = [string]@($Ui.RecordIds)[0]
    $Ui.RecordIds = @($names | Select-Object -First $Ui.RecordMost)
    # What the panel waits for comes first, however old it is.
    $wanted = @(if ($Ui.BackupId) { $Ui.BackupId }) + @($Ui.RecordIds | Where-Object { $_ -ne $Ui.BackupId })
    $works = @(foreach ($id in $wanted) {
        $file = [IO.FileInfo]::new((Join-Path $Toolbox.HistoryDir "$id.json"))
        $stamp = if ($file.Exists) { '{0}-{1}' -f $file.LastWriteTimeUtc.Ticks, $file.Length }
        $record = $Ui.Records[$id]
        # Another Toolbox did something: it may have changed what older runs did.
        if ($newest -and ($(if ($record) { $record.Stamp -ne $stamp } else { $id -gt $newest })) -and -not $Ui.RecordsLook) {
            $Ui.RecordEpoch++
            $Ui.RecordsLook = $true
        }
        @{ Id = $id; Stamp = $stamp; Record = $(if ($record -and $record.Stamp -eq $stamp) { $record }) }
    })
    $look = [bool]$Ui.RecordsLook -and -not $Ui.Running
    if ($look -or @($works | Where-Object { -not $_.Record }).Count) {
        if ($look) { $Ui.RecordsLook = $false }
        $state = [hashtable]::Synchronized(@{ Stop = $false; Process = $null; Kind = 'records'; Look = -not $Ui.Running
                                              Found = [Collections.Concurrent.ConcurrentQueue[object]]::new() })
        $names = $PreviewQueryFunctions + 'Read-HistoryRecord', 'Get-RecordKey'
        $prelude = ($names | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
        $shell = [powershell]::Create()
        [void]$shell.AddScript("param(`$State, `$Toolbox, `$Works, `$Apps, `$Epoch)`n`$ErrorActionPreference = 'Stop'`n$prelude`n$RecordQueryBody").
            AddArgument($state).AddArgument($Toolbox).AddArgument($works).AddArgument(@($Toolbox.Manifest.apps)).
            AddArgument($Ui.RecordEpoch)
        $Ui.RecordQuery = @{ State = $state; Shell = $shell; Handle = $shell.BeginInvoke() }
    }
    Update-HistoryPage
    Update-BackupTweaks
}

function Stop-RecordQuery {
    # What it has not handed over yet is asked for again.
    if (-not $Ui.RecordQuery) { return }
    Stop-UpdateQuery $Ui.RecordQuery
    $Ui.RecordQuery = $null
    $Ui.RecordsDue = $Ui.RecordsLook = $true
}

function Step-RecordQuery {
    # Called by the heartbeat. Never waits, and leaves the window time to paint.
    $query = $Ui.RecordQuery
    if (-not $query) {
        if ($Ui.RecordsDue -and $Ui.Page -in 'history', 'backups' -and -not $Sync.StoppedQueries) { Start-RecordQuery }
        return
    }
    $ended = $query.Handle.IsCompleted   # read first: after it the queue is final
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $found = $null
    $any = $false
    while ($watch.ElapsedMilliseconds -lt 40 -and $query.State.Found.TryDequeue([ref]$found)) {
        $any = $true
        if ($found.Record) { $record = $found.Record; $Ui.Records[$record.Id] = $record }
        else {
            $record = $Ui.Records[$found.Id]
            if (-not $record) { continue }   # deleted meanwhile
            foreach ($name in 'Key', 'Preview', 'Sum') { $record[$name] = $found[$name] }
        }
        if ($Ui.RecordIds -contains $record.Id) { Set-HistoryRow $record; Set-BackupTweakRow $record }
        if ($record.Id -eq $Ui.BackupId) { $Ui.BackupReady = [bool]($record.Key -or $record.Op.unreadable); Update-BackupPanel }
    }
    if ($ended -and $query.State.Found.IsEmpty) {
        try { [void]$query.Shell.EndInvoke($query.Handle) }
        catch { Add-LogLine 'warn' "History: $($_.Exception.GetBaseException().Message)" }
        $query.Shell.Dispose()
        $Ui.RecordQuery = $null
        $any = $true
        if ($Ui.BackupId -and -not $Ui.BackupReady -and $query.State.Look) {
            Close-BackupRestore
            Set-BackupError '' 'The history could not be read'
        }
    }
    if ($any) { Update-HistoryPage; Update-BackupTweaks }
}

function Remove-Record {
    param([string] $Id)
    foreach ($table in $Ui.Records, $Ui.HistoryRows, $Ui.HistoryOpen, $Ui.BackupRows) { $table.Remove($Id) }
    $Ui.RecordIds = @($Ui.RecordIds | Where-Object { $_ -ne $Id })
}

function Get-ShownRecords {
    # Newest first; the clock of the PC may have gone back since an id was made.
    @($Ui.RecordIds | ForEach-Object { $Ui.Records[$_] } | Where-Object { $_ } |
        Sort-Object { if ($_.Started) { $_.Started } else { [DateTime]::MinValue } }, { $_.Id } -Descending)
}

function Test-RecordsLoading {
    if (-not $Ui.RecordsDue -and -not $Ui.RecordQuery) { return $false }
    $null -eq $Ui.RecordTotal -or @($Ui.RecordIds | Where-Object { -not $Ui.Records[$_] }).Count -gt 0
}

function Show-OlderRecords {
    $Ui.RecordMost += $RecordStep
    $Ui.RecordsDue = $true
    Step-RecordQuery
}

function Open-RecordPage {
    # Files that changed are noticed here; texts such as "today" get old.
    param([string] $Page)
    $Ui.RecordsDue = $true
    if ($Page -eq 'backups') { $Ui.FilesDue = $true }
    if ($Ui.RecordDay -and $Ui.RecordDay -ne [DateTime]::Today) { Update-RecordPages }
    else { Update-HistoryPage; Update-BackupPage }
    $Ui.RecordDay = [DateTime]::Today
}

function Update-RecordPages {
    # Both pages again in the current language. What is open stays open.
    if (-not $Ui.Records) { return }
    $Ui.BackupRows = @{}
    foreach ($record in Get-ShownRecords) { Set-HistoryRow $record }
    Update-HistoryPage
    Update-BackupPage
    Update-BackupPanel
}

function Set-RecordLocks {
    # A run locks what would change something, not what only shows it.
    if (-not $Ui.HistoryRows) { return }
    foreach ($row in $Ui.HistoryRows.Values) { $row.Actions.IsEnabled = -not $Ui.Running }
    foreach ($panel in $Ui.BackupTweaks, $Ui.BackupFiles) {
        foreach ($button in Get-RowButtons $panel) { $button.IsEnabled = -not $Ui.Running -or $button.Tag -like 'open|*' }
    }
    $Ui.BtnSystemRestore.IsEnabled = -not $Ui.Running
    Update-BackupHead
    if ($Ui.BackupId) { Update-BackupPanel }
}

# --- words -------------------------------------------------------------------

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
        'restored'    { Get-Text 'restored' }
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

function Get-RecordTitle {
    param([hashtable] $Record)
    if ($Record.Op.unreadable) { return Get-Text '{0} - unreadable' $Record.Id }
    Get-ShownText (Get-OperationTitleText ([string]$Record.Op.title))
}

function Get-ActionName {
    # The history keeps the English name; the catalog has the translation.
    param([hashtable] $Action)
    $section = switch ($Action.kind) { { $_ -in 'install', 'uninstall', 'update' } { 'apps' } 'script' { 'scripts' } default { 'tweaks' } }
    $entry = Get-CatalogEntry $section ([string](Get-ItemProp $Action.item 'id' ''))
    if ($entry -and $TextState.Language -ne 'en') { return Get-ItemText $entry 'name' }
    Get-ShownText ([string](Get-ItemProp $Action.item 'name' '?'))
}

function Get-CatalogEntry {
    param([string] $Section, [string] $Id)
    if ($Id -and $Toolbox.Manifest) { @($Toolbox.Manifest[$Section]) | Where-Object { $_ -and $_.id -eq $Id } | Select-Object -First 1 }
}

function Get-DayText {
    param($Time)
    if ($Time -isnot [DateTime]) { return '' }
    $format = if ($TextState.Language -eq 'sk') { 'd. M. yyyy' } else { 'd MMM yyyy' }
    $Time.ToString($format, [Globalization.CultureInfo]::InvariantCulture)
}

function Get-MomentText {
    # "28 Dec 2026 14:32"
    param($Time)
    if ($Time -isnot [DateTime]) { return Get-Text 'Unknown' }
    '{0} {1:HH\:mm}' -f (Get-DayText $Time), $Time
}

function Get-FriendlyTime {
    param($Time)
    if ($Time -isnot [DateTime]) { return Get-Text 'Unknown' }
    $clock = '{0:HH\:mm}' -f $Time
    if ($Time.Date -eq [DateTime]::Today) { return Get-Text 'today {0}' $clock }
    if ($Time.Date -eq [DateTime]::Today.AddDays(-1)) { return Get-Text 'yesterday {0}' $clock }
    Get-DayText $Time
}

function Get-RecordState {
    # -> what the icon of the row says.
    param([hashtable] $Record)
    $sum = $Record.Sum
    if ($Record.Op.unreadable) { return 'unreadable' }
    if ($Record.Status -in 'running', 'cancelled', 'interrupted') { return $Record.Status }
    if ($sum.Failed) { return 'failed' }
    if ($sum.Tweaks -and $sum.RestoredTweaks -eq $sum.Tweaks -and -not $sum.Apps -and -not $sum.Scripts) { return 'restored' }
    'done'
}

$RecordLook = @{ unreadable = 'warning', 'Amber'; running = 'circle', 'Muted'; cancelled = 'subtract', 'Amber'; interrupted = 'warning', 'Amber'
                 failed = 'error-circle', 'Red'; restored = 'arrow-undo', 'Muted'; done = 'checkmark-circle', 'Ok' }

function Get-RecordText {
    # What the run did and what of it can still be undone, in whole sentences.
    param([hashtable] $Record)
    if ($Record.Op.unreadable) { return Get-Text 'The file is kept. {0}' (Get-ShownText $Record.Op.reason 300) }
    $sum = $Record.Sum
    $looked = [bool]$Record.Preview
    $undone = $sum.Tweaks -and $sum.RestoredTweaks -eq $sum.Tweaks
    $only = @('Tweaks', 'Apps', 'Scripts' | Where-Object { $sum[$_] })
    $lines = @(
        switch ($Record.Status) {
            'running'     { Get-Text 'Still running.' }
            'cancelled'   { Get-Text 'Cancelled before the end.' }
            'interrupted' { Get-Text 'Interrupted before the end.' }
        }
        if ($undone -and $only.Count -eq 1) { Get-PluralText $sum.Tweaks '{0} tweak, undone already.' '{0} tweaks, all undone already.' }
        elseif ($only) {
            $counts = @(
                if ($sum.Apps)    { Get-CountText $sum.Apps 'app' }
                if ($sum.Tweaks)  { Get-CountText $sum.Tweaks 'tweak' }
                if ($sum.Scripts) { Get-CountText $sum.Scripts 'script' }
                if ($sum.Failed) {
                    if ($only -eq 'Scripts') { Get-PluralText $sum.Failed '{0} script failed' '{0} scripts failed' }
                    else { Get-PluralText $sum.Failed '{0} failed' '{0} failed' }
                })
            ($counts -join ', ') + '.'
        } else { Get-Text 'It changed nothing.' }

        if ($undone -and $only.Count -gt 1) { Get-Text 'The tweaks are undone already.' }
        elseif ($looked -and $sum.Tweaks -and -not $undone) {
            $same = @($Record.Preview | Where-Object { $_.State -eq 'same' -and $_.Kind -in 'tweak', 'untweak', 'revert' }).Count
            $facts = @(
                if ($sum.UndoTweaks) { Get-PluralText $sum.UndoTweaks '{0} tweak can be undone' '{0} tweaks can be undone' }
                else { Get-Text 'No tweak can be undone' }
                if ($sum.ChangedTweaks)  { Get-PluralText $sum.ChangedTweaks 'one was changed later' '{0} were changed later' }
                if ($sum.RestoredTweaks) { Get-PluralText $sum.RestoredTweaks 'one is undone already' '{0} are undone already' }
                if ($same)               { Get-PluralText $same 'one is as before anyway' '{0} are as before anyway' })
            ($facts -join ', ') + '.'
        }
        if ($looked) {
            if ($sum.RemoveApps -and $sum.ReinstallApps) { Get-Text 'Installed apps can be uninstalled and removed ones installed again.' }
            elseif ($sum.RemoveApps)    { Get-Text 'Apps can only be uninstalled.' }
            elseif ($sum.ReinstallApps) { Get-Text 'Removed apps can be installed again.' }
        }
        if ($sum.Updates -and $sum.Scripts) { Get-Text 'Updates and scripts cannot be undone.' }
        elseif ($sum.Updates) { Get-Text 'Updates cannot be undone.' }
        elseif ($sum.Scripts) { Get-Text 'Scripts cannot be undone.' }
    )
    $lines -join ' '
}

# --- rows --------------------------------------------------------------------

$HistoryRowXaml = @'
<Border BorderBrush="{DynamicResource Line}">
  <StackPanel>
    <Grid MinHeight="80">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <ToggleButton Style="{DynamicResource ExpandButton}" Padding="18,11,16,11">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Path Stroke="{DynamicResource Muted}" StrokeThickness="1.3" Width="8" Height="9" Margin="0,0,14,0" VerticalAlignment="Center"/>
          <Viewbox Grid.Column="1" Width="20" Height="20" Margin="0,0,15,0" VerticalAlignment="Center"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
          <StackPanel Grid.Column="2" VerticalAlignment="Center">
            <TextBlock FontWeight="SemiBold" TextWrapping="Wrap"/>
            <TextBlock FontSize="13" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
            <TextBlock FontSize="13" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
          </StackPanel>
        </Grid>
      </ToggleButton>
      <WrapPanel Grid.Column="1" Margin="0,6,7,6" VerticalAlignment="Center"/>
    </Grid>
  </StackPanel>
</Border>
'@

function New-GlyphButton {
    # The text is a TextBlock, so an underscore in it is no access key.
    param([string] $Text, [string] $Icon, [string] $Tag, [string] $Name = $Text, [switch] $Primary)
    $button = New-Object Windows.Controls.Button
    $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, $(if ($Primary) { 'BtnPrimary' } else { 'Btn' }))
    $colour = if ($Primary) { 'OnBtn' } else { 'Fg' }
    $content = New-Object Windows.Controls.DockPanel
    $glyph = New-Glyph $Icon $colour 14
    $glyph.Margin = '0,0,8,0'
    [void]$content.Children.Add($glyph)
    [void]$content.Children.Add((New-Text $Text 13 $colour))
    $button.Content = $content
    $button.FontWeight = 'SemiBold'
    $button.Tag = $Tag
    [Windows.Automation.AutomationProperties]::SetName($button, $Name)
    $button
}

function Set-PanelRows {
    # The wanted rows in this order; one that is in place is not touched.
    param($Panel, [object[]] $Roots)
    $children = $Panel.Children
    $Roots = @($Roots | Where-Object { $_ })
    for ($i = 0; $i -lt $Roots.Count; $i++) {
        if ($i -lt $children.Count -and [object]::ReferenceEquals($children[$i], $Roots[$i])) { continue }
        $children.Remove($Roots[$i])
        $children.Insert($i, $Roots[$i])
    }
    if ($children.Count -gt $Roots.Count) { $children.RemoveRange($Roots.Count, $children.Count - $Roots.Count) }
    for ($i = 0; $i -lt $children.Count; $i++) { $children[$i].BorderThickness = [Windows.Thickness]::new(0, [int]($i -gt 0), 0, 0) }
}

function Set-HistoryRow {
    # Makes the row of a record, or brings the one there is up to date.
    param([hashtable] $Record)
    $row = $Ui.HistoryRows[$Record.Id]
    if (-not $row) {
        $root = [Windows.Markup.XamlReader]::Parse($HistoryRowXaml.Replace('<Border ', "<Border $XamlNamespaces "))
        $cells = $root.Child.Children[0].Children
        $parts = $cells[0].Content.Children
        $row = @{ Id = $Record.Id; Root = $root; Toggle = $cells[0]; Actions = $cells[1]; Chevron = $parts[0]; Icon = $parts[1].Child.Children[0]
                  Title = $parts[2].Children[0]; Time = $parts[2].Children[1]; Text = $parts[2].Children[2]; Detail = $null }
        $row.Toggle.Tag = $Record.Id
        $row.Toggle.IsChecked = [bool]$Ui.HistoryOpen[$Record.Id]
        $Ui.HistoryRows[$Record.Id] = $row
    }
    $state = Get-RecordState $Record
    Set-Glyph $row.Icon $RecordLook[$state][0] $RecordLook[$state][1]
    $row.Title.Text = Get-RecordTitle $Record
    $row.Time.Text = Get-FriendlyTime $Record.Started
    $row.Text.Text = Get-RecordText $Record
    $row.Root.IsEnabled = -not $Record.Op.unreadable
    $row.Root.Opacity = if ($Record.Op.unreadable) { 0.6 } else { 1 }
    $about = '{0}, {1}' -f $row.Title.Text, $row.Time.Text
    [Windows.Automation.AutomationProperties]::SetName($row.Toggle, $(
        if ($Record.Op.unreadable) { $about } else { '{0}, {1}. {2}' -f $about, (Get-StatusWord $state), $row.Text.Text }))

    $sum = $Record.Sum
    $buttons = @(
        if ($sum.UndoTweaks) { , @('undo', 'arrow-undo', (Get-PluralText $sum.UndoTweaks 'Undo {0} tweak' 'Undo {0} tweaks')) }
        if ($sum.RemoveApps.Count) { , @('uninstall', 'delete', (Get-PluralText $sum.RemoveApps.Count 'Uninstall {0} app' 'Uninstall {0} apps')) }
        if ($sum.ReinstallApps.Count) { , @('install', 'add', (Get-PluralText $sum.ReinstallApps.Count 'Install {0} app again' 'Install {0} apps again')) }
        # After a cancel also what was never reached.
        if ($sum.Retry -and $sum.Retry -eq $sum.Failed) { , @('retry', 'arrow-clockwise', (Get-PluralText $sum.Retry 'Retry {0} failed' 'Retry {0} failed')) }
        elseif ($sum.Retry) { , @('retry', 'arrow-clockwise', (Get-PluralText $sum.Retry 'Retry {0} unfinished' 'Retry {0} unfinished')) }
    )
    $focused = if ($row.Actions.IsKeyboardFocusWithin) { [Windows.Input.Keyboard]::FocusedElement.Tag }
    $row.Actions.Children.Clear()
    foreach ($entry in $buttons) {
        $button = New-GlyphButton $entry[2] $entry[1] "$($entry[0])|$($Record.Id)" "$($entry[2]): $about"
        $button.Margin = '0,4,8,4'
        [void]$row.Actions.Children.Add($button)
    }
    $row.Actions.MaxWidth = $Ui.ActionsWidth
    $row.Actions.IsEnabled = -not $Ui.Running
    if ($focused) {
        $row.Root.UpdateLayout()
        $again = @($row.Actions.Children | Where-Object { $_.Tag -eq $focused }) + $row.Toggle
        [void]$again[0].Focus()
    }
    Set-HistoryDetail $Record ([bool]$Ui.HistoryOpen[$Record.Id])
}

function Set-HistoryDetail {
    # The steps under an open row.
    param([hashtable] $Record, [bool] $Open)
    $row = $Ui.HistoryRows[$Record.Id]
    $row.Chevron.Data = [Windows.Media.Geometry]::Parse($(if ($Open) { 'M 0,2 L 4,6 L 8,2' } else { 'M 0,0 L 4,4 L 0,8' }))
    if ($row.Detail) { $row.Root.Child.Children.Remove($row.Detail); $row.Detail = $null }
    if (-not $Open -or $Record.Op.unreadable) { return }
    $row.Detail = New-Object Windows.Controls.StackPanel
    $row.Detail.Margin = '75,0,20,14'
    foreach ($action in @($Record.Op.actions)) { [void]$row.Detail.Children.Add((New-HistoryStep $Record $action)) }
    [void]$row.Root.Child.Children.Add($row.Detail)
}

function New-HistoryStep {
    # One step: what, how it ended and, when it failed, why.
    param([hashtable] $Record, [hashtable] $Action)
    $status = [string]$Action.status
    # What a run was at when it died, and what it never got to.
    if ($Record.Status -ne 'running') { if ($status -eq 'running') { $status = 'interrupted' } elseif ($status -eq 'pending') { $status = 'skipped' } }
    $words = @(if ($Action.reason -eq 'installed') { Get-Text 'already installed' } else { Get-StatusWord $status })
    if ($Action.restored) { $words += Get-Text 'restored' }
    if ($Action.reboot) { $words += Get-Text 'restart needed' }
    $colour = @{ ok = 'Ok'; failed = 'Red'; interrupted = 'Red'; running = 'Amber' }[$status]
    if (-not $colour) { $colour = 'Muted' }

    $stack = New-Object Windows.Controls.StackPanel
    $stack.Margin = '0,3,0,3'
    $line = New-Object Windows.Controls.DockPanel
    $tag = New-Text ($words -join ', ') 13 $colour
    $tag.Margin = '14,0,0,0'
    [Windows.Controls.DockPanel]::SetDock($tag, 'Right')
    [void]$line.Children.Add($tag)
    $label = '{0}: {1}' -f (Get-KindVerb ([string]$Action.kind)), (Get-ActionName $Action)
    if ($Action.versionBefore -and $Action.versionAfter) {
        $label += '  ({0} {1} {2})' -f $Action.versionBefore, [char]0x2192, $Action.versionAfter
    }
    [void]$line.Children.Add((New-Text $label 13))
    [void]$stack.Children.Add($line)

    $why = Get-FailureInfo $Action
    if ($why) {
        $values = @($why.Values | ForEach-Object { Get-ShownText $_ })
        $facts = @(
            Get-Text 'Cause: {0}' (Get-Text $why.Cause @values)
            if ($why.Code) { Get-Text 'Exit code: {0}' $why.Code }
            if ($why.Message) { Get-Text 'Message: {0}' (Get-ShownText $why.Message 300) })
    } else { $facts = @(if ($Action.error) { Get-Text 'Message: {0}' (Get-ShownText $Action.error 300) }) }
    foreach ($fact in $facts) {
        $text = New-Text $fact 13 'Muted'
        $text.Margin = '14,1,0,0'
        [void]$stack.Children.Add($text)
    }
    $stack
}

function Open-HistoryRow {
    # Also for a record that is still to be read: its row will come open.
    param([string] $Id)
    $Ui.HistoryOpen[$Id] = $true
    if ($Ui.HistoryRows[$Id]) { $Ui.HistoryRows[$Id].Toggle.IsChecked = $true }
}

function Update-HistoryPage {
    # Order, and what stands in place of rows. The rows are Set-HistoryRow's.
    if (-not $Ui.HistoryList) { return }
    $shown = @(Get-ShownRecords)
    foreach ($record in $shown) { if (-not $Ui.HistoryRows[$record.Id]) { Set-HistoryRow $record } }
    Set-PanelRows $Ui.HistoryList @($shown | ForEach-Object { $Ui.HistoryRows[$_.Id].Root })
    $loading = Test-RecordsLoading
    $Ui.HistoryCard.Visibility = if ($shown) { 'Visible' } else { 'Collapsed' }
    $Ui.HistoryNote.Visibility = if ($loading) { 'Visible' } else { 'Collapsed' }
    $Ui.HistoryNote.Text = Get-Text 'Loading'
    $Ui.HistoryScroll.Visibility = if ($shown -or $loading) { 'Visible' } else { 'Collapsed' }
    $Ui.HistoryEmpty.Visibility = if ($shown -or $loading) { 'Collapsed' } else { 'Visible' }
    foreach ($name in 'BtnHistoryOlder', 'BtnBackupOlder') {
        $button = $Ui[$name]
        $more = $Ui.RecordTotal -gt $Ui.RecordIds.Count
        # Its keyboard focus must not fall out of the page.
        if (-not $more -and $button.IsKeyboardFocused) { [void]$Ui[$(if ($name -eq 'BtnHistoryOlder') { 'HistoryScroll' } else { 'BackupScroll' })].Focus() }
        $button.Visibility = if ($more -and ($shown -or $name -eq 'BtnBackupOlder')) { 'Visible' } else { 'Collapsed' }
    }
}

function Set-HistoryLayout {
    # The buttons of a row leave its text more than half of the width.
    if (-not $Ui.HistoryRows) { return }
    $Ui.ActionsWidth = [Math]::Max(250, 0.45 * ($Ui.Width - $Ui.NavColumn.Width.Value))
    foreach ($row in $Ui.HistoryRows.Values) { $row.Actions.MaxWidth = $Ui.ActionsWidth }
}

# --- what the buttons do -----------------------------------------------------

function Get-OperationApps {
    param([hashtable] $Operation)
    @($Operation.actions | Where-Object { $_.kind -in 'install', 'uninstall', 'update' } | ForEach-Object { $_.item })
}

function Add-AppReversal {
    # -Kind 'uninstall' takes out what the run installed, 'install' brings back.
    param([hashtable] $Record, [string] $Kind)
    $found = Get-AppReversalSteps $Record.Op $Record.Preview -Apps $Toolbox.Manifest.apps
    $steps = @($found.Steps | Where-Object { $_.Kind -eq $Kind })
    $done = if ($Kind -eq 'uninstall') { 'install' } else { 'uninstall' }
    $ids = @($Record.Op.actions | Where-Object { $_.kind -eq $done } | ForEach-Object { [string]$_.item.id })
    $missing = @($found.Missing | Where-Object { $ids -contains $_.Id } | ForEach-Object { Get-ShownText $_.Name })
    $same = @($Record.Preview | Where-Object { $_.Kind -eq $done -and $_.State -eq 'same' }).Count
    Add-GuiSteps $steps -Note @{ Kind = 'list'; Values = (Get-RecordTitle $Record), $steps.Count, $same, ($missing -join ', ') }
    Show-Page 'plan'
    Set-PlanFocus
}

function Invoke-HistoryAction {
    # A button of a row; its Tag is "<command>|<id>".
    param([string] $Tag)
    $command, $id = $Tag -split '\|'
    $record = $Ui.Records[$id]
    if ($Ui.Running -or -not $record) { return }
    switch ($command) {
        'undo'  { Open-BackupRestore $id }
        'retry' { Start-GuiPlan -Parameters @{ Retry = @{ Id = $id } } -Apps (Get-OperationApps $record.Op) }
        default { Add-AppReversal $record $command }
    }
}

function Register-HistoryEvents {
    $Ui.HistoryList.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($panel, $e)
        if ($e.OriginalSource -is [Windows.Controls.Button]) { Invoke-HistoryAction ([string]$e.OriginalSource.Tag) }
    })
    # Not Click: screen readers open a row without one.
    foreach ($toggle in [Windows.Controls.Primitives.ToggleButton]::CheckedEvent,
                        [Windows.Controls.Primitives.ToggleButton]::UncheckedEvent) {
        $Ui.HistoryList.AddHandler($toggle, [Windows.RoutedEventHandler]{
            param($panel, $e)
            $id = [string]$e.OriginalSource.Tag
            $open = [bool]$e.OriginalSource.IsChecked
            if ($open) { $Ui.HistoryOpen[$id] = $true } else { $Ui.HistoryOpen.Remove($id) }
            if ($Ui.Records[$id]) { Set-HistoryDetail $Ui.Records[$id] $open }
        })
    }
    $Ui.BtnHistoryApps.Add_Click({  Show-Page 'apps' })
    $Ui.BtnHistoryOlder.Add_Click({ Show-OlderRecords })
}
