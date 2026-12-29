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
    <#  -> @{ Steps = <newest first>; Notes = <what stays, and why> } #>
    param([hashtable] $Operation, [bool] $Apps)
    $steps = @()
    $notes = @()
    $actions = @($Operation.actions)
    for ($i = $actions.Count - 1; $i -ge 0; $i--) {
        $action = $actions[$i]
        if ($action.restored -or $action.status -in 'pending', 'skipped') { continue }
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

function Restore-BackupText {
    # Three-way, like the entries. $false means somebody changed the file since.
    param([hashtable] $Action, [string] $Id)
    $before = $Action.backupBefore
    $now = Read-BackupText $Id
    if ($Action.backupRecorded -and $before -ceq $Action.backupAfter) { return $true }
    if ($now -ceq $before) { return $true }
    if ($Action.backupRecorded -and $now -cne $Action.backupAfter) { return $false }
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
    if ($id -notmatch '^[\w.-]+\z') { throw "Invalid tweak id in history: $id" }

    $entries = @($Action.entries)
    $perUser = $entries | Where-Object {
        $_.before.kind -eq 'registry' -and $_.before.path -match '^(Registry::)?(HKCU|HKEY_CURRENT_USER)\b'
    }
    if ($perUser -and $Source.userSid -ne (Get-CurrentSid)) {
        throw 'it changed settings of another user account. Restore it while signed in as that user.'
    }
    foreach ($path in $Action.undoPayload, $Action.redoPayload) {
        if ($path -and -not (Test-PayloadPath $path)) { throw "Unsupported payload in history: $path" }
    }

    $now = @(foreach ($entry in $entries) { @{ State = Get-EntryState $entry.before } })
    Start-JournalEntries -Entries @($now | ForEach-Object { $_.State }) -BackupId $id `
        -UndoPayload $Action.redoPayload -RedoPayload $Action.undoPayload

    $problems = @()
    $changed = 0
    try {
        for ($i = 0; $i -lt $entries.Count; $i++) {
            $before = $entries[$i].before
            $after = $entries[$i].after
            $current = $now[$i].State
            $label = Get-EntryLabel $before
            if (-not $current) { Write-Log "  $label no longer exists, skipped" 'warn'; continue }
            if ($after -and (Test-StateEqual $before $after)) { continue }
            if (Test-StateEqual $current $before) { continue }
            if ($after -and -not (Test-StateEqual $current $after)) {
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
