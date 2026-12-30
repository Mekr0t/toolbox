# The History and Backups pages. Part of smoke-test.ps1, group 'window-history';
# uses the helpers of the history, app, plan and window tests. The runs are made
# up, their registry values are in a disposable HKCU key. Nothing is run, opened,
# deleted outside the temp folder or shown: those functions are replaced.

function New-FakeRun {
    <#  Saves a run as it would have been recorded. -Tweaks says for each one what
        the PC shows now: undo, changed, same, restored or nothing. -> the record #>
    param([string] $Title, [DateTime] $When, [string] $Key, [string[]] $Tweaks, [object[]] $Actions, [string] $Status = 'done', [string] $Kind = 'run')
    $op = New-Operation -Kind $Kind -Title $Title -Plan @()
    # An id of its own time, as a real one.
    $op.id = $When.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $op.started = $When.ToUniversalTime().ToString('o')
    $op.status = $Status
    $ids = @($Toolbox.Manifest.tweaks | Where-Object { $_.registry } | ForEach-Object { $_ })
    $n = 0
    $op.actions = @(@($Actions | Where-Object { $_ }) + @(foreach ($now in $Tweaks | Where-Object { $_ }) {
        $item = $ids[$n % $ids.Count]
        $name = "$($op.id)-$n"
        $n++
        $entry = { param($Value) @{ kind = 'registry'; path = $Key; name = $name; existed = $true; value = $Value; type = 'DWord' } }
        if ($now -ne 'nothing') { Set-RegValue $Key $name 'DWord' $(switch ($now) { 'undo' { 2 } 'changed' { 3 } default { 1 } }) }
        @{ kind = 'tweak'; status = 'ok'; restored = $now -eq 'restored'; backupRecorded = $true; backupBefore = $null; backupAfter = $null
           item = @{ id = $item.id; name = $item.name; registry = @(@{ path = $Key; name = $name; type = 'DWord'; value = 2 }) }
           entries = @(if ($now -ne 'nothing') { @{ before = (& $entry 1); after = (& $entry 2) } }) }
    }))
    Save-Operation $op
    $op
}

function New-AppAction {
    param([string] $Kind, [string] $Id, [string] $Status = 'ok', $Before, $After)
    $app = Get-CatalogEntry 'apps' $Id
    @{ kind = $Kind; status = $Status; restored = $false; installedBefore = $Before; installedAfter = $After; error = ''
       item = $(if ($app) { Get-JournalItem $app } else { @{ id = $Id; name = "Old $Id"; install = @(@{ type = 'winget'; id = $Id }) } }) }
}

$HistoryMocks = {
    $mock = @{ runs = 0; opened = @(); deleted = @() }
    function Start-ToolboxPlan {
        param($Plan, $Title, $Restore, $Retry, $RestorePoint)
        $mock.runs++; $mock.restore = $Restore; $mock.retry = $Retry
        $true
    }
    function Open-SystemRestore { $mock.opened += 'rstrui'; @{ Ok = -not $mock.fail; Error = [string]$mock.fail } }
    function Open-SavedFolder { param($Path) $mock.opened += $Path; @{ Ok = -not $mock.fail; Error = [string]$mock.fail } }
    function Get-RestorePointList { throw 'not mocked' }
    function Get-SavedFileList { throw 'not mocked' }
    function Remove-SavedFile { throw 'not mocked' }
    function Start-FileQuery { $Ui.FilesDue = $false }
    function Start-VersionQuery { }
    function Start-SourceCheck { }
    function Get-PlanEnvironment { @{ Admin = $true; FreeBytes = 412GB; Drive = 'C:'; Online = $true; Winget = $null } }
    function Test-RestartPending { $false }
}

function Get-HistoryText {
    # "title|time|sentence|button, button" of every row from the top.
    @(foreach ($root in $Ui.HistoryList.Children) {
        $row = @($Ui.HistoryRows.Values | Where-Object { $_.Root -eq $root })[0]
        '{0}|{1}|{2}|{3}' -f $row.Title.Text, $row.Time.Text, $row.Text.Text, (@($row.Actions.Children | ForEach-Object { $_.Content.Children[1].Text }) -join ', ')
    }) -join "`n"
}

function Get-GroupText {
    param($Panel)
    @(foreach ($row in $Panel.Children) {
        if ($row.Child -is [Windows.Controls.TextBlock]) { $row.Child.Text; continue }
        $parts = $row.Child.Children
        @(@($parts[2].Children | ForEach-Object { $_.Text }) + @($parts[0].Children | ForEach-Object { "[$($_.Content.Children[1].Text)]" })) -join '|'
    }) -join "`n"
}

function Get-GroupButton {
    param($Panel, [string] $Tag)
    $button = @(Get-RowButtons $Panel | Where-Object { $_.Tag -like $Tag })[0]
    if (-not $button) { throw "no button $Tag in: $(Get-GroupText $Panel)" }
    $button
}

function Get-RestoreLines {
    # "x name|text" of every tweak in the panel.
    @(foreach ($line in $Ui.BackupPanel.Children) {
        if ($line -isnot [Windows.Controls.Grid]) { continue }
        $box = $line.Children[0]
        '{0}{1}|{2}' -f $(if ($box.IsChecked) { 'x' } else { '-' }), $(if ($box.IsEnabled) { '' } else { '!' }), $(if ($line.Children.Count -gt 1) { $line.Children[1].Text })
    }) -join '; '
}

function Send-Escape {
    param($Window)
    $source = New-Object Windows.Interop.HwndSource((New-Object Windows.Interop.HwndSourceParameters('probe')))
    try {
        $key = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, $source, 0, [Windows.Input.Key]::Escape)
        $key.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent
        $Window.RaiseEvent($key)
    } finally { $source.Dispose() }
}

function Assert-Same {
    param([string] $Got, [string] $Want)
    if ($Got -cne $Want) { throw "got:`n$Got`nwanted:`n$Want" }
}

Check 'window-history: every row says what it did and what can still be undone, newest first' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    $today = [DateTime]::Today
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -in 'git', 'vlc' }
    $install = { param($Ids) foreach ($id in $Ids) { New-AppAction 'install' $id 'ok' $false $true } }
    $script = @{ kind = 'script'; status = 'ok'; item = @{ id = 'clean-temp'; name = 'Clean temp folders' } }
    try {
        $clean = New-FakeRun 'Clean up' ([DateTime]'2026-11-17 09:12') $key @() @($script)
        [void](New-FakeRun 'Gaming rig' ([DateTime]'2026-12-20 19:05') $key ('restored', 'restored', 'restored', 'restored'))
        [void](New-FakeRun 'Install 2 apps' $today.AddDays(-1).AddHours(18) $key @() @((New-AppAction 'update' 'git'), (New-AppAction 'update' 'vlc' 'failed')) 'failed')
        [void](New-FakeRun 'Fresh install' $today.AddMinutes(1) $key ('undo', 'undo', 'changed', 'same') @(& $install 'git', 'vlc', 'obs'))
        [void](New-FakeRun 'Mixed' $today.AddMinutes(2) $key ('changed', 'nothing') @((New-AppAction 'uninstall' 'obs' 'ok' $true $false), $script) 'cancelled')
        [void](New-FakeRun 'Both' $today.AddMinutes(3) $key ('restored') @(& $install 'git'))
        # Not the script failed here.
        [void](New-FakeRun ('Retry: ' * 3000 + 'x') $today.AddMinutes(4) $key @() @((New-AppAction 'update' 'git' 'failed'), $script) 'failed')
        [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir '20200102-030405-aaaa.json'), '{ junk')
        $window = New-TestWindow
        # First what the record alone says: no undo count, nothing promised.
        $Ui.Running = $true
        Show-Page 'history'
        if ($Ui.HistoryNote.Visibility -ne 'Visible' -or $Ui.HistoryNote.Text -ne 'Loading' -or $Ui.HistoryEmpty.Visibility -ne 'Collapsed') { throw 'no sign of loading' }
        Wait-For { Step-RecordQuery; -not ($Ui.RecordQuery -or $Ui.RecordsDue) }
        $text = Get-HistoryText
        if ($text -cmatch 'can (only )?be (un|in)|Undo|Uninstall \d' -or $text -notmatch '3 apps, 4 tweaks\.\|') { throw "before the look at the PC: $text" }
        $Ui.Running = $false
        Show-LoadedPage 'history'
        $said = (Get-HistoryText) -split "`n"
        if ($said[0] -notmatch '^Retry: .+\|today 00:04\|1 app, 1 script, 1 failed\. Updates and scripts cannot be undone\.\|Retry 1 failed$') { throw $said[0].Substring([Math]::Max($said[0].Length - 200, 0)) }
        Assert-Same ($said[1..($said.Count - 1)] -join "`n") (@(
            'Both|today 00:03|1 app, 1 tweak. The tweaks are undone already. Apps can only be uninstalled.|Uninstall 1 app'
            'Mixed|today 00:02|Cancelled before the end. 1 app, 2 tweaks, 1 script. No tweak can be undone, one was changed later. Removed apps can be installed again. Scripts cannot be undone.|Install 1 app again'
            'Fresh install|today 00:01|3 apps, 4 tweaks. 2 tweaks can be undone, one was changed later, one is as before anyway. Apps can only be uninstalled.|Undo 2 tweaks, Uninstall 2 apps'
            'Install: 2 apps|yesterday 18:00|2 apps, 1 failed. Updates cannot be undone.|Retry 1 failed'
            'Gaming rig|20 Dec 2026|4 tweaks, all undone already.|'
            'Clean up|17 Nov 2026|1 script. Scripts cannot be undone.|'
            "20200102-030405-aaaa - unreadable|2 Jan 2020|$($Ui.HistoryRows['20200102-030405-aaaa'].Text.Text)|") -join "`n")
        $junk = $Ui.HistoryRows['20200102-030405-aaaa']
        if ($junk.Root.IsEnabled -or $junk.Text.Text -notmatch '^The file is kept\. .' -or [IO.File]::ReadAllText((Join-Path $Toolbox.HistoryDir '20200102-030405-aaaa.json')) -ne '{ junk') { throw 'the unreadable file' }
        $name = [Windows.Automation.AutomationProperties]::GetName($Ui.HistoryRows[$clean.id].Toggle)
        if ($name -ne 'Clean up, 17 Nov 2026, Done. 1 script. Scripts cannot be undone.') { throw $name }
        # The same in Slovak, with its three forms.
        Set-WindowLanguage 'sk'
        $slovak = Get-HistoryText
        $slovak -match 'dnes 00:01' -and $slovak -match '20\. 12\. 2026' -and $slovak -notmatch 'undone|tweak|cannot|today' -and $slovak -match '3 aplik.cie, 4 .pravy\.'
    } finally { Remove-TestKey $key }
}

Check 'window-history: a row opens its steps, with the cause of a failure, and hostile text stays text' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $evil = "A_B <Bold>{0}`n$([char]0x202E)x"
    $failed = New-AppAction 'install' 'gone-app' 'failed' $false $false
    $failed.item.name = $evil; $failed.error = "winget exit -1978335226 {0}"; $failed.source = 'winget'; $failed.exitCode = -1978335226
    $needs = New-AppAction 'install' 'git' 'failed'
    $needs.error = 'needs {1} Tool, which failed'
    $update = New-AppAction 'update' 'vlc'
    $update.versionBefore = '1.0'; $update.versionAfter = '2.0'; $update.reboot = $true
    $cut = New-AppAction 'install' 'obs' 'running'
    $op = New-FakeRun $evil ([DateTime]'2026-12-20 19:05') '' @() @($failed, $needs, $update, $cut) 'interrupted'
    $window = New-TestWindow
    Show-LoadedPage 'history'
    $row = $Ui.HistoryRows[$op.id]
    if ($row.Detail) { throw 'open from the start' }
    $row.Toggle.IsChecked = $true
    $text = @(Get-PanelTexts $row.Detail) -join "`n"
    foreach ($want in 'failed', "Install: A_B <Bold>{0}  x", 'Cause: The installer ran but ended with an error.', 'Exit code: winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)',
        "ok, restart needed", "Update: VLC  (1.0 $([char]0x2192) 2.0)", 'interrupted') {
        if (-not $text.Contains($want)) { throw "no '$want' in:`n$text" }
    }
    if ($text -notmatch 'Cause: .*\{1\} Tool') { throw "the value of the cause: $text" }
    if ($row.Title.Text -ne 'A_B <Bold>{0}  x' -or $row.Text.Text -notmatch '^Interrupted before the end\. 4 apps, 3 failed\.') { throw "$($row.Title.Text) / $($row.Text.Text)" }
    # Closed and open again, and open after everything was read anew.
    $row.Toggle.IsChecked = $false
    if ($row.Detail) { throw 'not closed' }
    $row.Toggle.IsChecked = $true
    Show-LoadedPage 'history'
    [bool]$Ui.HistoryRows[$op.id].Detail
}

Check 'window-history: a kept app says who still needs it, and old records still open' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $failed = New-AppAction 'uninstall' 'git' 'failed' $true $true
    $kept = New-AppAction 'uninstall' 'vlc' 'skipped' $true $true
    $kept.reason = 'needed'; $kept.neededBy = @{ id = 'gone-app'; name = "Old$([char]0x202E)App" }
    $old = New-AppAction 'uninstall' 'obs' 'skipped' $true $true
    $op = New-FakeRun 'x' ([DateTime]'2026-12-20 19:05') '' @() @($failed, $kept, $old) 'failed'
    $window = New-TestWindow
    Show-LoadedPage 'history'
    $row = $Ui.HistoryRows[$op.id]
    $row.Toggle.IsChecked = $true
    $text = @(Get-PanelTexts $row.Detail) -join "`n"
    if (-not $text.Contains('skipped, Old App was not uninstalled and still needs it') -or $text -notmatch '(?m)^skipped$') { throw $text }
    Set-WindowLanguage 'sk'
    try {
        Show-LoadedPage 'history'
        $text = @(Get-PanelTexts $Ui.HistoryRows[$op.id].Detail) -join "`n"
        $want = "presko$([char]0x10D)en$([char]0xE9), Old App sa nepodarilo odin$([char]0x161)talova$([char]0x165) a st$([char]0xE1)le to potrebuje"
        if (-not $text.Contains($want)) { throw $text }
    } finally { Set-WindowLanguage 'en' }
    $true
}

Check 'window-history: only the newest 50 are read, older ones on request, and a deleted file goes' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $op = New-FakeRun 'Old' ([DateTime]'2026-01-01') '' @() @(New-AppAction 'update' 'git')
    $json = [IO.File]::ReadAllText((Get-OperationPath $op.id))
    foreach ($i in 1..69) {
        $when = ([DateTime]'2026-01-01').AddHours($i)
        $id = $when.ToString('yyyyMMdd-HHmmss') + '-00aa'
        [IO.File]::WriteAllText((Get-OperationPath $id), $json.Replace($op.id, $id).Replace($op.started, $when.ToUniversalTime().ToString('o')).Replace('"Old"', "`"Run $i`""))
    }
    $window = New-TestWindow
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Show-Page 'history'
    Step-RecordQuery
    if ($watch.ElapsedMilliseconds -gt 1500) { throw "the window waited $($watch.ElapsedMilliseconds) ms" }
    Wait-Records
    $lines = (Get-HistoryText) -split "`n"
    if ($lines.Count -ne 50 -or $lines[0] -notmatch '^Run 69\|' -or $lines[49] -notmatch '^Run 20\|' -or $Ui.Records.Count -ne 50 -or $Ui.BtnHistoryOlder.Visibility -ne 'Visible') { throw "$($lines.Count): $($lines[0]) $($lines[49])" }
    $first = $Ui.Records[$Ui.RecordIds[0]]
    Invoke-Click $Ui.BtnHistoryOlder
    Wait-Records
    $lines = (Get-HistoryText) -split "`n"
    if ($lines.Count -ne 70 -or $lines[69] -notmatch '^Old\|' -or $Ui.BtnHistoryOlder.Visibility -ne 'Collapsed' -or
        -not [object]::ReferenceEquals($first, $Ui.Records[$first.Id])) { throw "older: $($lines.Count)" }
    [IO.File]::Delete((Get-OperationPath $first.Id))
    Show-Page 'apps'
    Show-Page 'history'
    Wait-Records
    if ($Ui.HistoryList.Children.Count -ne 69) { throw 'a deleted file is still listed' }
    # Nothing at all.
    Get-ChildItem $Toolbox.HistoryDir | Remove-Item
    Show-LoadedPage 'history'
    if ($Ui.HistoryEmpty.Visibility -ne 'Visible' -or $Ui.HistoryScroll.Visibility -ne 'Collapsed') { throw 'empty' }
    Invoke-Click $Ui.BtnHistoryPresets
    $Ui.Page -eq 'presets'
}

Check 'window-history: only what may have changed is looked at again, and never beside a run' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    $obs = Get-CatalogEntry 'apps' 'obs'
    $obs.installed = $true
    try {
        $tweak = New-FakeRun 'Tweak' ([DateTime]'2026-12-20') $key 'undo'
        $app = New-FakeRun 'App' ([DateTime]'2026-12-19') $key @() @(New-AppAction 'install' 'obs' 'ok' $false $true)
        $over = New-FakeRun 'Over' ([DateTime]'2026-12-18') $key 'restored'
        $window = New-TestWindow
        Show-LoadedPage 'history'
        $was = @{}
        $moved = {
            # Which previews are new since the last time.
            $new = @(foreach ($op in $tweak, $app, $over) { if (-not [object]::ReferenceEquals($was[$op.id], $Ui.Records[$op.id].Preview)) { $op.title }; $was[$op.id] = $Ui.Records[$op.id].Preview })
            $new -join ' '
        }
        if ((& $moved) -ne 'Tweak App Over') { throw 'at first' }
        Show-Page 'apps'; Show-Page 'history'; Wait-Records
        if ((& $moved) -ne '') { throw 'opening the page read it all again' }
        # A scan: only the run with the app that is gone now.
        $obs.installed = $false
        $Ui.RecordsDue = $Ui.RecordsLook = $true
        Wait-Records
        if ((& $moved) -ne 'App' -or $Ui.HistoryRows[$app.id].Actions.Children.Count) { throw 'after the scan' }
        # A run stops the query; what it asks for waits until the run is over.
        Update-HistoryList
        Step-RecordQuery
        if (-not $Ui.RecordQuery) { throw 'not started' }
        Start-GuiPlan -Parameters @{ Retry = @{ Id = $app.id } }
        if ($Ui.RecordQuery -or -not $Ui.RecordsDue -or -not $Ui.RecordsLook -or $Ui.Page -ne 'run') { throw 'not stopped' }
        Show-Page 'history'
        Set-RegValue $key "$($tweak.id)-0" 'DWord' 1
        Wait-Records
        if ((& $moved) -ne '') { throw 'looked at the PC beside a run' }
        Set-Busy $false
        Update-HistoryList
        Wait-Records
        if ((& $moved) -ne 'Tweak' -or $Ui.HistoryRows[$tweak.id].Text.Text -notmatch 'No tweak can be undone, one is as before') { throw 'after the run' }
        # Another Toolbox did something meanwhile.
        [void](New-FakeRun 'Newer' ([DateTime]'2026-12-21') $key 'undo')
        Show-Page 'history'
        Open-RecordPage 'history'
        Wait-Records
        (& $moved) -eq 'Tweak'
    } finally { Remove-TestKey $key }
}

Check 'window-history: undo opens the panel, apps go to the plan, retry starts, and a run locks it all' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -eq 'git' }
    try {
        $op = New-FakeRun 'Fresh install' ([DateTime]'2025-12-28 14:32') $key ('undo', 'undo') @(
            (New-AppAction 'install' 'git' 'ok' $false $true), (New-AppAction 'install' 'obs' 'ok' $false $true),
            (New-AppAction 'install' 'gone' 'ok' $false $true), (New-AppAction 'uninstall' 'vlc' 'ok' $true $false), (New-AppAction 'install' 'brave' 'failed')) 'failed'
        $window = New-TestWindow
        Show-LoadedPage 'history'
        $press = { param($Command) Invoke-Click @($Ui.HistoryRows[$op.id].Actions.Children | Where-Object { $_.Tag -eq "$Command|$($op.id)" })[0] }
        & $press 'uninstall'
        if ((Get-GuiPlanText) -ne 'uninstall:git' -or $Ui.Page -ne 'plan' -or
            $Ui.PlanNoteText.Text -ne 'Fresh install: added 1, already in place 1. Not in this catalog: Old gone.') { throw "$(Get-GuiPlanText) / $($Ui.PlanNoteText.Text)" }
        Set-GuiPlan
        Show-Page 'history'
        & $press 'install'
        if ((Get-GuiPlanText) -ne 'install:vlc' -or $Ui.PlanNoteText.Text -ne 'Fresh install: added 1, already in place 0.') { throw $Ui.PlanNoteText.Text }
        Set-GuiPlan
        if ($mock.runs) { throw 'something ran' }
        Show-Page 'history'
        & $press 'undo'
        if ($Ui.Page -ne 'backups' -or $Ui.BackupId -ne $op.id -or $Ui.BackupPane.Visibility -ne 'Visible') { throw 'no panel' }
        Wait-Records
        Close-BackupRestore
        Show-Page 'history'
        $names = @($Ui.HistoryRows[$op.id].Actions.Children | ForEach-Object { [Windows.Automation.AutomationProperties]::GetName($_) })
        if ($names -notcontains 'Retry 1 failed: Fresh install, 28 Dec 2025') { throw ($names -join ' / ') }
        & $press 'retry'
        if ($mock.runs -ne 1 -or $mock.retry.Id -ne $op.id -or $Ui.HistoryRows[$op.id].Actions.IsEnabled -or $Ui.Page -ne 'run') { throw 'retry' }
        Show-Page 'history'
        & $press 'retry'; & $press 'uninstall'; & $press 'undo'
        $Ui.HistoryRows[$op.id].Toggle.IsChecked = $true   # reading is not locked
        $mock.runs -eq 1 -and -not $Ui.Plan.Count -and $Ui.Page -eq 'history' -and $Ui.HistoryRows[$op.id].Detail -and
            $Ui.HistoryRows[$op.id].Toggle.IsEnabled -and -not $Ui.BtnAddPoint.IsEnabled
    } finally { Remove-TestKey $key }
}

Check 'window-history: the three groups of Backups and what they say when there is nothing' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    try {
        $open = New-FakeRun 'Fresh install' ([DateTime]'2026-12-28 14:32') $key ('undo', 'changed')
        [void](New-FakeRun 'Later' ([DateTime]'2026-12-27 10:00') $key 'changed')
        [void](New-FakeRun 'Gaming rig' ([DateTime]'2026-12-20 19:05') $key ('restored', 'restored'))
        [void](New-FakeRun 'Apps only' ([DateTime]'2026-12-19') $key @() @(New-AppAction 'update' 'git'))
        [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir '20200102-030405-aaaa.json'), '{ junk')
        $window = New-TestWindow
        $Ui.FilesDue = $false
        Show-Page 'backups'
        if ((Get-GroupText $Ui.BackupPoints) -ne 'Loading' -or (Get-GroupText $Ui.BackupFiles) -ne 'Loading' -or (Get-GroupText $Ui.BackupTweaks) -ne 'Loading' -or
            $Ui.PageSub.Text -ne 'Everything you can go back to' -or $Ui.BackupHead.Visibility -ne 'Visible') { throw 'loading' }
        Wait-Records
        Assert-Same (Get-GroupText $Ui.BackupTweaks) (@('Fresh install|28 Dec 2026 14:32, 2 tweaks|[Restore]|[Delete]',
            'Later|27 Dec 2026 10:00, 1 tweak, nothing to restore|[Delete]', 'Gaming rig|20 Dec 2026 19:05, 2 tweaks, already restored|[Delete]',
            '20200102-030405-aaaa - unreadable|2 Jan 2020 03:04|[Delete]') -join "`n")
        $name = [Windows.Automation.AutomationProperties]::GetName((Get-GroupButton $Ui.BackupTweaks "restore|$($open.id)"))
        if ($name -ne 'Restore: Fresh install, 28 Dec 2026 14:32') { throw $name }

        foreach ($case in @(@('', 'There is no restore point yet.'), @('off', 'System protection is off, so Windows creates none.'),
                            @('denied', 'Windows shows them only to an administrator.'), @('Oops {0}', 'Windows did not list them: Oops {0}'))) {
            $Ui.Points = @{ Items = @(); Error = $case[0] }
            Update-BackupPoints
            if ((Get-GroupText $Ui.BackupPoints) -ne $case[1] -or $Ui.BtnSystemRestore.Visibility -ne 'Collapsed') { throw (Get-GroupText $Ui.BackupPoints) }
        }
        $Ui.Points = @{ Items = @(@{ Sequence = 7; Name = 'A_B <x>'; Created = [DateTime]'2026-11-17 09:12' }, @{ Sequence = 3; Name = ''; Created = $null }); Error = '' }
        Update-BackupPoints
        Assert-Same (Get-GroupText $Ui.BackupPoints) "A_B <x>|17 Nov 2026 09:12`n3|Unknown"
        Invoke-Click $Ui.BtnSystemRestore
        if ($mock.opened -join ',' -ne 'rstrui' -or $Ui.BackupErrorBox.Visibility -ne 'Collapsed') { throw 'System Restore' }

        $Ui.Files = @()
        Update-BackupFiles
        if ((Get-GroupText $Ui.BackupFiles) -ne 'Nothing was saved yet. The buttons above add it to the plan.') { throw 'no files' }
        $day = [DateTime]'2026-11-17'
        $file = { param($Kind, $State, $Packages, $Bytes, $Known, $Pc = $env:COMPUTERNAME) @{ Kind = $Kind; State = $State; Packages = $Packages; Bytes = $Bytes; Known = $Known
            Computer = $Pc; Created = $day; Path = "C:\none\$Kind-$Packages"; Ids = @('Git.Git', 'VideoLAN.VLC', 'No.Such') } }
        $Ui.Files = @((& $file 'drivers' 'ok' 48 1288490188 0), (& $file 'drivers' 'ok' 1 $null 0 'OTHER_PC'), (& $file 'apps' 'ok' 3 100 2), (& $file 'apps' 'unreadable' 0 1 0), (& $file 'apps' 'ok' 2 1 0))
        Update-BackupFiles
        Assert-Same (Get-GroupText $Ui.BackupFiles) (@('Drivers|17 Nov 2026, 48 packages, 1.2 GB|[Open folder]|[Delete]',
            'Drivers|17 Nov 2026, OTHER_PC, 1 package, unknown size|[Open folder]|[Delete]', 'App list|17 Nov 2026, 3 programs, 2 are in the catalog|[Install again]|[Delete]',
            'App list|17 Nov 2026, cannot be read|[Delete]', 'App list|17 Nov 2026, 2 programs, 0 are in the catalog|[Delete]') -join "`n")
        # Opening works, and what goes wrong is said on the page.
        Invoke-Click (Get-GroupButton $Ui.BackupFiles 'open|0')
        $mock.fail = 'This is not a file that Toolbox saved'
        Invoke-Click (Get-GroupButton $Ui.BackupFiles 'open|1')
        if ($mock.opened.Count -ne 3 -or $Ui.BackupErrorText.Text -ne 'Drivers, 17 Nov 2026: This is not a file that Toolbox saved' -or $Ui.BackupErrorBox.Visibility -ne 'Visible') { throw $Ui.BackupErrorText.Text }
        foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -eq 'git' }
        Invoke-Click (Get-GroupButton $Ui.BackupFiles 'again|2')
        (Get-GuiPlanText) -eq 'install:vlc' -and $Ui.Page -eq 'plan' -and
            $Ui.PlanNoteText.Text -eq 'App list, 17 Nov 2026: added 1, already in place 1. Not in this catalog: 1.' -and -not $mock.runs
    } finally { Remove-TestKey $key }
}

Check 'window-history: the buttons of the header plan their scripts, and one without a script is not there' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $Toolbox.Manifest.scripts = @($Toolbox.Manifest.scripts | Where-Object { $_.id -ne 'export-drivers' })
    $window = New-TestWindow
    Show-Page 'backups'
    if ($Ui.BtnAddDrivers.Visibility -ne 'Collapsed' -or $Ui.BtnAddList.Content -ne 'App list') { throw 'buttons' }
    Invoke-Click $Ui.BtnAddPoint
    Invoke-Click $Ui.BtnAddList
    if ((Get-GuiPlanText) -ne 'script:restore-point script:winget-export' -or $Ui.BtnAddPoint.Tag -ne 'planned' -or $Ui.Page -ne 'backups' -or
        [Windows.Automation.AutomationProperties]::GetName($Ui.BtnAddPoint) -ne 'Restore point: in plan, Run') { throw (Get-GuiPlanText) }
    Invoke-Click $Ui.BtnAddPoint
    $taken = (Get-GuiPlanText) -eq 'script:winget-export' -and $Ui.BtnAddPoint.Tag -ne 'planned'
    Show-Page 'apps'
    $taken -and $Ui.BackupHead.Visibility -eq 'Collapsed' -and $Ui.SearchArea.Visibility -eq 'Visible' -and -not $mock.runs
}

Check 'window-history: the panel restores exactly the ticked tweaks, and says why others stay' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    try {
        $op = New-FakeRun 'Fresh install' ([DateTime]'2026-12-28 14:32') $key ('undo', 'changed', 'undo', 'same', 'restored', 'nothing', 'undo') @(New-AppAction 'update' 'git')
        $op.actions[7].entries += @{ before = @{ kind = 'registry'; path = $key; name = 'part'; existed = $true; value = 1; type = 'DWord' }
                                     after = @{ kind = 'registry'; path = $key; name = 'part'; existed = $true; value = 2; type = 'DWord' } }
        Set-RegValue $key 'part' 'DWord' 3
        Save-Operation $op
        if ((Get-RestoreState (Read-Operation $op.id)) -ne 'partly restored') { throw 'the listing without a window' }
        # The third one is no longer in the catalog and has no words of its own.
        $gone = [string]$op.actions[3].item.id
        $Toolbox.Manifest.tweaks = @($Toolbox.Manifest.tweaks | Where-Object { $_.id -ne $gone })
        $window = New-TestWindow
        Open-BackupRestore $op.id
        if ($Ui.Page -ne 'backups' -or $Ui.BtnBackupRestore.IsEnabled -or (@(Get-PanelTexts $Ui.BackupPanel) -join '|') -notmatch 'Checking$') { throw 'before the answer' }
        Wait-Records
        $first = Get-CatalogEntry 'tweaks' ([string]$op.actions[1].item.id)
        $words = "$($first.states.on) $([char]0x2192) $($first.states.off)"
        $last = Get-CatalogEntry 'tweaks' ([string]$op.actions[7].item.id)
        $end = "$($last.states.on) $([char]0x2192) $($last.states.off)`nonly a part can be put back"
        Assert-Same (Get-RestoreLines) "x|$words; -!|changed later, stays; x|On $([char]0x2192) Off; -!|already as before; -!|already restored; -!|had no effect; x|$end"
        $texts = @(Get-PanelTexts $Ui.BackupPanel)
        if ($texts[0] -ne 'Fresh install' -or $texts[1] -ne 'Back to the state before 28 Dec 2026 14:32' -or $Ui.BtnBackupRestore.Content -ne 'Restore 3 tweaks') { throw ($texts[0..1] -join '|') }
        $box = { param($Index) @($Ui.BackupPanel.Children | Where-Object { $_ -is [Windows.Controls.Grid] } | ForEach-Object { $_.Children[0] } | Where-Object { $_.Tag -eq $Index })[0] }
        (& $box 3).IsChecked = $false
        if ($Ui.BtnBackupRestore.Content -ne 'Restore 2 tweaks') { throw $Ui.BtnBackupRestore.Content }
        # The choice outlives a repaint.
        Set-WindowLanguage 'sk'; Set-WindowTheme 'light'; Set-WindowLanguage 'en'
        if ((& $box 3).IsChecked -or $Ui.BtnBackupRestore.Content -ne 'Restore 2 tweaks') { throw 'the choice was lost' }
        Invoke-Click $Ui.BtnBackupRestore
        if ($mock.runs -ne 1 -or $mock.restore.Id -ne $op.id -or $mock.restore.Apps -or ($mock.restore.Only -join ',') -ne '1,7' -or
            @($mock.restore.Only | Where-Object { $_ -isnot [int] })) { throw "restores $($mock.restore.Only -join ',')" }
        # Locked while it runs, and new numbers after it.
        if ($Ui.BtnBackupRestore.IsEnabled -or (& $box 1).IsEnabled) { throw 'not locked' }
        Invoke-Click $Ui.BtnBackupRestore
        foreach ($index in 1, 7) { $op.actions[$index].restored = $true }
        Save-Operation $op
        Set-Busy $false
        Update-HistoryList
        Show-Page 'backups'   # the run had opened its own page
        Wait-Records
        if ($mock.runs -ne 1 -or $Ui.BtnBackupRestore.Content -ne 'Restore' -or $Ui.BtnBackupRestore.IsEnabled) { throw "after: $($Ui.BtnBackupRestore.Content) $(Get-RestoreLines)" }
        (& $box 3).IsChecked = $true
        if ($Ui.BtnBackupRestore.Content -ne 'Restore 1 tweak') { throw 'the rest' }
        # An entry that is gone.
        Open-BackupRestore '20200101-000000-abcd'
        Wait-Records
        -not $Ui.BackupId -and $Ui.BackupErrorText.Text -eq 'This history entry was deleted'
    } finally { Remove-TestKey $key }
}

Check 'window-history: the panel stands beside the lists or on top of them, Esc closes the question first' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    try {
        $op = New-FakeRun 'Fresh install' ([DateTime]'2026-12-28 14:32') $key 'undo'
        $window = New-TestWindow
        Open-BackupRestore $op.id
        Wait-Records
        foreach ($case in @(@(1280, 1), @(960, 0))) {
            Update-Navigation -Width $case[0]
            if ([Windows.Controls.Grid]::GetColumn($Ui.BackupPane) -ne $case[1]) { throw "at $($case[0])" }
        }
        if ([Windows.Input.KeyboardNavigation]::GetTabNavigation($Ui.BackupScroll) -ne 'None') { throw 'Tab goes under the panel' }
        Invoke-Click (Get-GroupButton $Ui.BackupTweaks "delete|$($op.id)")
        if (-not $Ui.PlanAsk) { throw 'no question' }
        Send-Escape $window
        if ($Ui.PlanAsk -or -not $Ui.BackupId) { throw 'the first Esc' }
        Send-Escape $window
        if ($Ui.BackupId -or $Ui.BackupPane.Visibility -ne 'Collapsed') { throw 'the second Esc' }
        [Windows.Input.KeyboardNavigation]::GetTabNavigation($Ui.BackupScroll) -eq 'Continue'
    } finally { Remove-TestKey $key }
}

Check 'window-history: a record is deleted only after the question, and an error is said in words' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    try {
        $op = New-FakeRun 'Fresh_install' ([DateTime]'2026-12-28 14:32') $key 'undo'
        $other = New-FakeRun 'Other' ([DateTime]'2026-12-27 14:32') $key 'undo'
        $window = New-TestWindow
        Open-BackupRestore $op.id
        Wait-Records
        $file = Get-OperationPath $op.id
        $ask = { Invoke-Click (Get-GroupButton $Ui.BackupTweaks "delete|$($op.id)") }
        & $ask
        if ($Ui.AskBox.Visibility -ne 'Visible' -or $Ui.BtnAskDrop.Content -ne 'Delete' -or $Ui.PlanAskText.Text -ne ('Delete Fresh_install, 28 Dec 2026 14:32? ' +
            'This also removes it from History. The tweaks of this run can then no longer be restored from here; Undo on the System tweaks page still works.')) { throw $Ui.PlanAskText.Text }
        Invoke-Click $Ui.BtnAskKeep
        if (-not (Test-Path $file) -or $Ui.PlanAsk) { throw 'keep' }
        # The question does not follow to another page.
        & $ask
        Show-Page 'apps'
        if ($Ui.PlanAsk -or $Ui.AskBox.Visibility -ne 'Collapsed') { throw 'the question stayed' }
        Show-Page 'backups'
        Wait-Records
        $real = Get-Command Remove-HistoryEntry
        function Remove-HistoryEntry { param($Id) if ($mock.no) { return @{ Ok = $false; Error = $mock.no } }; & $real $Id }
        $mock.no = 'Another Toolbox operation is running'
        & $ask
        Invoke-Click $Ui.BtnAskDrop
        if (-not (Test-Path $file) -or $Ui.BackupErrorText.Text -ne 'Fresh_install, 28 Dec 2026 14:32: Another Toolbox operation is running') { throw $Ui.BackupErrorText.Text }
        Set-WindowLanguage 'sk'
        if ($Ui.BackupErrorText.Text -match 'Another') { throw 'not translated' }
        Set-WindowLanguage 'en'
        $mock.no = ''
        & $ask
        Invoke-Click $Ui.BtnAskDrop
        Wait-Records
        if ((Test-Path $file) -or -not (Test-Path (Get-OperationPath $other.id)) -or $Ui.BackupId -or $Ui.BackupErrorBox.Visibility -ne 'Collapsed' -or
            (Get-GroupText $Ui.BackupTweaks) -notmatch '^Other\|[^\n]*\z') { throw "deleted: $(Get-GroupText $Ui.BackupTweaks)" }
        Show-Page 'history'
        # Every fixed sentence of the data has its Slovak one.
        Set-TextLanguage 'sk'
        $source = [IO.File]::ReadAllText((Join-Path $root 'src\62-Backups.ps1'))
        $said = @([regex]::Matches($source, "Error = '([^']+)'|return '([A-Z][^']+)'|\{ '(It is[^']+)' \}") | ForEach-Object { "$($_.Groups[1])$($_.Groups[2])$($_.Groups[3])" } | Where-Object { $_ -cmatch '^[A-Z]' } | Select-Object -Unique) + 'Windows did not delete it (code -5)'
        $left = @($said | Where-Object { (Convert-BackupError $_) -eq $_ })
        $unknown = Convert-BackupError 'Windows says {0}'
        Set-TextLanguage 'en'
        if ($left -or $said.Count -lt 9 -or $unknown -ne 'Windows says {0}') { throw "not translated ($($said.Count)): $($left -join ' / ')" }
        $Ui.HistoryList.Children.Count -eq 1
    } finally { Remove-TestKey $key }
}

Check 'window-history: the keyboard stays where it was, or goes to the next row' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    $first = New-FakeRun 'First' ([DateTime]'2026-12-28 14:32') $key 'undo'
    $second = New-FakeRun 'Second' ([DateTime]'2026-12-27 14:32') $key 'undo'
    $window = New-TestWindow
    Show-LoadedPage 'backups'
    # The keyboard needs a real window: this one is never shown.
    $content = $window.Content
    $window.Content = $null
    $content.Resources.MergedDictionaries.Add($window.Resources)
    $settings = New-Object Windows.Interop.HwndSourceParameters('probe')
    $settings.WindowStyle = 0   # not even visible
    $settings.SetSize(1280, 800)
    $source = New-Object Windows.Interop.HwndSource($settings)
    try {
        $source.RootVisual = $content
        $content.UpdateLayout()
        $at = { $now = [Windows.Input.Keyboard]::FocusedElement; if ($now.Tag) { [string]$now.Tag } else { [string]$now.Name } }
        $press = { param($Button) [void]$Button.Focus(); Invoke-Click $Button }
        & $press (Get-GroupButton $Ui.BackupTweaks "delete|$($first.id)")
        if ((& $at) -ne 'BtnAskKeep') { throw "question: $(& $at)" }
        Invoke-Click $Ui.BtnAskKeep
        if ((& $at) -ne "delete|$($first.id)") { throw "kept: $(& $at)" }
        & $press (Get-GroupButton $Ui.BackupTweaks "restore|$($first.id)")
        if ((& $at) -ne 'close') { throw "panel: $(& $at)" }
        Wait-Records
        if ((& $at) -ne 'close') { throw "panel with its tweaks: $(& $at)" }
        Close-BackupRestore
        if ((& $at) -ne "restore|$($first.id)") { throw "closed: $(& $at)" }
        & $press (Get-GroupButton $Ui.BackupTweaks "delete|$($first.id)")
        Invoke-Click $Ui.BtnAskDrop
        (& $at) -like "*|$($second.id)"
    } finally { $source.Dispose(); Remove-TestKey $key }
}

Check 'window-history: the slow lists and a file delete run in the background' {
    $Toolbox = New-ShownWindow
    $startQuery = Get-Command Start-FileQuery
    . $HistoryMocks
    function Start-FileQuery { & $startQuery }
    # These reach the runspace by their text.
    function Get-RestorePointList { Start-Sleep -Milliseconds 300; @{ Items = @(@{ Sequence = 1; Name = 'Point'; Created = [DateTime]'2026-11-17' }); Error = '' } }
    function Get-SavedFileList {
        param($Apps)
        Start-Sleep -Milliseconds 700
        foreach ($name in 'a', 'b') { @{ Kind = 'drivers'; State = 'ok'; Packages = @($Apps).Count; Bytes = 5MB; Known = 0; Computer = $env:COMPUTERNAME; Created = [DateTime]'2026-11-17'; Path = $name; Ids = @() } }
    }
    function Remove-SavedFile { param($Path) Start-Sleep -Milliseconds 500; if ($Path -eq 'b') { @{ Ok = $false; Error = 'It is too big for the Recycle Bin' } } else { @{ Ok = $true; Error = '' } } }
    $window = New-TestWindow
    Show-Page 'backups'
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Step-FileQuery
    if ($watch.ElapsedMilliseconds -gt 250) { throw "the window waited $($watch.ElapsedMilliseconds) ms" }
    Wait-For { Step-FileQuery; $Ui.Points }
    if ($null -ne $Ui.Files -or (Get-GroupText $Ui.BackupPoints) -notmatch '^Point\|') { throw 'the restore points wait for the files' }
    Wait-Records
    if ((Get-GroupText $Ui.BackupFiles) -notmatch "^Drivers\|17 Nov 2026, $(@($Toolbox.Manifest.apps).Count) packages, 5 MB") { throw (Get-GroupText $Ui.BackupFiles) }
    $drop = {
        param($Path)
        Invoke-Click (Get-GroupButton $Ui.BackupFiles "delete|$([Array]::IndexOf(@($Ui.Files | ForEach-Object { $_.Path }), $Path))")
        if ($Ui.PlanAskText.Text -ne 'Delete Drivers, 17 Nov 2026? It goes to the Recycle Bin.') { throw $Ui.PlanAskText.Text }
        Invoke-Click $Ui.BtnAskDrop
    }
    & $drop 'b'
    if ((Get-GroupText $Ui.BackupFiles) -notmatch 'Drivers\|Deleting\z') { throw (Get-GroupText $Ui.BackupFiles) }
    Wait-For { Step-FileQuery; -not $Ui.FileJobs.Count }
    if ($Ui.BackupErrorText.Text -ne 'Drivers, 17 Nov 2026: It is too big for the Recycle Bin' -or @($Ui.Files).Count -ne 2) { throw 'the refused one' }
    & $drop 'a'
    Wait-For { Step-FileQuery; -not $Ui.FileJobs.Count }
    if (@($Ui.Files).Count -ne 1 -or $Ui.BackupErrorBox.Visibility -ne 'Collapsed') { throw 'the deleted one' }
    # A run stops the query without waiting for it, and it is due again.
    Wait-Records
    $Ui.FilesDue = $true
    Step-FileQuery
    Start-GuiPlan -Parameters @{ Retry = @{ Id = 'x' } }
    if ($Ui.FileQuery -or -not $Ui.FilesDue -or $Sync.StoppedQueries) { throw 'the run would wait for it' }
    Step-FileQuery
    -not $Ui.FileQuery
}

Check 'window-history: both pages are readable at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $HistoryMocks
    $key = New-TestKey
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $true }
    $apps = @($Toolbox.Manifest.apps | Where-Object { $_.category -ne 'Debloat' })
    $added = @($apps[0..9] | ForEach-Object { New-AppAction 'install' $_.id 'ok' $false $true })
    $today = [DateTime]::Today
    try {
        $failed = New-AppAction 'update' 'brave' 'failed'
        $failed.error = 'winget exit -1978335226'; $failed.source = 'winget'; $failed.exitCode = -1978335226
        $good = New-AppAction 'update' 'git'
        $good.versionBefore = '2.54.0'; $good.versionAfter = '2.56.1.2'; $good.reboot = $true
        $script = @{ kind = 'script'; status = 'ok'; item = @{ id = 'clean-temp'; name = 'Clean temp folders' } }
        $fresh = New-FakeRun 'Fresh install' $today.AddMinutes(4) $key ('undo', 'undo', 'undo', 'changed', 'undo', 'undo', 'undo', 'undo') $added
        $all = New-FakeRun 'Everything at once' $today.AddDays(-1).AddHours(19) $key ('undo', 'undo') @($added[0], $added[1], (New-AppAction 'uninstall' 'obs' 'ok' $true $false), $failed) 'failed'
        (Get-CatalogEntry 'apps' 'obs').installed = $false
        $updates = New-FakeRun 'Update 3 apps' $today.AddDays(-1).AddHours(18) $key @() @($good, (New-AppAction 'update' 'vlc'), $failed) 'failed'
        [void](New-FakeRun 'Gaming rig' ([DateTime]'2026-12-20 19:05') $key ('restored', 'restored', 'restored', 'restored'))
        [void](New-FakeRun 'Run 1 script' ([DateTime]'2026-11-17 09:12') $key @() @($script))
        [void](New-FakeRun 'Developer' ([DateTime]'2026-11-10 09:12') $key ('undo', 'restored') @($script) 'cancelled')
        [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir '20200102-030405-aaaa.json'), '{ junk')
        $window = New-TestWindow
        Show-LoadedPage 'history'
        $points = @{ Items = @(@{ Name = 'Toolbox 2026-11-17 09:12'; Created = [DateTime]'2026-11-17 09:12' }, @{ Name = 'Windows Update'; Created = [DateTime]'2026-11-03 20:14' }); Error = '' }
        $files = @(
            @{ Kind = 'drivers'; State = 'ok'; Packages = 48; Bytes = 1288490188; Known = 0; Computer = $env:COMPUTERNAME; Created = [DateTime]'2026-11-17'; Path = 'a'; Ids = @() }
            @{ Kind = 'apps'; State = 'ok'; Packages = 61; Bytes = 9000; Known = 38; Computer = $env:COMPUTERNAME; Created = [DateTime]'2026-11-17'; Path = 'b'; Ids = @() }
            @{ Kind = 'apps'; State = 'unreadable'; Packages = 0; Bytes = 9000; Known = 0; Computer = 'LAPTOP-OF-SOMEBODY'; Created = [DateTime]'2026-10-02'; Path = 'c'; Ids = @() })
        $kept = @{ Ids = $Ui.RecordIds; Total = $Ui.RecordTotal }
        $blank = { $Ui.RecordIds = @(); $Ui.RecordTotal = 0; $Ui.HistoryNote.Text = '' }
        $views = [ordered]@{
            'history-full'    = { Show-Page 'history' }
            'history-open'    = { Open-HistoryRow $updates.id; Show-Page 'history' }
            'history-loading' = { & $blank; Show-Page 'history'; $Ui.RecordTotal = $null; Update-HistoryPage }
            'history-empty'   = { & $blank; Show-Page 'history'; $Ui.RecordsDue = $false; Update-HistoryPage }
            'backups-full'    = { Show-Page 'backups' }
            'backups-bottom'  = { Show-Page 'backups'; $Ui.BackupScroll.ScrollToBottom() }
            'backups-panel'   = { Open-BackupRestore $fresh.id; Stop-RecordQuery; $Ui.Records[$fresh.id].Key = 'looked'; $Ui.BackupReady = $true; Update-BackupPanel }
            'backups-delete'  = { Show-Page 'backups'; Request-BackupDelete 'record' $fresh.id 'Fresh install, 28 Dec 2026 14:32' }
            'backups-loading' = { & $blank; $Ui.Points = $Ui.Files = $null; Show-Page 'backups'; $Ui.RecordTotal = $null; Update-BackupPage }
            'backups-empty'   = { & $blank; $Ui.Points = @{ Items = @(); Error = '' }; $Ui.Files = @(); Show-Page 'backups'; $Ui.RecordsDue = $false; Update-BackupPage }
            'backups-off'     = { $Ui.Points = @{ Items = @(); Error = 'off' }; Show-Page 'backups' }
            'backups-denied'  = { $Ui.Points = @{ Items = @(); Error = 'denied' }; Show-Page 'backups' }
            'backups-error'   = { Show-Page 'backups'; Set-BackupError 'Drivers, 17 Nov 2026' 'Its size could not be read, so it is not certain that the Recycle Bin takes it' }
            'backups-planned' = { Invoke-Click $Ui.BtnAddPoint; Show-Page 'backups' }
        }
        $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
        New-Item -ItemType Directory -Path $shots -Force | Out-Null
        $bad = @()
        $navigate = ${function:Update-Navigation}
        foreach ($language in 'en', 'sk') {
            Set-WindowLanguage $language
            foreach ($shape in @(960, 640, $false), @(1280, 800, $false), @(960, 640, $true)) {
                # A hidden window is laid out wider in between, which would close the open sidebar.
                function Update-Navigation { & $navigate -Width $shape[0] }
                foreach ($view in $views.Keys) {
                    if ($shape[2] -and $view -notin 'history-full', 'history-open', 'backups-full', 'backups-panel') { continue }
                    Close-BackupRestore
                    Close-PlanAsk
                    Set-GuiPlan
                    Set-BackupError
                    Show-Page 'apps'
                    foreach ($row in $Ui.HistoryRows.Values) { $row.Toggle.IsChecked = $false }
                    $Ui.RecordIds = $kept.Ids; $Ui.RecordTotal = $kept.Total
                    $Ui.Points = $points; $Ui.Files = $files
                    $Ui.HistoryScroll.ScrollToTop(); $Ui.BackupScroll.ScrollToTop()
                    Update-Navigation
                    $Ui.NavPeek = $shape[2]
                    & $views[$view]
                    Update-Navigation
                    # Laid out before the colours change, see the pages test in window-tests.ps1.
                    Save-WindowImage $window $shape[0] $shape[1] (Join-Path $Toolbox.DataDir 'probe.png')
                    foreach ($theme in $(if ($shape[2]) { 'dark' } else { 'dark', 'light' })) {
                        Set-WindowTheme $theme
                        $peek = if ($shape[2]) { '-peek' }
                        Save-WindowImage $window $shape[0] $shape[1] (Join-Path $shots ('{0}-{1}-{2}-{3}x{4}{5}.png' -f $view, $language, $theme, $shape[0], $shape[1], $peek))
                        foreach ($problem in Find-LayoutProblems $window) {
                            # The panel is meant to lie on top of the lists.
                            if ($view -eq 'backups-panel' -and $shape[0] -eq 960 -and $problem -match ' overlaps ') { continue }
                            $bad += "$view $language $theme $($shape[0])${peek}: $problem"
                        }
                    }
                }
            }
        }
        if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
        $true
    } finally { Remove-TestKey $key }
}
