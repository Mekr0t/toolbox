# =============================================================================
#  Toolbox :: operation history (journal) and restore
# =============================================================================
# Every run is one operation, stored as history\<id>.json. The state an action
# is about to change is on disk BEFORE the first change (write-ahead), so an
# interrupted run can still be restored.
#
# The engine reaches the operation in progress through $Journal
# (@{ Op; Action; Changed }). Without it nothing is recorded.

# --- files -------------------------------------------------------------------

function Write-AtomicFile {
    # Temp file in the same folder, flushed to disk, then swapped into place.
    param([string] $Path, [string] $Text, [switch] $NoReplace)
    $temp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        # With a BOM: PS 5.1 reads BOM-less files as ANSI.
        $encoding = New-Object Text.UTF8Encoding($true)
        [byte[]]$bytes = $encoding.GetPreamble() + $encoding.GetBytes($Text)
        $stream = New-Object IO.FileStream($temp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try { $stream.Write($bytes, 0, $bytes.Length); $stream.Flush($true) }
        finally { $stream.Dispose() }

        for ($try = 1; ; $try++) {
            try {
                if (-not $NoReplace -and [IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
                else { [IO.File]::Move($temp, $Path) }
                break
            } catch {
                # A virus scanner or a concurrent listing can hold the target briefly.
                if ($try -ge 5) { throw }
                Start-Sleep -Milliseconds 100
            }
        }
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}

function Test-OperationId {
    param([string] $Id)
    $Id -match '^\d{8}-\d{6}-[0-9a-f]{4}\z'
}

function Get-OperationPath {
    param([string] $Id)
    if (-not (Test-OperationId $Id)) { throw "Invalid operation id: $Id" }
    Join-Path $Toolbox.HistoryDir "$Id.json"
}

function Save-Operation {
    param([hashtable] $Operation)
    if (-not [IO.Directory]::Exists($Toolbox.HistoryDir)) {
        [void][IO.Directory]::CreateDirectory($Toolbox.HistoryDir)
    }
    Write-AtomicFile -Path (Get-OperationPath $Operation.id) -Text (ConvertTo-Json -InputObject $Operation -Depth 20)
}

function Read-Operation {
    param([string] $Id)
    $text = [IO.File]::ReadAllText((Get-OperationPath $Id))
    $op = ConvertTo-Hashtable ($text | ConvertFrom-Json)
    if ($op -isnot [hashtable] -or -not $op.schema) { throw 'not a Toolbox operation file' }
    if ([int]$op.schema -gt 1) { throw 'written by a newer Toolbox' }
    if ($op.id -ne $Id -or -not $op.ContainsKey('actions')) { throw 'damaged operation file' }
    $op
}

function Get-OperationList {
    <#  Newest first. A file that cannot be read is listed as unreadable and is
        never touched. #>
    if (-not [IO.Directory]::Exists($Toolbox.HistoryDir)) { return }
    $found = foreach ($file in Get-ChildItem -LiteralPath $Toolbox.HistoryDir -Filter *.json) {
        $id = $file.BaseName
        if (-not (Test-OperationId $id)) { continue }
        try {
            $op = Read-Operation $id
            @{ Key = $(if ($op.started) { [string]$op.started } else { $id }); Op = $op }
        } catch {
            $reason = $_.Exception.Message
            @{ Key = $id; Op = @{ id = $id; unreadable = $true; reason = $reason } }
        }
    }
    # Ids start with the local date, so an unreadable file still sorts roughly right.
    $found | Sort-Object { ($_.Key -replace '\D', '').Substring(0, 14) }, { $_.Key } -Descending |
        ForEach-Object { $_.Op }
}

# --- operations --------------------------------------------------------------

function Get-CurrentSid {
    [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}

function Get-JournalItem {
    # Only the catalog fields a later restore needs.
    param($Item)
    $copy = @{}
    if ($Item -isnot [hashtable]) { return $copy }
    foreach ($key in 'id', 'name', 'install', 'uninstall', 'detect', 'registry', 'services',
                     'tasks', 'apply', 'undo', 'capture', 'run', 'fix') {
        if ($Item.ContainsKey($key)) { $copy[$key] = $Item[$key] }
    }
    $copy
}

function Get-PlanTitle {
    param([object[]] $Plan)
    $verbs = @{ install = 'Install'; uninstall = 'Uninstall'; update = 'Update'; tweak = 'Apply'; untweak = 'Undo'; script = 'Run'; revert = 'Restore' }
    $nouns = @{ install = 'app'; uninstall = 'app'; update = 'app'; tweak = 'tweak'; untweak = 'tweak'; script = 'script'; revert = 'tweak' }
    $parts = foreach ($group in ($Plan | ForEach-Object { $_.Kind } | Group-Object)) {
        $noun = $nouns[$group.Name]
        if ($group.Count -ne 1) { $noun += 's' }
        '{0} {1} {2}' -f $verbs[$group.Name], $group.Count, $noun
    }
    $parts -join ', '
}

function New-Operation {
    param([string] $Kind, [string] $Title, [string] $SourceId, [object[]] $Plan)
    do {
        $id = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    } while ([IO.File]::Exists((Get-OperationPath $id)))

    $actions = @(foreach ($step in $Plan) {
        $record = @{
            kind = $step.Kind; item = Get-JournalItem $step.Item; status = 'pending'; error = ''
            entries = @(); backupBefore = $null; backupAfter = $null; backupRecorded = $false
            undoPayload = $null; redoPayload = $null; installedBefore = $null; installedAfter = $null
            restored = $false
        }
        if ($null -ne $step.Index) { $record.sourceIndex = $step.Index }
        if ($step.Reinstall) { $record.reinstall = $true }   # a retry has to know
        $record
    })
    @{
        schema = 1; id = $id; title = $Title; kind = $Kind; sourceId = $SourceId
        version = [string]$Toolbox.Version; userSid = Get-CurrentSid
        started = [DateTime]::UtcNow.ToString('o'); finished = $null
        status = 'running'; actions = $actions
    }
}

function Get-ToolboxMutexName {
    # Named after DataDir, so tests with their own folder do not collide.
    $path = [IO.Path]::GetFullPath($Toolbox.DataDir).ToLowerInvariant()
    $sha = [Security.Cryptography.SHA1]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($path))).Replace('-', '') }
    finally { $sha.Dispose() }
    "Global\Toolbox-$hash"
}

function New-ToolboxMutex { New-Object Threading.Mutex($false, (Get-ToolboxMutexName)) }

function Get-OperationStatus {
    <#  For display. A run that died stays 'running' on disk until the next run
        marks it, but its mutex is gone with it. #>
    param([hashtable] $Operation)
    if ($Operation.status -ne 'running') { return [string]$Operation.status }
    try { [Threading.Mutex]::OpenExisting((Get-ToolboxMutexName)).Dispose() }
    catch {
        # Any other error, such as access denied, means that it exists.
        if ($_.Exception.GetBaseException() -is [Threading.WaitHandleCannotBeOpenedException]) { return 'interrupted' }
    }
    'running'
}

function Enter-ToolboxMutex {
    param([Threading.Mutex] $Mutex)
    try { $Mutex.WaitOne(0) }
    catch {
        $cause = $_.Exception
        while ($cause -and $cause -isnot [Threading.AbandonedMutexException]) { $cause = $cause.InnerException }
        if (-not $cause) { throw }
        $true   # the previous owner died; the mutex is ours now
    }
}

function Set-InterruptedOperations {
    # Only call while holding the mutex: then nothing can really be running.
    foreach ($op in @(Get-OperationList)) {
        if ($op.unreadable -or $op.status -ne 'running') { continue }
        $op.status = 'interrupted'
        foreach ($action in @($op.actions)) {
            if ($action.status -eq 'running') { $action.status = 'failed'; $action.error = 'interrupted' }
            elseif ($action.status -eq 'pending') { $action.status = 'skipped' }
        }
        try { Save-Operation $op }
        catch { Write-Log "could not mark $($op.id) as interrupted: $($_.Exception.Message)" 'warn' }
    }
}

# --- write-ahead records -----------------------------------------------------

function Read-BackupText {
    param([string] $Id)
    $file = Get-TweakBackupPath $Id
    if ([IO.File]::Exists($file)) { return [IO.File]::ReadAllText($file) }
    $null
}

function Start-JournalEntries {
    <#  Puts the state about to change on disk. Throws if it cannot, and the
        caller must then change nothing. #>
    param([object[]] $Entries, [string] $BackupId, $UndoPayload, $RedoPayload, $BackupText)
    if (-not $Journal) { return }
    $action = $Journal.Action
    $action.entries = @(foreach ($entry in $Entries) { if ($entry) { @{ before = $entry; after = $null } } })
    $action.backupBefore = if ($BackupText) { $BackupText } else { Read-BackupText $BackupId }
    $action.undoPayload = $UndoPayload
    $action.redoPayload = $RedoPayload
    $Journal.BackupId = $BackupId
    try { Save-Operation $Journal.Op }
    catch {
        # Nothing will change, so this must never look restorable later.
        $action.entries = @(); $action.backupBefore = $null
        $action.undoPayload = $null; $action.redoPayload = $null
        $Journal.BackupId = $null
        throw
    }
}

function Complete-JournalEntries {
    # Runs after the changes, also after failed ones. Never throws: an entry
    # without 'after' is simply restored as if the run had been interrupted.
    if (-not $Journal -or -not $Journal.BackupId) { return }
    try {
        $action = $Journal.Action
        foreach ($entry in @($action.entries)) {
            try { $entry.after = Get-EntryState $entry.before }
            catch { Write-Log "  could not record the new state: $($_.Exception.Message)" 'warn' }
        }
        $action.backupAfter = Read-BackupText $Journal.BackupId
        $action.backupRecorded = $true
        Save-Operation $Journal.Op
    } catch {
        Write-Log "  could not update the history: $($_.Exception.Message)" 'warn'
    }
}

# --- restore -----------------------------------------------------------------

function Test-StateEqual {
    param([hashtable] $A, [hashtable] $B)
    switch ($A.kind) {
        'registry' {
            if ([bool]$A.existed -ne [bool]$B.existed) { return $false }
            if (-not $A.existed) { return $true }
            return ($A.type -eq $B.type -and
                    (Get-RegComparable $A.type $A.value) -ceq (Get-RegComparable $B.type $B.value))
        }
        'service' {
            if ($A.startup -ne $B.startup) { return $false }
            return (-not ($A.ContainsKey('delayed') -and $B.ContainsKey('delayed')) -or
                    [bool]$A.delayed -eq [bool]$B.delayed)
        }
        'task'        { return ([bool]$A.enabled -eq [bool]$B.enabled) }
        'powerplan'   { return ($A.active -eq $B.active -and [bool]$A.owned -eq [bool]$B.owned) }
        'hibernation' { return ([bool]$A.enabled -eq [bool]$B.enabled) }
        default       { throw "Unknown history entry kind: $($A.kind)" }
    }
}

function Get-EntryLabel {
    param([hashtable] $Entry)
    switch ($Entry.kind) {
        'registry'    { "$($Entry.path)\$($Entry.name)" }
        'service'     { "service $($Entry.name)" }
        'task'        { "task $($Entry.name)" }
        'powerplan'   { 'active power plan' }
        'hibernation' { 'hibernation' }
        default       { [string]$Entry.kind }
    }
}

function Test-PayloadPath {
    param([string] $Path)
    $Path -match '^payloads/[\w-]+\.ps1\z'
}

function Test-ItemPayloads {
    # The journal is data: a script step may only name a payload.
    param([hashtable] $Item)
    foreach ($key in 'install', 'uninstall') {
        foreach ($step in @(Get-ItemProp $Item $key @())) {
            $path = Get-ItemProp $step 'path' $null
            if ($path -and -not (Test-PayloadPath $path)) { throw "Unsupported payload in history: $path" }
        }
    }
}

function Test-StoreOnlyApp {
    param([hashtable] $Item)
    -not (@(Get-ItemProp $Item 'install' @()) | Where-Object { $_ -and $_.type -ne 'appx' })
}

function Test-ActionRestorable {
    param([hashtable] $Action)
    if ($Action.restored -or $Action.status -in 'pending', 'skipped') { return $false }
    switch ($Action.kind) {
        'script'    { return $false }
        'update'    { return $false }
        # Uninstall only what this run demonstrably added: detection can be wrong,
        # and removing an app the user already had is the worst outcome.
        'install'   { return ($Action.status -eq 'ok' -and $Action.installedBefore -eq $false -and $Action.installedAfter -eq $true) }
        'uninstall' { return ($Action.installedBefore -eq $true -and $Action.installedAfter -ne $true -and
                              -not (Test-StoreOnlyApp $Action.item)) }
        # A tweak that never got as far as its write-ahead record changed nothing.
        default     { return [bool](@($Action.entries).Count -or $Action.backupRecorded -or $Action.undoPayload) }
    }
}

function Get-RestorePlan {
    <#  -> @{ Steps = <newest first>; Notes = <what stays, and why> }
        With -Only, action indexes, it is about exactly those actions. #>
    param([hashtable] $Operation, [bool] $Apps, $Only)
    $steps = @()
    $notes = @()
    $actions = @($Operation.actions)
    $wanted = $null
    if ($PSBoundParameters.ContainsKey('Only')) {
        # Named one by one, so an app among them was asked for.
        $Apps = $true
        $wanted = @{}
        foreach ($value in $Only) {
            # Nothing is converted: '1', 1.5 or $true is a mistake, not an index.
            if (($value -is [int] -or $value -is [long]) -and $value -ge 0 -and $value -lt $actions.Count) { $wanted[[int]$value] = $true; continue }
            $shown = ([string]$value -replace '[\p{C}]', ' ')
            if ($shown.Length -gt 40) { $shown = $shown.Substring(0, 40) + '...' }
            $notes += @{ Level = 'warn'; Text = "'$shown' is not an action of this operation, ignored"; Reason = 'index' }
        }
    }
    for ($i = $actions.Count - 1; $i -ge 0; $i--) {
        if ($null -ne $wanted -and -not $wanted[$i]) { continue }
        $action = $actions[$i]
        if ($action.restored -or $action.status -in 'pending', 'skipped') {
            if ($null -ne $wanted) {
                $why = if ($action.restored) { 'already restored' } else { 'it was not carried out' }
                $notes += @{ Level = 'warn'; Text = "$(Get-ItemProp $action.item 'name' '?') : $why, ignored"; Reason = 'done'; Action = $action }
            }
            continue
        }
        $name = Get-ItemProp $action.item 'name' (Get-ItemProp $action.item 'id' '?')
        switch ($action.kind) {
            'script' { $notes += @{ Level = 'dim'; Text = "$name : a script cannot be restored"; Reason = 'script'; Action = $action } }
            'update' { $notes += @{ Level = 'dim'; Text = "$name : an update cannot be restored"; Reason = 'update'; Action = $action } }
            { $_ -in 'install', 'uninstall' } {
                if ($action.kind -eq 'uninstall' -and (Test-StoreOnlyApp $action.item)) {
                    $notes += @{ Level = 'warn'; Text = "$name : reinstall it from the Microsoft Store"; Reason = 'store'; Action = $action }
                } elseif (-not $Apps) {
                    $notes += @{ Level = 'dim'; Text = "$name : app left as it is"; Reason = 'left'; Action = $action }
                } elseif (Test-ActionRestorable $action) {
                    $reverse = if ($action.kind -eq 'install') { 'uninstall' } else { 'install' }
                    $steps += @{ Kind = $reverse; Item = $action.item; Index = $i }
                } else {
                    $why = if ($action.kind -eq 'install') { 'it is not certain that this run added it' }
                           else { 'it was not detected before the run, or is still present' }
                    $reason = if ($action.kind -eq 'install') { 'unsure' } else { 'present' }
                    $notes += @{ Level = 'warn'; Text = "$name : app skipped, $why"; Reason = $reason; Action = $action }
                }
            }
            default {
                if (Test-ActionRestorable $action) { $steps += @{ Kind = 'revert'; Item = $action.item; Index = $i } }
                else { $notes += @{ Level = 'dim'; Text = "$name : it changed nothing"; Reason = 'nothing'; Action = $action } }
            }
        }
    }
    @{ Steps = $steps; Notes = $notes }
}

function Get-EntryVerdict {
    <#  What a restore does with one recorded entry, given its state now:
        'gone', 'untouched' (the run did not change it), 'same' (already as
        before), 'changed' (since the run: left alone) or 'restore'. #>
    param([hashtable] $Entry, [hashtable] $Current)
    if (-not $Current) { return 'gone' }
    if ($Entry.after -and (Test-StateEqual $Entry.before $Entry.after)) { return 'untouched' }
    if (Test-StateEqual $Current $Entry.before) { return 'same' }
    if ($Entry.after -and -not (Test-StateEqual $Current $Entry.after)) { return 'changed' }
    'restore'
}

function Get-BackupVerdict {
    # The same for the backup file behind "Undo", given its text now.
    param([hashtable] $Action, $Now)
    if ($Action.backupRecorded -and $Action.backupBefore -ceq $Action.backupAfter) { return 'untouched' }
    if ($Now -ceq $Action.backupBefore) { return 'same' }
    if ($Action.backupRecorded -and $Now -cne $Action.backupAfter) { return 'changed' }
    'restore'
}

function Test-OtherUserAction {
    # Its HKCU values belong to another account.
    param([hashtable] $Operation, [hashtable] $Action)
    $perUser = @($Action.entries) | Where-Object {
        $_.before.kind -eq 'registry' -and $_.before.path -match '^(Registry::)?(HKCU|HKEY_CURRENT_USER)\b'
    }
    [bool]($perUser -and $Operation.userSid -ne (Get-CurrentSid))
}

function Assert-RevertRecord {
    param([hashtable] $Action)
    $id = [string]$Action.item.id
    if ($id -notmatch '^[\w.-]+\z') { throw "Invalid tweak id in history: $id" }
    foreach ($path in $Action.undoPayload, $Action.redoPayload) {
        if ($path -and -not (Test-PayloadPath $path)) { throw "Unsupported payload in history: $path" }
    }
}

function Restore-BackupText {
    # Three-way, like the entries. $false means somebody changed the file since.
    param([hashtable] $Action, [string] $Id)
    $before = $Action.backupBefore
    $verdict = Get-BackupVerdict $Action (Read-BackupText $Id)
    if ($verdict -ne 'restore') { return ($verdict -ne 'changed') }
    $file = Get-TweakBackupPath $Id
    if ($null -eq $before) { [IO.File]::Delete($file) } else { Write-AtomicFile -Path $file -Text $before }
    if ($Journal) { $Journal.Changed++ }
    $true
}

function Invoke-RevertAction {
    <#  Puts the state from before one recorded tweak action back. #>
    param([hashtable] $Source, [hashtable] $Action)
    $ErrorActionPreference = 'Stop'
    $id = [string]$Action.item.id
    $name = Get-ItemProp $Action.item 'name' $id
    Write-Log "Restoring: $name" 'step'
    Assert-RevertRecord $Action
    $entries = @($Action.entries)
    if (Test-OtherUserAction $Source $Action) {
        throw 'it changed settings of another user account. Restore it while signed in as that user.'
    }

    $now = @(foreach ($entry in $entries) { @{ State = Get-EntryState $entry.before } })
    Start-JournalEntries -Entries @($now | ForEach-Object { $_.State }) -BackupId $id `
        -UndoPayload $Action.redoPayload -RedoPayload $Action.undoPayload

    $problems = @()
    $changed = 0
    try {
        for ($i = 0; $i -lt $entries.Count; $i++) {
            $before = $entries[$i].before
            $label = Get-EntryLabel $before
            $verdict = Get-EntryVerdict $entries[$i] $now[$i].State
            if ($verdict -eq 'gone') { Write-Log "  $label no longer exists, skipped" 'warn'; continue }
            if ($verdict -in 'untouched', 'same') { continue }
            if ($verdict -eq 'changed') {
                Write-Log "  $label was changed after that run, left alone" 'warn'
                $problems += "$label changed since"
                continue
            }
            try { Restore-Entry $before; $changed++; Write-Log "  restored: $label" 'dim' }
            catch { $problems += "$label : $($_.Exception.Message)" }
        }
        if ($Journal) { $Journal.Changed += $changed }

        if (-not $problems -and -not (Restore-BackupText -Action $Action -Id $id)) {
            Write-Log "  the backup of $id was changed after that run, left alone" 'warn'
            $problems += "backup of $id changed since"
        }

        # Refresh (restart Explorer and the like) only if something moved.
        if ($Action.undoPayload -and ($changed -or -not $entries.Count -or $Action.refreshFailed)) {
            try { Invoke-Payload -Path $Action.undoPayload | Out-Null; $Action.refreshFailed = $false }
            catch { $Action.refreshFailed = $true; $problems += $_.Exception.Message }
        }
    } finally {
        Complete-JournalEntries
    }
    if ($problems) { throw ($problems -join '; ') }
    Write-Log "$name restored" 'ok'
    $true
}

function Set-RestoredFlags {
    <#  Marks the source action, and flips the flag back along a chain of
        restores: restoring a restore makes the original restorable again. #>
    param([hashtable] $Source, [int] $Index, [bool] $Complete)
    $op = $Source
    if ($Complete) { $op.actions[$Index].restored = $true }
    Save-Operation $op   # also keeps refreshFailed
    $flag = $false
    while ($op.kind -eq 'restore' -and $null -ne $op.actions[$Index].sourceIndex -and
           (Test-OperationId $op.sourceId)) {
        $next = [int]$op.actions[$Index].sourceIndex
        try { $op = Read-Operation $op.sourceId } catch { break }
        $Index = $next
        $op.actions[$Index].restored = $flag
        Save-Operation $op
        $flag = -not $flag
    }
}

# --- what a restore would do (read only) -------------------------------------

function Get-PreviewEntryState {
    # Like Get-EntryState, but powercfg would mean two processes per look, and
    # Get-ScheduledTask takes the better part of a second for each task.
    param([hashtable] $Entry)
    if ($Entry.kind -eq 'powerplan') {
        $key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes'
        $active = [string](Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).ActivePowerScheme
        if ($active) {
            return @{ kind = 'powerplan'; active = $active.ToLower()
                      owned = (Test-Path -LiteralPath "$key\5f66e6c6-3982-4520-8794-a7df2b601915") }
        }
    }
    if ($Entry.kind -eq 'task') {
        try {
            $service = New-Object -ComObject Schedule.Service
            $service.Connect()
            $task = $service.GetFolder('\').GetTask($Entry.name.TrimStart('\'))
            return @{ kind = 'task'; name = $Entry.name; enabled = [bool]$task.Enabled }
        } catch {
            # No such file, no such folder: there is no such task.
            if ($_.Exception.GetBaseException().HResult -in -2147024894, -2147024893) { return }
        }
    }
    Get-EntryState $Entry
}

function Get-TweakPreview {
    param([hashtable] $Operation, [hashtable] $Action)
    $view = @{ State = 'unknown'; Before = 'unknown'; After = 'unknown'; Partly = $false }
    $entries = @($Action.entries)
    $other = Test-OtherUserAction $Operation $Action
    $now = @()
    $readable = $true
    if (-not $entries.Count) {
        if (-not $Action.item.capture) { $view.After = Get-TweakState $Action.item }
    } else {
        $view.Before = Get-TweakState $Action.item -Known @($entries | ForEach-Object { $_.before })
        if (-not $other) {
            try {
                $now = @(foreach ($entry in $entries) { @{ State = Get-PreviewEntryState $entry.before } })
                $view.After = Get-TweakState $Action.item -Known @($now | ForEach-Object { $_.State })
            } catch { $readable = $false }
        }
    }
    foreach ($key in 'Before', 'After') { if (-not $view[$key]) { $view[$key] = 'unknown' } }

    $view.State = if ($Action.restored) { 'restored' }
        elseif (-not (Test-ActionRestorable $Action)) { 'nothing' }
        elseif ($other) { 'otheruser' }
        elseif (-not $readable) { 'unknown' }
        elseif (-not $entries.Count) { Assert-RevertRecord $Action; if ($Action.undoPayload) { 'restorable' } else { 'nothing' } }
        else {
            Assert-RevertRecord $Action
            $found = @(for ($i = 0; $i -lt $entries.Count; $i++) { Get-EntryVerdict $entries[$i] $now[$i].State })
            if ($found -contains 'restore') {
                # A restore puts back what it can and then reports the rest.
                $view.Partly = $found -contains 'changed' -or
                    (Get-BackupVerdict $Action (Read-BackupText ([string]$Action.item.id))) -eq 'changed'
                'restorable'
            }
            elseif ($found -contains 'changed') { 'changed' }
            elseif ($found -contains 'same') { 'same' }
            elseif ($found -contains 'gone') { 'unknown' }
            else { 'nothing' }
        }
    $view
}

function Get-AppPreviewState {
    # -Apps are the catalog apps with their current 'installed'.
    param([hashtable] $Action, [hashtable] $ById)
    if ($Action.kind -notin 'install', 'uninstall') { return 'never' }
    if ($Action.restored) { return 'restored' }
    if ($Action.status -in 'pending', 'skipped') { return 'nothing' }
    $app = $ById[[string]$Action.item.id]
    if (-not (Test-ActionRestorable $Action)) {
        if ($Action.kind -eq 'uninstall' -and $Action.installedBefore -eq $true -and $Action.installedAfter -ne $true) { return 'never' }   # Store only
        # Certain only when both looks at the PC gave an answer, and the same one.
        if ($null -ne $Action.installedBefore -and $Action.installedBefore -eq $Action.installedAfter) { return 'nothing' }
        return 'unknown'
    }
    if (-not $app -or -not $app.ContainsKey('installed')) { return 'unknown' }
    if ((Test-PlanAppPresent $app) -ne ($Action.kind -eq 'install')) { return 'same' }
    if ($Action.kind -eq 'uninstall' -and (Test-StoreOnlyApp $app)) { return 'never' }
    'restorable'
}

function Get-RestorePreview {
    <#  One entry per action, in run order: @{ Index; Kind; Item; State }, and for
        tweaks Before, After (the state before that run and now) and Partly (only
        some of it can be restored). Reads only and never throws. #>
    param([hashtable] $Operation, [object[]] $Apps)
    if (-not $Operation -or $Operation.unreadable) { return }
    $byId = Get-PlanAppIndex $Apps
    $index = 0
    foreach ($action in @($Operation.actions)) {
        $tweak = $action.kind -in 'tweak', 'untweak', 'revert'
        $view = @{ State = 'unknown' }
        try { $view = if ($tweak) { Get-TweakPreview $Operation $action } else { @{ State = Get-AppPreviewState $action $byId } } }
        catch { if ($tweak) { $view = @{ State = 'unknown'; Before = 'unknown'; After = 'unknown'; Partly = $false } } }
        $view.Index = $index++
        $view.Kind = [string]$action.kind
        $view.Item = $action.item
        $view
    }
}

function Get-HistorySummary {
    # The numbers a row of the history is written from.
    param([hashtable] $Operation, [object[]] $Preview)
    $sum = @{ Tweaks = 0; Apps = 0; Scripts = 0; Updates = 0; Failed = 0; UndoTweaks = 0; ChangedTweaks = 0
              RestoredTweaks = 0; RemoveApps = @(); ReinstallApps = @(); Retry = 0 }
    if (-not $Operation -or $Operation.unreadable) { return $sum }
    # What a run was at when it died counts as failed, as the next run will mark it.
    $bad = @('failed'; if ((Get-OperationStatus $Operation) -eq 'interrupted') { 'running' })
    $sum.Failed = @($Operation.actions | Where-Object { $_.status -in $bad }).Count
    $sum.Retry = @(Get-RetryActions $Operation).Count
    foreach ($entry in $Preview) {
        switch ($entry.Kind) {
            'script' { $sum.Scripts++ }
            'update' { $sum.Apps++; $sum.Updates++ }
            { $_ -in 'install', 'uninstall' } {
                $sum.Apps++
                if ($entry.State -ne 'restorable') { continue }
                $list = if ($entry.Kind -eq 'install') { 'RemoveApps' } else { 'ReinstallApps' }
                if ($sum[$list] -notcontains $entry.Item.id) { $sum[$list] += [string]$entry.Item.id }
            }
            { $_ -in 'tweak', 'untweak', 'revert' } {
                $sum.Tweaks++
                switch ($entry.State) {
                    'restorable' { $sum.UndoTweaks++ }
                    'changed'    { $sum.ChangedTweaks++ }
                    'restored'   { $sum.RestoredTweaks++ }
                }
            }
        }
    }
    $sum
}

function Get-AppReversalSteps {
    <#  Plan steps that take out what the run installed and bring back what it
        removed. -> @{ Steps; Missing = @(@{ Id; Name }) }, Missing being apps
        the catalog no longer has: what the history says about them is old. #>
    param([hashtable] $Operation, [object[]] $Preview, [object[]] $Apps)
    $byId = Get-PlanAppIndex $Apps
    $steps = @{}
    $order = @()
    $missing = @()
    foreach ($entry in $Preview) {
        if ($entry.Kind -notin 'install', 'uninstall') { continue }
        $id = [string]$entry.Item.id
        if ($steps.ContainsKey($id)) { continue }
        if (-not $byId[$id]) {
            if (Test-ActionRestorable @($Operation.actions)[$entry.Index]) {
                $steps[$id] = $null
                $missing += @{ Id = $id; Name = [string](Get-ItemProp $entry.Item 'name' $id) }
            }
        } elseif ($entry.State -eq 'restorable') {
            $steps[$id] = @{ Kind = $(if ($entry.Kind -eq 'install') { 'uninstall' } else { 'install' }); Item = $byId[$id] }
            $order += $id
        }
    }
    @{ Steps = @($order | ForEach-Object { $steps[$_] }); Missing = $missing }
}

# --- retry -------------------------------------------------------------------

function Test-ActionRetryable {
    # Failed, or never reached. A step skipped on purpose carries a reason.
    param([hashtable] $Action)
    if ($Action.status -in 'failed', 'pending', 'running') { return $true }
    $Action.status -eq 'skipped' -and -not $Action.reason
}

function Get-RetryActions {
    param([hashtable] $Operation)
    # A restore is repeated with 'Restore again' instead.
    if (-not $Operation -or $Operation.unreadable -or $Operation.kind -eq 'restore') { return }
    if ((Get-OperationStatus $Operation) -eq 'running') { return }
    $Operation.actions | Where-Object { Test-ActionRetryable $_ }
}

function Get-RetryPlan {
    <#  The current catalog entry of everything to retry. One that is gone is
        kept with Missing = $true, so that it counts as failed. #>
    param([hashtable] $Operation, [hashtable] $Catalog)
    $sections = @{ install = 'apps'; uninstall = 'apps'; update = 'apps'; tweak = 'tweaks'; untweak = 'tweaks'; script = 'scripts' }
    foreach ($action in @(Get-RetryActions $Operation)) {
        $section = $sections[[string]$action.kind]
        if (-not $section) { continue }
        $id = [string]$action.item.id
        $item = @($Catalog[$section]) | Where-Object { $id -and $_.id -eq $id } | Select-Object -First 1
        if ($item) { @{ Kind = [string]$action.kind; Item = $item; Reinstall = [bool]$action.reinstall } }
        else { @{ Kind = [string]$action.kind; Item = $action.item; Missing = $true } }
    }
}

# --- presentation (shared by the window and headless mode) -------------------

function Get-OperationCounts {
    param([hashtable] $Operation)
    $counts = [ordered]@{ app = 0; tweak = 0; script = 0 }
    foreach ($action in @($Operation.actions)) {
        if ($action.kind -in 'install', 'uninstall', 'update') { $counts.app++ }
        elseif ($action.kind -eq 'script') { $counts.script++ }
        else { $counts.tweak++ }
    }
    $parts = foreach ($noun in $counts.Keys) {
        $n = $counts[$noun]
        if ($n) { '{0} {1}{2}' -f $n, $noun, $(if ($n -ne 1) { 's' }) }
    }
    $parts -join ', '
}

function Get-RestoreState {
    param([hashtable] $Operation)
    $done = @($Operation.actions | Where-Object { $_.restored }).Count
    if (-not $done) { return '' }
    if (@($Operation.actions | Where-Object { Test-ActionRestorable $_ }).Count) { return 'partly restored' }
    'restored'
}

function Get-OperationTime {
    param([hashtable] $Operation)
    try {
        $utc = [DateTime]::Parse($Operation.started, [Globalization.CultureInfo]::InvariantCulture,
                                 [Globalization.DateTimeStyles]::RoundtripKind)
        $utc.ToLocalTime().ToString('yyyy-MM-dd HH:mm')
    } catch { '?' }
}

function Get-RestoreNoteText {
    # The note of Get-RestorePlan in the language of the window.
    param([hashtable] $Note)
    $name = Get-ActionName $Note.Action
    switch ($Note.Reason) {
        'script'  { Get-Text '{0}: a script cannot be restored' $name }
        'update'  { Get-Text '{0}: an update cannot be restored' $name }
        'store'   { Get-Text '{0}: reinstall it from the Microsoft Store' $name }
        'left'    { Get-Text '{0}: app left as it is' $name }
        'unsure'  { Get-Text '{0}: app skipped, it is not certain that this run added it' $name }
        'present' { Get-Text '{0}: app skipped, it was not detected before the run, or is still present' $name }
        'nothing' { Get-Text '{0}: it changed nothing' $name }
        default   { $Note.Text }
    }
}

function Get-RestoreSummary {
    <#  Text and buttons of the confirmation box, testable without showing it. #>
    param([hashtable] $Operation, [int] $MaxLines = 20)
    $plan = Get-RestorePlan $Operation $true
    $lines = @($plan.Steps | ForEach-Object {
        $name = Get-ActionName @{ kind = $_.Kind; item = $_.Item }
        switch ($_.Kind) {
            'revert'    { Get-Text 'Restore settings: {0}' $name }
            'uninstall' { Get-Text 'Uninstall app: {0}' $name }
            'install'   { Get-Text 'Reinstall app: {0}' $name }
        }
    })
    $hasApps = [bool]($plan.Steps | Where-Object { $_.Kind -ne 'revert' })
    $lines += @($plan.Notes | ForEach-Object { Get-RestoreNoteText $_ })
    if ($lines.Count -gt $MaxLines) {
        $more = $lines.Count - $MaxLines
        $lines = @($lines[0..($MaxLines - 1)]) + (Get-Text '... and {0} more' $more)
    }

    $text = "$(Get-OperationTitleText $Operation.title)`n$(Get-OperationTime $Operation)`n`n"
    $default = 'OK'
    if (-not $plan.Steps.Count) {
        $text += (@(Get-Text 'Nothing left to restore.') + $lines) -join "`n"
        $buttons = 'OK'
    } elseif ($hasApps) {
        $text += ($lines -join "`n") + "`n`n" + (Get-Text "Yes = settings and apps`nNo = settings only, apps stay as they are")
        $buttons = 'YesNoCancel'
        $default = 'No'   # pressing Enter must never uninstall apps
    } else {
        $text += ($lines -join "`n") + "`n`n" + (Get-Text 'Restore these settings?')
        $buttons = 'OKCancel'
    }
    @{ Text = $text; Buttons = $buttons; Default = $default; HasApps = $hasApps; Count = $plan.Steps.Count }
}
