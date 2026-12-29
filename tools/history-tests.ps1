# Loaded by smoke-test.ps1. No real installers, services, tasks or power plans;
# registry work stays in disposable HKCU keys, data in temp folders.

$CheckGroup = 'history'

function New-Sandbox {
    # A private data folder per check. Assign the result to a local $Toolbox.
    $copy = $Toolbox.Clone()
    $copy.DataDir = Join-Path $testDir ('h-' + [guid]::NewGuid().ToString('N'))
    $copy.BackupDir = Join-Path $copy.DataDir 'backups'
    $copy.HistoryDir = Join-Path $copy.DataDir 'history'
    $copy.SettingsFile = Join-Path $copy.DataDir 'settings.json'
    $copy.DryRun = $false
    New-Item -ItemType Directory -Path $copy.BackupDir, $copy.HistoryDir -Force | Out-Null
    $copy
}

function Invoke-Worker {
    # The real worker body, on this thread, so mocks in the caller apply.
    param([object[]] $Plan, [string] $Restore, [switch] $Apps, [string] $Retry, [switch] $RestorePoint, $Only)
    $Sync = @{ Cancel = $false; Busy = $true; Done = 0; Progress = 0; Total = 0; Failed = 0
               Status = ''; Error = ''; LogFile = $null; Started = $false; RestorePoint = ''; RestorePointError = ''
               LogQueue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]') }
    $PlanTitle = ''
    $RestoreRequest = if ($Restore) { @{ Id = $Restore; Apps = [bool]$Apps } }
    if ($PSBoundParameters.ContainsKey('Only')) { $RestoreRequest.Only = $Only }
    $RetryRequest = if ($Retry) { @{ Id = $Retry } }
    # A local of the same name: the worker reads it as the runspace variable.
    $RestorePoint = [bool]$RestorePoint
    # The real one writes to HKLM.
    $guards = @{ guard = '' }
    function Start-InstallerGuard { $guards.guard += 'on'; @{ } }
    function Stop-InstallerGuard { param($Guard) if ($Guard) { $guards.guard += ' off' } }
    & $WorkerBody | Out-Null
    @{ Failed = $Sync.Failed; Status = $Sync.Status; Log = ($Sync.LogQueue.ToArray() -join "`n")
       Guard = $guards.guard; Started = $Sync.Started; RestorePoint = $Sync.RestorePoint; RestorePointError = $Sync.RestorePointError
       Steps = @($Sync.Steps); OperationId = $Sync.OperationId }
}

function Get-Newest { @(Get-OperationList)[0] }

function New-TestKey { 'HKCU:\Software\ToolboxTest-' + [guid]::NewGuid() }

function Remove-TestKey {
    param([string] $Key)
    if ($Key -like 'HKCU:\Software\ToolboxTest-*') { Remove-Item -LiteralPath $Key -Recurse -Force -ErrorAction SilentlyContinue }
}

function Read-Raw {
    param([string] $Key, [string] $Name)
    $snap = Get-RegSnapshot $Key $Name
    if (-not $snap.existed) { return 'absent' }
    '{0}:{1}' -f $snap.type, (Get-RegComparable $snap.type $snap.value)
}

function New-RegTweak {
    param([string] $Id, [string] $Key, [hashtable] $Values)
    @{ id = $Id; name = $Id; registry = @($Values.Keys | Sort-Object | ForEach-Object {
        @{ path = $Key; name = $_; type = 'DWord'; value = $Values[$_] } }) }
}

function Step-Of {
    param([string] $Kind, [hashtable] $Item)
    @{ Kind = $Kind; Item = $Item }
}

Check 'history: the before state is on disk ahead of the first write' {
    $Toolbox = New-Sandbox
    $seen = @{}
    $state = @{ value = 1 }
    function Get-RegSnapshot { @{ kind = 'registry'; path = 'mock'; name = 'V'; existed = $true; keyExisted = $true; type = 'DWord'; value = $state.value } }
    function Set-RegValue {
        $op = Get-Newest
        $seen.status = $op.status
        $seen.action = $op.actions[0].status
        $seen.before = $op.actions[0].entries[0].before.value
        $seen.backup = Test-Path -LiteralPath (Get-TweakBackupPath 't')
        $state.value = 2
    }
    $run = Invoke-Worker @(Step-Of 'tweak' @{ id = 't'; name = 'T'; registry = @(@{ path = 'mock'; name = 'V'; value = 2 }) })
    $done = Get-Newest
    $run.Failed -eq 0 -and $seen.status -eq 'running' -and $seen.action -eq 'running' -and
    $seen.before -eq 1 -and $seen.backup -and $done.status -eq 'done' -and $done.title -eq 'Apply 1 tweak' -and
    $done.actions[0].entries[0].after.value -eq 2 -and $done.actions[0].backupRecorded
}

Check 'history: a journal that cannot be written blocks the change' {
    $Toolbox = New-Sandbox
    $count = @{ saves = 0; writes = 0; scripts = 0; failFrom = 1 }
    function Save-Operation { $count.saves++; if ($count.saves -ge $count.failFrom) { throw 'disk full' } }
    function Get-RegSnapshot { @{ kind = 'registry'; path = 'mock'; name = 'V'; existed = $false; type = 'DWord' } }
    function Set-RegValue { $count.writes++ }
    function Invoke-CatalogScript { $count.scripts++; $true }
    $tweak = @{ id = 't'; name = 'T'; registry = @(@{ path = 'mock'; name = 'V'; value = 2 }) }
    $first = Invoke-Worker @((Step-Of 'tweak' $tweak), (Step-Of 'script' @{ name = 'S'; run = 'x' }))
    # Second case: only the write-ahead record inside the engine fails.
    $count.saves = 0; $count.failFrom = 2
    $second = Invoke-Worker @(Step-Of 'tweak' $tweak)
    # The failed action is kept, but a later restore must not act on it.
    function Save-Operation {}
    $record = New-Operation -Kind 'run' -Title 't' -Plan @(Step-Of 'tweak' $tweak)
    $Journal = @{ Op = $record; Action = $record.actions[0]; Changed = 0; BackupId = $null }
    function Save-Operation { throw 'disk full' }
    try { Set-CatalogTweak $tweak | Out-Null } catch { }
    $Journal = $null
    $record.actions[0].status = 'failed'
    if ((Get-RestorePlan $record $true).Steps.Count) { throw 'an action that changed nothing is restorable' }
    $first.Failed -eq 2 -and $second.Failed -eq 1 -and $count.writes -eq 0 -and $count.scripts -eq 0 -and
    $first.Log -match 'nothing was changed' -and -not (Test-Path -LiteralPath (Get-TweakBackupPath 't'))
}

Check 'history: every registry type survives restore, and restore of a restore' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'bin' 'Binary' ([byte[]](0, 1, 255))
        Set-RegValue $key 'bin0' 'Binary' ([byte[]]@())
        Set-RegValue $key 'multi' 'MultiString' ([string[]]('a', 'b'))
        Set-RegValue $key 'multi0' 'MultiString' ([string[]]@())
        Set-RegValue $key 'multi1' 'MultiString' ([string[]]@('only'))
        Set-RegValue $key 'expand' 'ExpandString' '%TEMP%\x'
        Set-RegValue $key 'qword' 'QWord' 9223372036854775000
        Set-RegValue $key 'dword' 'DWord' 4294967290
        Set-RegValue $key 'text' 'String' 'caf-e'
        $names = 'bin', 'bin0', 'multi', 'multi0', 'multi1', 'expand', 'qword', 'dword', 'text', 'new'
        $original = @($names | ForEach-Object { Read-Raw $key $_ }) -join ';'
        if ($original -notmatch 'ExpandString:%TEMP%') { throw "unexpected: $original" }

        $values = @{}
        $names | ForEach-Object { $values[$_] = 7 }
        $tweak = New-RegTweak 'types' $key $values
        if ((Invoke-Worker @(Step-Of 'tweak' $tweak)).Failed) { throw 'apply failed' }
        $applied = @($names | ForEach-Object { Read-Raw $key $_ }) -join ';'
        $x = Get-Newest

        $r = Invoke-Worker -Restore $x.id
        if ($r.Failed) { throw $r.Log }
        $after = @($names | ForEach-Object { Read-Raw $key $_ }) -join ';'
        if ($after -cne $original) { throw "restore differs: $after / $original" }
        if (Test-Path -LiteralPath (Get-TweakBackupPath 'types')) { throw 'backup of the first apply stayed' }
        $restore = Get-Newest
        if ($restore.kind -ne 'restore' -or $restore.sourceId -ne $x.id -or $restore.title -ne "Restore: $($x.title)") { throw 'bad restore record' }
        if ((Get-RestoreState (Read-Operation $x.id)) -ne 'restored') { throw 'not marked restored' }
        if ((Invoke-Worker -Restore $x.id).Status -ne 'Nothing left to restore') { throw 'second restore did something' }

        $rr = Invoke-Worker -Restore $restore.id
        if ($rr.Failed) { throw $rr.Log }
        $redone = @($names | ForEach-Object { Read-Raw $key $_ }) -join ';'
        if ($redone -cne $applied) { throw "restore of restore differs: $redone" }
        if ((Get-RestoreState (Read-Operation $x.id)) -ne '') { throw 'flag not cleared' }
        if (-not (Test-Path -LiteralPath (Get-TweakBackupPath 'types'))) { throw 'backup not put back' }

        # ...and an Undo is restorable: Undo works again afterwards.
        if ((Invoke-Worker @(Step-Of 'untweak' $tweak)).Failed) { throw 'undo failed' }
        if ((Invoke-Worker -Restore (Get-Newest).id).Failed) { throw 'restoring the undo failed' }
        if ((@($names | ForEach-Object { Read-Raw $key $_ }) -join ';') -cne $applied) { throw 'undo not restored' }
        Undo-CatalogTweak $tweak | Out-Null
        (@($names | ForEach-Object { Read-Raw $key $_ }) -join ';') -ceq $original
    } finally { Remove-TestKey $key }
}

Check 'history: a later change is left alone and can be retried' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'A' 'DWord' 1
        Set-RegValue $key 'B' 'DWord' 1
        Invoke-Worker @(Step-Of 'tweak' (New-RegTweak 'two' $key @{ A = 2; B = 2 })) | Out-Null
        $x = Get-Newest
        Set-RegValue $key 'A' 'DWord' 9
        $r = Invoke-Worker -Restore $x.id
        $op = Read-Operation $x.id
        if ($r.Failed -ne 1 -or $r.Log -notmatch 'A was changed after that run') { throw $r.Log }
        if ((Get-RegSnapshot $key 'A').value -ne 9 -or (Get-RegSnapshot $key 'B').value -ne 1) { throw 'wrong values' }
        if ($op.actions[0].restored -or -not (Test-Path -LiteralPath (Get-TweakBackupPath 'two'))) { throw 'wrongly completed' }
        Set-RegValue $key 'A' 'DWord' 2
        $r = Invoke-Worker -Restore $x.id
        $r.Failed -eq 0 -and (Get-RegSnapshot $key 'A').value -eq 1 -and
        (Read-Operation $x.id).actions[0].restored -and -not (Test-Path -LiteralPath (Get-TweakBackupPath 'two'))
    } finally { Remove-TestKey $key }
}

Check 'history: actions are restored in reverse order' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'V' 'DWord' 1
        Invoke-Worker @((Step-Of 'tweak' (New-RegTweak 'first' $key @{ V = 2 })),
                        (Step-Of 'tweak' (New-RegTweak 'second' $key @{ V = 3 }))) | Out-Null
        $r = Invoke-Worker -Restore (Get-Newest).id
        $r.Failed -eq 0 -and (Get-RegSnapshot $key 'V').value -eq 1
    } finally { Remove-TestKey $key }
}

Check 'history: an interrupted operation is marked and can be restored' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'A' 'DWord' 1
        Set-RegValue $key 'B' 'DWord' 1
        Invoke-Worker @((Step-Of 'tweak' (New-RegTweak 'cut' $key @{ A = 2; B = 2 })),
                        (Step-Of 'script' @{ name = 'S'; run = 'payloads/_none.ps1' })) | Out-Null
        # What a killed process leaves behind: B never written, nothing recorded after.
        $op = Get-Newest
        $op.status = 'running'
        $op.actions[0].status = 'running'
        $op.actions[0].backupRecorded = $false
        $op.actions[0].backupAfter = $null
        foreach ($entry in $op.actions[0].entries) { $entry.after = $null }
        $op.actions[1].status = 'pending'
        Save-Operation $op
        Set-RegValue $key 'B' 'DWord' 1
        if ((Get-OperationStatus $op) -ne 'interrupted') { throw 'a dead run is shown as running' }
        $mutex = New-ToolboxMutex
        try { if ((Get-OperationStatus $op) -ne 'running') { throw 'a live run is shown as interrupted' } }
        finally { $mutex.Dispose() }

        $r = Invoke-Worker -Restore $op.id
        $marked = Read-Operation $op.id
        $r.Failed -eq 0 -and $marked.status -eq 'interrupted' -and $marked.actions[1].status -eq 'skipped' -and
        (Get-RegSnapshot $key 'A').value -eq 1 -and (Get-RegSnapshot $key 'B').value -eq 1 -and
        -not (Test-Path -LiteralPath (Get-TweakBackupPath 'cut'))
    } finally { Remove-TestKey $key }
}

Check 'history: unreadable files are listed and never touched' {
    $Toolbox = New-Sandbox
    $broken = Join-Path $Toolbox.HistoryDir '20200101-000000-aaaa.json'
    $newer = Join-Path $Toolbox.HistoryDir '20200101-000001-bbbb.json'
    Set-Content -LiteralPath $broken -Value '{ not json'
    Set-Content -LiteralPath $newer -Value '{"schema":2,"id":"20200101-000001-bbbb","status":"running","actions":[]}'
    Set-Content -LiteralPath (Join-Path $Toolbox.HistoryDir 'notes.json') -Value '{}'
    function Invoke-CatalogScript { $true }
    $r = Invoke-Worker @(Step-Of 'script' @{ name = 'S' })
    $list = @(Get-OperationList)
    $summary = Get-OperationCounts $list[0]
    $r.Failed -eq 0 -and $list.Count -eq 3 -and @($list | Where-Object { $_.unreadable }).Count -eq 2 -and
    $summary -eq '1 script' -and (Get-Content -LiteralPath $broken -Raw).Trim() -eq '{ not json' -and
    (Get-Content -LiteralPath $newer -Raw) -match '"running"' -and -not (Test-OperationId '..\..\x')
}

Check 'history: dry runs write nothing' {
    $Toolbox = New-Sandbox
    $Toolbox.DryRun = $true
    $r = Invoke-Worker @(Step-Of 'script' @{ name = 'S' })
    $r.Log -match 'would script' -and -not @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir)
}

Check 'history: services (delayed start) and tasks are restored' {
    $Toolbox = New-Sandbox
    $mock = @{ startup = 'Automatic'; running = $true; delayed = $true; present = $true }
    $tasks = @{ On = 'Ready'; Off = 'Disabled' }
    $sc = New-Object Collections.ArrayList
    function Get-Service { if (-not $mock.present) { Write-Error 'gone' -ErrorId NoServiceFoundForGivenName -ErrorAction Stop }; @{ StartType = $mock.startup; Status = $(if ($mock.running) { 'Running' } else { 'Stopped' }) } }
    function Get-ServiceDelayed { $mock.delayed }
    function Set-Service { param($Name, $StartupType) $mock.startup = $StartupType }
    function Stop-Service { $mock.running = $false }
    function Start-Service { $mock.running = $true }
    function Invoke-CheckedCli { [void]$sc.Add("$($args[0]) $($args[1])"); if ($args[1] -match 'delayed-auto') { $mock.delayed = $true } }
    function Get-ScheduledTask { param($TaskName, $TaskPath) @{ State = $tasks[$TaskName] } }
    function Disable-ScheduledTask { param($TaskName, $TaskPath) $tasks[$TaskName] = 'Disabled' }
    function Enable-ScheduledTask { param($TaskName, $TaskPath) $tasks[$TaskName] = 'Ready' }
    $tweak = @{ id = 'svc'; name = 'Svc'; services = @(@{ name = 'Mock' }); tasks = @('\Mock\On', '\Mock\Off') }

    Invoke-Worker @(Step-Of 'tweak' $tweak) | Out-Null
    if ($mock.startup -ne 'Disabled' -or $mock.running -or $tasks.On -ne 'Disabled') { throw 'apply failed' }
    $x = Get-Newest
    $mock.delayed = $false   # as if something cleared the flag together with the change
    $x.actions[0].entries[0].after.delayed = $false
    Save-Operation $x
    $r = Invoke-Worker -Restore $x.id
    if ($r.Failed) { throw $r.Log }
    if ($mock.startup -ne 'Automatic' -or -not $mock.running -or -not $mock.delayed) { throw 'service not restored' }
    if (($sc -join '|') -notmatch 'sc\.exe config "Mock" start= delayed-auto') { throw "sc calls: $($sc -join '|')" }
    if ($tasks.On -ne 'Ready' -or $tasks.Off -ne 'Disabled') { throw 'tasks not restored' }

    # A service that has since been removed is a warning, not a failure.
    Invoke-Worker @(Step-Of 'tweak' $tweak) | Out-Null
    $mock.present = $false
    $r = Invoke-Worker -Restore (Get-Newest).id
    $gone = Invoke-Worker @(Step-Of 'untweak' $tweak)
    $r.Failed -eq 0 -and $r.Log -match 'no longer exists' -and $gone.Failed -eq 0
}

Check 'history: undo tries every entry and keeps the backup on failure' {
    $Toolbox = New-Sandbox
    $tried = New-Object Collections.ArrayList
    function Restore-RegSnapshot { [void]$tried.Add($args[0].name); if ($args[0].name -ne 'C') { throw "no $($args[0].name)" } }
    Save-TweakBackup 'multi' @(@{ kind = 'registry'; name = 'A' }, @{ kind = 'registry'; name = 'B' }, @{ kind = 'registry'; name = 'C' })
    try { Undo-CatalogTweak @{ id = 'multi' } | Out-Null; throw 'did not fail' }
    catch { $message = $_.Exception.Message }
    ($tried -join '') -eq 'ABC' -and $message -match 'no A' -and $message -match 'no B' -and
    (Test-Path -LiteralPath (Get-TweakBackupPath 'multi'))
}

Check 'history: a failed refresh is retried' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    $calls = @{ n = 0; fail = $false }
    function Invoke-Payload { $calls.n++; if ($calls.fail) { throw 'refresh failed' }; $true }
    try {
        Set-RegValue $key 'V' 'DWord' 1
        $tweak = New-RegTweak 'refresh' $key @{ V = 2 }
        $tweak.apply = 'payloads/apply.ps1'; $tweak.undo = 'payloads/undo.ps1'
        Invoke-Worker @(Step-Of 'tweak' $tweak) | Out-Null
        $x = Get-Newest
        $calls.n = 0; $calls.fail = $true
        $first = Invoke-Worker -Restore $x.id
        if ($first.Failed -ne 1 -or (Read-Operation $x.id).actions[0].restored) { throw 'should have failed' }
        $calls.fail = $false
        $second = Invoke-Worker -Restore $x.id
        $second.Failed -eq 0 -and $calls.n -eq 2 -and (Read-Operation $x.id).actions[0].restored
    } finally { Remove-TestKey $key }
}

Check 'history: power plan and hibernation are captured and restored' {
    $Toolbox = New-Sandbox
    $old = [string][guid]::NewGuid()
    $owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
    $mock = @{ active = $old; list = @($old); hibernate = $true }
    function Invoke-CheckedCli {
        param($FilePath, $Arguments, [switch] $Quiet)
        $parts = ([string]$Arguments).Split(' ')
        switch ($parts[0]) {
            '/list' { @{ Output = ($mock.list -join ' ') } }
            '/getactivescheme' { @{ Output = "GUID: $($mock.active)" } }
            '/duplicatescheme' { $mock.list += $parts[2] }
            '/setactive' { $mock.active = $parts[1] }
            '/delete' { $mock.list = @($mock.list | Where-Object { $_ -ne $parts[1] }) }
            '/hibernate' { $mock.hibernate = ($parts[1] -eq 'on') }
        }
    }
    function Get-HibernationState { @{ kind = 'hibernation'; enabled = $mock.hibernate } }
    $plan = @($Toolbox.Manifest.tweaks | Where-Object { $_.id -in 'ultimate-power-plan', 'disable-hibernation' } |
        ForEach-Object { Step-Of 'tweak' $_ })
    if ($plan.Count -ne 2 -or -not ($plan[0].Item.capture -and $plan[1].Item.capture)) { throw 'catalog lacks capture' }
    $run = Invoke-Worker $plan
    if ($run.Failed -or $mock.active -ne $owned -or $mock.hibernate) { throw $run.Log }
    $x = Get-Newest
    $r = Invoke-Worker -Restore $x.id
    if ($r.Failed -or $mock.active -ne $old -or $mock.list -contains $owned -or -not $mock.hibernate) { throw $r.Log }
    $rr = Invoke-Worker -Restore (Get-Newest).id
    if ($rr.Failed -or $mock.active -ne $owned -or $mock.hibernate) { throw $rr.Log }
    foreach ($step in $plan) { Undo-CatalogTweak $step.Item | Out-Null }
    $mock.active -eq $old -and $mock.hibernate -and $mock.list -notcontains $owned
}

Check 'history: hibernation counts as on only where it can be restored' {
    $missing = [pscustomobject]@{ HibernateEnabledDefault = 1 }
    -not (Get-HibernationState -Power $missing -HasFile $false).enabled -and
    (Get-HibernationState -Power $missing -HasFile $true).enabled -and
    (Get-HibernationState -Power ([pscustomobject]@{ HibernateEnabled = 1 }) -HasFile $false).enabled -and
    -not (Get-HibernationState -Power ([pscustomobject]@{ HibernateEnabled = 0 }) -HasFile $true).enabled
}

Check 'history: the 1.1 power plan record still decides where Undo returns' {
    $Toolbox = New-Sandbox
    $previous = [string][guid]::NewGuid()
    $owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
    $mock = @{ active = $owned; list = @($previous, $owned) }
    function Invoke-CheckedCli {
        param($FilePath, $Arguments, [switch] $Quiet)
        $parts = ([string]$Arguments).Split(' ')
        switch ($parts[0]) {
            '/list' { @{ Output = ($mock.list -join ' ') } }
            '/getactivescheme' { @{ Output = $mock.active } }
            '/setactive' { $mock.active = $parts[1] }
            '/delete' { $mock.list = @($mock.list | Where-Object { $_ -ne $parts[1] }) }
            '/duplicatescheme' { $mock.list += $parts[2] }
            default { throw "unexpected $Arguments" }
        }
    }
    $tweak = @($Toolbox.Manifest.tweaks | Where-Object { $_.id -eq 'ultimate-power-plan' })[0]
    $state = @{ previous = $previous; target = $owned; created = $true } | ConvertTo-Json
    Set-Content -LiteralPath (Get-LegacyPowerPlanFile) -Value $state -Encoding UTF8

    # Undo straight after upgrading: no backup, so the payload runs, and it is restorable.
    if ((Invoke-Worker @(Step-Of 'untweak' $tweak)).Failed -or $mock.active -ne $previous) { throw 'payload undo' }
    if ((Invoke-Worker -Restore (Get-Newest).id).Failed -or $mock.active -ne $owned) { throw 'restore of 1.1 undo' }
    if ((Invoke-Worker @(Step-Of 'untweak' $tweak)).Failed -or $mock.active -ne $previous) { throw 'undo again' }

    # Re-apply on top of 1.1: Undo must still return to the 1.1 record.
    $mock.active = $owned; $mock.list = @($previous, $owned)
    Set-Content -LiteralPath (Get-LegacyPowerPlanFile) -Value $state -Encoding UTF8
    if ((Invoke-Worker @(Step-Of 'tweak' $tweak)).Failed) { throw 'apply' }
    if (-not (Test-Path -LiteralPath (Get-LegacyPowerPlanFile))) { throw 'apply removed the state file' }
    Undo-CatalogTweak $tweak | Out-Null
    $mock.active -eq $previous -and $mock.list -notcontains $owned -and
    -not (Test-Path -LiteralPath (Get-LegacyPowerPlanFile))
}

Check 'history: backups written by 1.0 and 1.1 still undo' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    $svc = @{ startup = 'Disabled'; running = $false; sc = 0 }
    function Get-Service { @{ StartType = $svc.startup; Status = 'Stopped' } }
    function Get-ServiceDelayed { $false }
    function Set-Service { param($Name, $StartupType) $svc.startup = $StartupType }
    function Start-Service { $svc.running = $true }
    function Invoke-CheckedCli { $svc.sc++ }
    function Enable-ScheduledTask { throw 'unknown state must stay' }
    try {
        Set-RegValue $key 'V' 'DWord' 2
        $old = @(
            @{ kind = 'registry'; path = $key; name = 'V'; existed = $true; value = 1; type = 'DWord' },
            @{ kind = 'service'; name = 'Mock'; startup = 'Automatic'; running = $true },
            @{ kind = 'task'; name = '\Mock\Unknown' })
        $old | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Get-TweakBackupPath 'old') -Encoding UTF8
        $r = Invoke-Worker @(Step-Of 'untweak' @{ id = 'old'; name = 'Old' })
        $r.Failed -eq 0 -and (Get-RegSnapshot $key 'V').value -eq 1 -and $svc.startup -eq 'Automatic' -and
        $svc.running -and $svc.sc -eq 0 -and -not (Test-Path -LiteralPath (Get-TweakBackupPath 'old'))
    } finally { Remove-TestKey $key }
}

Check 'history: only apps the run demonstrably added or removed are touched' {
    $Toolbox = New-Sandbox
    $world = @{ added = $false; had = $true; ghost = $false; gone = $true; store = $true; scans = 0 }
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState { param($Apps) $world.scans++; , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Install-CatalogApp { param($App) [void]$calls.Add("+$($App.id)"); if ($App.id -ne 'ghost') { $world[$App.id] = $true }; $true }
    function Uninstall-CatalogApp { param($App) [void]$calls.Add("-$($App.id)"); $world[$App.id] = $false; $true }
    function Invoke-CatalogScript { $true }
    $app = { param($id) @{ id = $id; name = $id; install = @(@{ type = 'winget'; id = $id }) } }
    $store = @{ id = 'store'; name = 'store'; uninstall = @(@{ type = 'appx'; id = 'x' }) }
    $Toolbox.Reinstall = $true   # 'had' must reach the installer for this check

    Invoke-Worker @(Step-Of 'script' @{ name = 'S' }) | Out-Null
    if ($world.scans) { throw 'detection ran without apps' }
    Invoke-Worker @((Step-Of 'install' (& $app 'added')), (Step-Of 'install' (& $app 'had')), (Step-Of 'install' (& $app 'ghost'))) | Out-Null
    $installs = Get-Newest
    Invoke-Worker @((Step-Of 'uninstall' (& $app 'gone')), (Step-Of 'uninstall' $store)) | Out-Null
    $removals = Get-Newest
    if ($world.scans -ne 4) { throw "scans: $($world.scans)" }
    if ($installs.title -ne 'Install 3 apps') { throw $installs.title }

    $calls.Clear()
    $plain = Invoke-Worker -Restore $installs.id
    if ($calls.Count -or $plain.Failed) { throw 'apps touched without being asked' }
    if ($plain.Status -ne 'Only apps are left to restore' -or $plain.Log -notmatch "TOOLBOX_RESTORE_APPS='1'" -or
        $plain.Log -match 'Nothing left') { throw "apps-only message: $($plain.Log)" }
    $r = Invoke-Worker -Restore $installs.id -Apps
    if (($calls -join ' ') -ne '-added' -or $r.Failed -or $r.Log -notmatch 'had : app skipped') { throw "$calls $($r.Log)" }
    $undone = Get-Newest
    # 'had' and 'ghost' can never be restored, so now nothing is left, apps or not.
    if ((Invoke-Worker -Restore $installs.id).Status -ne 'Nothing left to restore') { throw 'still offers apps' }
    $calls.Clear()
    $r = Invoke-Worker -Restore $removals.id -Apps
    if (($calls -join ' ') -ne '+gone' -or $r.Failed -or $r.Log -notmatch 'store : reinstall it from the Microsoft Store') { throw "$calls $($r.Log)" }
    $calls.Clear()
    $r = Invoke-Worker -Restore $undone.id -Apps
    ($calls -join ' ') -eq '+added' -and $r.Failed -eq 0 -and -not (Read-Operation $installs.id).actions[0].restored
}

Check 'history: another user account does not get its HKCU values written' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'V' 'DWord' 1
        Invoke-Worker @(Step-Of 'tweak' (New-RegTweak 'sid' $key @{ V = 2 })) | Out-Null
        $x = Get-Newest
        function Get-CurrentSid { 'S-1-5-21-other' }
        $r = Invoke-Worker -Restore $x.id
        $r.Failed -eq 1 -and $r.Log -match 'another user account' -and (Get-RegSnapshot $key 'V').value -eq 2
    } finally { Remove-TestKey $key }
}

Check 'history: a second operation is refused while one runs' {
    $Toolbox = New-Sandbox
    $mutex = New-ToolboxMutex
    if (-not (Enter-ToolboxMutex $mutex)) { throw 'could not take the mutex' }
    try {
        function Start-InstallerGuard { }   # the real one writes to HKLM
        if (-not (Start-ToolboxPlan @(Step-Of 'script' @{ name = 'S'; run = 'payloads/_none.ps1' }))) { throw 'refused' }
        if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
        $Sync.Shell.Dispose(); $Sync.Shell = $null
        $line = ''; $lines = @()
        while ($Sync.LogQueue.TryDequeue([ref]$line)) { $lines += $line }
        $Sync.Failed -eq 1 -and $Sync.Error -match 'Another Toolbox operation' -and
        ($lines -match 'Nothing was changed') -and -not @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir)
    } finally { $mutex.ReleaseMutex(); $mutex.Dispose(); $Sync.Error = '' }
}

# Second group: keeps each process short (the headless check starts several).
$CheckGroup = 'history-front'

Check 'history: the worker runspace records and restores a tweak' {
    # In-thread checks cannot notice a function missing from the runspace.
    $Toolbox = New-Sandbox
    $key = New-TestKey
    $run = {
        param($Plan, $Restore)
        function Start-InstallerGuard { }   # the real one writes to HKLM
        if (-not (Start-ToolboxPlan -Plan $Plan -Restore $Restore)) { throw 'refused' }
        if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
        $Sync.Shell.Dispose(); $Sync.Shell = $null
        $line = ''; $lines = @()
        while ($Sync.LogQueue.TryDequeue([ref]$line)) { $lines += $line }
        if ($Sync.Failed) { throw ($lines -join ' / ') }
    }
    try {
        Set-RegValue $key 'V' 'DWord' 1
        & $run @(Step-Of 'tweak' (New-RegTweak 'live' $key @{ V = 2 })) $null
        $x = Get-Newest
        & $run $null @{ Id = $x.id; Apps = $false }
        (Get-RegSnapshot $key 'V').value -eq 1 -and (Read-Operation $x.id).actions[0].restored -and
        (Get-Newest).status -eq 'done'
    } finally { Remove-TestKey $key }
}

Check 'history: the runspace gets every function it calls' {
    $defined = @{}
    foreach ($file in Get-ChildItem (Join-Path $root 'src') -Filter *.ps1 | Where-Object { $_.Name -ne '00-Preflight.ps1' }) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
        foreach ($def in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
            $defined[$def.Name] = $true
        }
    }
    $ast = [System.Management.Automation.Language.Parser]::ParseInput(
        (Get-WorkerPrelude) + "`n" + $WorkerBody.ToString(), [ref]$null, [ref]$null)
    $missing = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) |
        ForEach-Object { $_.GetCommandName() } |
        Where-Object { $_ -and $defined[$_] -and $WorkerFunctions -notcontains $_ } | Select-Object -Unique)
    if ($missing) { throw "not injected: $($missing -join ', ')" }
    $true
}

function Get-PreflightCode {
    # Preflight cannot be loaded as a whole (it relaunches), only its functions.
    param([string[]] $Names)
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'src\00-Preflight.ps1'), [ref]$null, [ref]$null)
    $defs = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in $Names }, $true))
    if ($defs.Count -ne $Names.Count) { throw "preflight lacks one of: $($Names -join ', ')" }
    [scriptblock]::Create(($defs | ForEach-Object { $_.Extent.Text }) -join "`n")
}

Check 'history: PowerShell 7 hands over to 5.1, and only when needed' {
    . (Get-PreflightCode 'Get-LaunchAction')
    # mode, edition, elevated, STA, dry run -> action
    $cases = @(
        @('gui',      'Core',    $true,  $true,  $false, 'inline'),
        @('gui',      'Core',    $true,  $false, $false, 'inline'),
        @('gui',      'Core',    $false, $true,  $false, 'elevated'),
        @('gui',      'Core',    $false, $true,  $true,  'inline'),
        @('gui',      'Core',    $false, $false, $true,  'inline'),
        @('headless', 'Core',    $true,  $false, $false, 'inline'),
        @('headless', 'Core',    $false, $true,  $false, 'elevated'),
        @('headless', 'Core',    $true,  $true,  $true,  'stay'),
        @('restore',  'Core',    $true,  $true,  $false, 'inline'),
        @('restore',  'Core',    $false, $true,  $false, 'elevated'),
        @('restore',  'Core',    $false, $true,  $true,  'inline'),
        @('history',  'Core',    $false, $true,  $false, 'inline'),
        @('history',  'Core',    $true,  $true,  $true,  'inline'),
        @('list',     'Core',    $false, $true,  $false, 'stay'),
        @('gui',      'Desktop', $true,  $true,  $false, 'stay'),
        @('gui',      'Desktop', $true,  $false, $false, 'elevated'),
        @('gui',      'Desktop', $false, $true,  $false, 'elevated'),
        @('gui',      'Desktop', $false, $false, $true,  'refuse'),
        @('headless', 'Desktop', $true,  $false, $false, 'stay'),
        @('headless', 'Desktop', $false, $false, $false, 'elevated'),
        @('restore',  'Desktop', $false, $false, $true,  'stay'),
        @('history',  'Desktop', $false, $false, $false, 'stay'))
    foreach ($c in $cases) {
        $got = Get-LaunchAction -Mode $c[0] -Edition $c[1] -Elevated $c[2] -Sta $c[3] -DryRun $c[4]
        if ($got -ne $c[5]) { throw "$($c -join ' ') -> $got" }
    }
    # No loop: what the relaunched 5.1 process decides is never 'inline'.
    foreach ($mode in 'gui', 'headless', 'restore', 'history', 'list') {
        foreach ($bits in 0..7) {
            if ((Get-LaunchAction $mode 'Desktop' ([bool]($bits -band 1)) ([bool]($bits -band 2)) ([bool]($bits -band 4))) -eq 'inline') { throw "loop: $mode $bits" }
        }
    }
    $true
}

Check 'history: the 5.1 relaunch keeps console, exit code and variables' {
    . (Get-PreflightCode 'ConvertTo-PSLiteral', 'ConvertTo-NativeArgument', 'Get-InlineArguments', 'Restart-ToolboxInline', 'Test-ToolboxFile')
    $url = Get-InlineArguments -Mode 'restore' -BaseUrl 'https://t.example.com'
    $gui = Get-InlineArguments -Mode 'gui' -File 'C:\a b\toolbox.ps1' -BaseUrl 'https://t.example.com'
    if ($url -notmatch "-Command `"irm 'https://t\.example\.com' \| iex`"\z" -or $url -match '-STA') { throw $url }
    if ($gui -notmatch '-STA' -or $gui -notmatch '-File "C:\\a b\\toolbox\.ps1"\z') { throw $gui }

    # A real child process, with a stub in place of Toolbox.
    $dir = Join-Path $testDir 'in line'
    $out = Join-Path $dir 'out.txt'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $stub = Join-Path $dir 'toolbox.ps1'
    Set-Content -LiteralPath $stub -Value @(
        '#region 00-Preflight.ps1'
        '$info = $PSVersionTable.PSEdition, $env:TOOLBOX_RESTORE, "[$env:TOOLBOX_KEEPOPEN]", $env:PSModulePath'
        '[IO.File]::WriteAllText((Join-Path $PSScriptRoot "out.txt"), ($info -join "|"))'
        'exit 7')
    $wrapper = Join-Path $dir 'setup.ps1'
    Set-Content -LiteralPath $wrapper -Value 'irm https://t.example.com | iex'
    if (-not (Test-ToolboxFile $stub) -or (Test-ToolboxFile $wrapper) -or (Test-ToolboxFile '')) { throw 'entry file detection' }

    $saved = @{ m = $env:PSModulePath; r = $env:TOOLBOX_RESTORE; k = $env:TOOLBOX_KEEPOPEN }
    $Toolbox = @{ Mode = 'restore'; BaseUrl = $dir }
    try {
        $env:PSModulePath = 'C:\pwsh7\Modules'; $env:TOOLBOX_RESTORE = "it's"; $env:TOOLBOX_KEEPOPEN = $null
        foreach ($file in $stub, '') {   # '' = irm | iex with a folder as TOOLBOX_BASE
            if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }
            $code = Restart-ToolboxInline -File $file
            $seen = [IO.File]::ReadAllText($out)
            if ($code -ne 7) { throw "exit code $code" }
            if (-not $seen.StartsWith("Desktop|it's|[]|")) { throw $seen }
            if ($seen -match 'pwsh7' -or $seen -notmatch 'WindowsPowerShell\\v1\.0\\Modules') { throw "module path: $seen" }
            if ($env:PSModulePath -ne 'C:\pwsh7\Modules') { throw 'caller lost its PSModulePath' }
        }
    } finally { $env:PSModulePath = $saved.m; $env:TOOLBOX_RESTORE = $saved.r; $env:TOOLBOX_KEEPOPEN = $saved.k }
    $true
}

Check 'history: the elevated relaunch survives apostrophes in paths' {
    . (Get-PreflightCode 'ConvertTo-PSLiteral', 'Get-EnvCarryOver', 'Get-ElevatedCommand')
    $folder = Join-Path $testDir "O'Brien's tools"
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $file = Join-Path $folder 'toolbox.ps1'
    Set-Content -LiteralPath $file -Value '"ran:$env:TOOLBOX_BASE"'
    $Toolbox = $Toolbox.Clone()
    $Toolbox.BaseUrl = $folder; $Toolbox.Mode = 'gui'
    $saved = $env:TOOLBOX_BASE
    try { $out = & ([scriptblock]::Create((Get-ElevatedCommand -File $file))) }
    finally { $env:TOOLBOX_BASE = $saved }
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput((Get-ElevatedCommand), [ref]$null, [ref]$errors)
    $out -eq "ran:$folder" -and -not $errors
}

Check 'history: files from before the first lockdown are not trusted' {
    . (Get-PreflightCode 'New-ToolboxAcl', 'Test-ToolboxAcl', 'Assert-NotReparsePoint', 'Move-UntrustedHistory', 'Protect-ToolboxData')
    # Setting the owner needs elevation, so the ACL calls are recorded instead.
    $state = @{}
    $log = New-Object Collections.ArrayList
    $said = New-Object Collections.ArrayList
    function Test-FolderProtected { param($Path) [bool]$state[$Path] }
    function Set-FolderAcl {
        param($Path, $Acl)
        $state[$Path] = Test-ToolboxAcl $Acl
        [void]$log.Add(('{0}:{1}:{2}' -f (Split-Path $Path -Leaf), $state[$Path], @([IO.Directory]::GetFiles($Path, '*.json')).Count))
    }
    function Reset-FileAcl { param($Path) [void]$log.Add('file:' + (Split-Path $Path -Leaf)) }
    function Write-Host { param($Object, $ForegroundColor) [void]$said.Add("$Object") }
    $name = '20260101-000000-aaaa.json'

    foreach ($case in @(@($false, $false), @($true, $false), @($false, $true), @($true, $true))) {
        $Toolbox = New-Sandbox
        $state.Clear(); $log.Clear(); $said.Clear()
        $state[$Toolbox.DataDir] = $case[0]; $state[$Toolbox.HistoryDir] = $case[1]
        [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir $name), 'planted')
        [IO.File]::WriteAllText((Join-Path $Toolbox.BackupDir 'old.json'), 'backup')
        Protect-ToolboxData
        $files = @([IO.Directory]::GetFiles($Toolbox.HistoryDir))
        $listed = @(Get-OperationList).Count
        if ($files.Count -ne 1 -or [IO.File]::ReadAllText($files[0]) -ne 'planted') { throw 'a history file was lost' }
        if ($log -notcontains 'file:old.json') { throw 'backup was not kept' }
        if ($case[0] -and $case[1]) {
            if ($listed -ne 1 -or $said.Count -or $log -notcontains "file:$name") { throw "protected folder: $($log -join ' ')" }
        } else {
            if ($listed -or $files[0] -notlike "*\$name.untrusted-*" -or "$said" -notmatch 'not trusted') { throw "case $case : $($log -join ' ')" }
            # Not marked as protected while the planted file still has its name.
            $steps = @($log | Where-Object { $_ -like '*:*:*' -and $_ -notlike 'backups:*' })[-2..-1] -join ' '
            if ($steps -notmatch '^history:False:1 history:True:0$') { throw $steps }
        }
        # A record written from now on is trusted by the next run.
        [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir '20260102-000000-bbbb.json'), 'new')
        $said.Clear()
        Protect-ToolboxData
        if ($said.Count -or @(Get-OperationList).Count -ne ($listed + 1)) { throw 'second run distrusted its own files' }
    }

    # The owner and the inheritance flag decide.
    $good = New-ToolboxAcl
    $inherits = New-ToolboxAcl; $inherits.SetAccessRuleProtection($false, $false)
    $user = New-ToolboxAcl; $user.SetOwner([Security.Principal.WindowsIdentity]::GetCurrent().User)
    $system = New-ToolboxAcl; $system.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-18')))
    . (Get-PreflightCode 'Test-FolderProtected')
    (Test-ToolboxAcl $good) -and (Test-ToolboxAcl $system) -and -not (Test-ToolboxAcl $inherits) -and
    -not (Test-ToolboxAcl $user) -and -not (Test-FolderProtected $testDir)
}

Check 'history: the data folder ACL lets users read only' {
    . (Get-PreflightCode 'New-ToolboxAcl')
    $acl = New-ToolboxAcl
    $type = [Security.Principal.SecurityIdentifier]
    $rules = @($acl.GetAccessRules($true, $true, $type))
    $users = @($rules | Where-Object { $_.IdentityReference.Value -eq 'S-1-5-32-545' })
    $write = [Security.AccessControl.FileSystemRights]'WriteData, AppendData, Delete, ChangePermissions, TakeOwnership'
    $full = @($rules | Where-Object { $_.FileSystemRights -eq 'FullControl' } | ForEach-Object { $_.IdentityReference.Value } | Sort-Object)
    $acl.AreAccessRulesProtected -and $acl.GetOwner($type).Value -eq 'S-1-5-32-544' -and $rules.Count -eq 3 -and
    ($full -join ',') -eq 'S-1-5-18,S-1-5-32-544' -and $users.Count -eq 1 -and -not ($users[0].FileSystemRights -band $write) -and
    -not ($rules | Where-Object { $_.InheritanceFlags -ne 'ContainerInherit, ObjectInherit' })
}

Check 'history: the tab renders and the confirmation offers the right buttons' {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    $Toolbox = New-Sandbox
    $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$Xaml)))
    $Ui = @{ HistoryList = $window.FindName('HistoryList'); HistoryEmpty = $window.FindName('HistoryEmpty') }
    Update-HistoryList
    if ($Ui.HistoryEmpty.Visibility -ne 'Visible') { throw 'no empty hint' }

    $apps = New-Operation -Kind 'run' -Title 'Install 1 app' -Plan @(Step-Of 'install' @{ id = 'a'; name = 'A'; install = @(@{ type = 'winget' }) })
    $apps.status = 'done'
    $apps.actions[0].status = 'ok'; $apps.actions[0].installedBefore = $false; $apps.actions[0].installedAfter = $true
    Save-Operation $apps
    $tweaks = New-Operation -Kind 'run' -Title 'Apply 2 tweaks' -Plan @((Step-Of 'tweak' @{ id = 'x'; name = 'X' }), (Step-Of 'tweak' @{ id = 'y'; name = 'Y' }))
    $tweaks.started = [DateTime]::UtcNow.AddMinutes(1).ToString('o')
    $tweaks.status = 'failed'
    $tweaks.actions[0].status = 'ok'; $tweaks.actions[0].restored = $true; $tweaks.actions[1].status = 'failed'
    $tweaks.actions[1].backupRecorded = $true
    Save-Operation $tweaks
    Set-Content -LiteralPath (Join-Path $Toolbox.HistoryDir '20200101-000000-aaaa.json') -Value 'junk'

    Update-HistoryList
    $items = @($Ui.HistoryList.Items)
    $one = Get-RestoreSummary (Read-Operation $tweaks.id)
    $two = Get-RestoreSummary (Read-Operation $apps.id)
    # Enter must not mean "and uninstall the apps".
    if ($two.Default -ne 'No' -or $one.Default -ne 'OK') { throw "defaults: $($one.Default), $($two.Default)" }
    $show = (Get-Command Start-HistoryRestore).Definition
    if ($show -notmatch '(?s)MessageBox\]::Show\(.*?\$summary\.Default\)') { throw 'the box ignores the default' }
    $items.Count -eq 3 -and $items[0].Tag -eq $tweaks.id -and -not $items[2].IsEnabled -and
    (Get-RestoreState (Read-Operation $tweaks.id)) -eq 'partly restored' -and
    $one.Buttons -eq 'OKCancel' -and $one.Text -match 'Restore settings: Y' -and $one.Text -notmatch 'settings: X' -and
    $two.Buttons -eq 'YesNoCancel' -and $two.Text -match 'Uninstall app: A' -and $Ui.HistoryEmpty.Visibility -eq 'Collapsed'
}

Check 'history: headless listing, dry-run restore and bad input' {
    # The built script derives its data folder from %ProgramData%.
    $saved = $env:ProgramData
    $env:ProgramData = Join-Path $testDir ('pd-' + [guid]::NewGuid().ToString('N'))
    $Toolbox = New-Sandbox
    $Toolbox.DataDir = Join-Path $env:ProgramData 'Toolbox'
    $Toolbox.HistoryDir = Join-Path $Toolbox.DataDir 'history'
    try {
        $op = New-Operation -Kind 'run' -Title 'Dev machine' -Plan @(
            (Step-Of 'tweak' @{ id = 'x'; name = 'Sample tweak' }), (Step-Of 'script' @{ name = 'Sample script' }))
        $op.status = 'done'
        foreach ($action in $op.actions) { $action.status = 'ok' }
        $op.actions[0].backupRecorded = $true
        Save-Operation $op
        $before = [IO.File]::ReadAllText((Get-OperationPath $op.id))

        $list = Invoke-BuiltScript @{ TOOLBOX_HISTORY = '1'; TOOLBOX_DRYRUN = '0' }
        if ($list.ExitCode -ne 0 -or $list.Output -notmatch [regex]::Escape($op.id) -or
            $list.Output -notmatch 'Dev machine' -or $list.Output -notmatch '1 tweak, 1 script') { throw $list.Output }
        $dry = Invoke-BuiltScript @{ TOOLBOX_RESTORE = 'last' }
        if ($dry.ExitCode -ne 0 -or $dry.Output -notmatch 'would restore: Sample tweak' -or
            $dry.Output -notmatch 'Sample script : a script cannot be restored') { throw $dry.Output }
        $appsOnly = New-Operation -Kind 'run' -Title 'Install 1 app' -Plan @(
            Step-Of 'install' @{ id = 'a'; name = 'Sample app'; install = @(@{ type = 'winget'; id = 'a' }) })
        $appsOnly.status = 'done'; $appsOnly.actions[0].status = 'ok'
        $appsOnly.actions[0].installedBefore = $false; $appsOnly.actions[0].installedAfter = $true
        Save-Operation $appsOnly
        $dry = Invoke-BuiltScript @{ TOOLBOX_RESTORE = $appsOnly.id }
        if ($dry.ExitCode -ne 0 -or $dry.Output -notmatch 'Only apps are left' -or $dry.Output -match 'Nothing left') { throw $dry.Output }
        $dry = Invoke-BuiltScript @{ TOOLBOX_RESTORE = $appsOnly.id; TOOLBOX_RESTORE_APPS = '1' }
        if ($dry.ExitCode -ne 0 -or $dry.Output -notmatch 'would uninstall: Sample app') { throw $dry.Output }
        [IO.File]::Delete((Get-OperationPath $appsOnly.id))
        foreach ($extra in @{ TOOLBOX_PRESET = 'minimal' }, @{ TOOLBOX_APPS = 'git' }, @{ TOOLBOX_ACTION = 'install' }) {
            $bad = Invoke-BuiltScript ($extra + @{ TOOLBOX_RESTORE = $op.id })
            if ($bad.ExitCode -ne 2 -or $bad.Output -notmatch 'cannot be combined' -or $bad.Output -match 'would') { throw $bad.Output }
        }
        $unknown = Invoke-BuiltScript @{ TOOLBOX_RESTORE = '20000101-000000-0000' }
        if ($unknown.ExitCode -ne 2) { throw "unknown id: $($unknown.ExitCode)" }
        [IO.File]::ReadAllText((Get-OperationPath $op.id)) -ceq $before -and
        @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count -eq 1
    } finally { $env:ProgramData = $saved }
}
