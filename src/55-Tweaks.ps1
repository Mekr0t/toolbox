# =============================================================================
#  Toolbox :: tweaks (registry / services / scheduled tasks / scripts)
# =============================================================================
# Every tweak that touches the registry or a service writes the previous state
# to %ProgramData%\Toolbox\backups\<id>.json first, so "Undo" works even for
# tweaks that never declared an explicit undo value.

function Get-TweakBackupPath {
    param([string] $Id)
    Join-Path $Toolbox.BackupDir ("$Id.json")
}

function Save-TweakBackup {
    param([string] $Id, [object[]] $Entries)
    if (-not $Entries) { return }
    $file = Get-TweakBackupPath $Id
    if (Test-Path $file) { return }   # keep the ORIGINAL state, not the last one
    Write-AtomicFile -Path $file -Text (ConvertTo-Json -InputObject $Entries -Depth 8) -NoReplace
}

function Get-TweakBackup {
    <#  Reads the recorded pre-tweak state.
        NB: do NOT wrap this in @(). ConvertTo-Hashtable returns an array that
        is itself array-wrapped, so @() leaves the whole list sitting in element
        zero -- every entry then reads as a non-hashtable and Get-ItemProp hands
        back defaults, which is an empty registry path. Single-entry backups
        survive that by accident, which is how it reached a real machine. #>
    param([string] $Id)
    $file = Get-TweakBackupPath $Id
    if (-not (Test-Path $file)) { return @() }
    ConvertTo-Hashtable ((Get-Content -LiteralPath $file -Raw) | ConvertFrom-Json)
}

function ConvertTo-RegData {
    # JSON turns byte[] and string[] into object[], and a DWord above 0x7FFFFFFF
    # does not fit the Int32 the registry API expects.
    param([string] $Type, $Value)
    switch ($Type) {
        { $_ -in 'Binary', 'None' } { return , ([byte[]]@($Value)) }
        'MultiString' { return , ([string[]]@($Value)) }
        'DWord' {
            $number = [long]$Value
            if ($number -gt [int]::MaxValue) { $number -= 4294967296 }
            return [int]$number
        }
        'QWord' { return [long]$Value }
        default { return [string]$Value }
    }
}

function Get-RegComparable {
    param([string] $Type, $Value)
    $data = ConvertTo-RegData $Type $Value
    if ($data -is [byte[]]) { return [Convert]::ToBase64String($data) }
    if ($data -is [string[]]) { return "$($data.Count):" + ($data -join [string][char]0) }
    [string]$data
}

function Set-RegValue {
    param([string] $Path, [string] $Name, [string] $Type = 'DWord', $Value)
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    [Microsoft.Win32.Registry]::SetValue($key.Name, $Name, (ConvertTo-RegData $Type $Value), $Type)
}

function Get-RegSnapshot {
    param([string] $Path, [string] $Name)
    $snap = @{ kind = 'registry'; path = $Path; name = $Name; existed = $false; value = $null; type = 'DWord' }
    $snap.keyExisted = Test-Path -LiteralPath $Path -ErrorAction Stop
    if ($snap.keyExisted) {
        $key = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($key.GetValueNames() -contains $Name) {
            $snap.type = [string]$key.GetValueKind($Name)
            $snap.value = $key.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
            $snap.existed = $true
        }
    }
    $snap
}

function Restore-RegSnapshot {
    param([hashtable] $Entry)
    if ($Entry.existed) {
        Set-RegValue $Entry.path $Entry.name $Entry.type $Entry.value
    } elseif (Test-Path -LiteralPath $Entry.path -ErrorAction Stop) {
        $key = Get-Item -LiteralPath $Entry.path -ErrorAction Stop
        if ($key.GetValueNames() -contains $Entry.name) {
            # The registry provider cannot reliably address unnamed values on PS 5.1.
            $hive, $subkey = $key.Name.Split('\', 2)
            $base = switch ($hive) {
                'HKEY_CURRENT_USER' { [Microsoft.Win32.Registry]::CurrentUser }
                'HKEY_LOCAL_MACHINE' { [Microsoft.Win32.Registry]::LocalMachine }
                default { throw "Unsupported registry hive $hive" }
            }
            $writable = $base.OpenSubKey($subkey, $true)
            try { $writable.DeleteValue([string]$Entry.name) }
            finally { if ($writable) { $writable.Dispose() } }
        }
        if ($Entry.removeEmptyKey -and -not $Entry.keyExisted -and
            $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0) {
            Remove-Item -LiteralPath $Entry.path -ErrorAction Stop
        }
    }
}

# --- services, tasks, power plan, hibernation --------------------------------

function Get-ServiceDelayed {
    param([string] $Name)
    $key = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    (Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue).DelayedAutostart -eq 1
}

function Get-ServiceState {
    # $null when there is no such service.
    param([string] $Name)
    try { $service = Get-Service -Name $Name -ErrorAction Stop }
    catch {
        if ($_.FullyQualifiedErrorId -notlike 'NoServiceFoundForGivenName*') { throw }
        return $null
    }
    @{ kind = 'service'; name = $Name; startup = [string]$service.StartType
       running = ($service.Status -eq 'Running'); delayed = [bool](Get-ServiceDelayed $Name) }
}

function Set-ServiceState {
    param([hashtable] $Entry)
    $now = Get-ServiceState $Entry.name
    if (-not $now) { Write-Log "  service $($Entry.name) no longer exists, skipped" 'warn'; return }
    Set-Service -Name $Entry.name -StartupType $Entry.startup
    # Set-Service in PS 5.1 cannot express "Automatic (Delayed Start)".
    if ($Entry.startup -eq 'Automatic' -and $Entry.ContainsKey('delayed') -and
        [bool]$Entry.delayed -ne [bool](Get-ServiceDelayed $Entry.name)) {
        $start = if ($Entry.delayed) { 'delayed-auto' } else { 'auto' }
        Invoke-CheckedCli sc.exe "config `"$($Entry.name)`" start= $start" -Quiet | Out-Null
    }
    if ($Entry.running) { Start-Service -Name $Entry.name }
    elseif ($Entry.startup -eq 'Disabled' -and $now.running) { Stop-Service -Name $Entry.name -Force }
}

function Get-TaskParams {
    param([string] $Name)
    @{ TaskPath = ([IO.Path]::GetDirectoryName($Name) + '\'); TaskName = [IO.Path]::GetFileName($Name) }
}

function Get-TaskState {
    # $null when there is no such task.
    param([string] $Name)
    $argsTask = Get-TaskParams $Name
    try { $task = Get-ScheduledTask @argsTask -ErrorAction Stop }
    catch {
        if ($_.CategoryInfo.Category -ne 'ObjectNotFound') { throw }
        return $null
    }
    if (-not $task) { return $null }
    @{ kind = 'task'; name = $Name; enabled = ($task.State -ne 'Disabled') }
}

function Get-PowerPlanState {
    # powercfg output is localized, so only GUIDs are read from it.
    $active = (Invoke-CheckedCli powercfg.exe '/getactivescheme' -Quiet).Output
    if ($active -notmatch '\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b') { throw 'Cannot identify current power plan' }
    $guid = $Matches[0].ToLower()
    $list = (Invoke-CheckedCli powercfg.exe '/list' -Quiet).Output
    @{ kind = 'powerplan'; active = $guid; owned = ($list -match '5f66e6c6-3982-4520-8794-a7df2b601915') }
}

function Set-PowerPlanState {
    param([hashtable] $Entry)
    $owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
    $guid = [guid]::ParseExact($Entry.active, 'D').ToString()
    $list = (Invoke-CheckedCli powercfg.exe '/list' -Quiet).Output
    $present = $list -match $owned
    # Our own plan can be recreated (restoring a restore needs it back); any
    # other plan that has disappeared cannot.
    if (-not $present -and ($Entry.owned -or $guid -eq $owned)) {
        Invoke-CheckedCli powercfg.exe "/duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 $owned" | Out-Null
        $present = $true
    } elseif ($list -notmatch $guid) {
        throw "Power plan $guid no longer exists"
    }
    Invoke-CheckedCli powercfg.exe "/setactive $guid" | Out-Null
    if ($present -and -not $Entry.owned -and $guid -ne $owned) {
        Invoke-CheckedCli powercfg.exe "/delete $owned" | Out-Null
    }
}

function Get-LegacyPowerPlanFile {
    Join-Path $Toolbox.BackupDir 'ultimate-power-plan.state.json'
}

function Get-LegacyPowerPlanState {
    # What 1.1 recorded before it first switched plans.
    $file = Get-LegacyPowerPlanFile
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    $state = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    @{ kind = 'powerplan'; active = [guid]::ParseExact($state.previous, 'D').ToString()
       owned = -not ($state.created -and $state.target -eq '5f66e6c6-3982-4520-8794-a7df2b601915') }
}

function Get-HibernationState {
    param($Power = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -ErrorAction Stop),
          [bool] $HasFile = ([IO.Directory]::GetFiles("$env:SystemDrive\", 'hiberfil.sys').Count -gt 0))
    # Until somebody changes the setting the value is missing, and its default says
    # "on" even where the firmware cannot hibernate. The file only exists if it can.
    $value = $Power.HibernateEnabled
    @{ kind = 'hibernation'; enabled = $(if ($null -eq $value) { $HasFile } else { $value -ne 0 }) }
}

function Get-CaptureState {
    param([string] $Name)
    switch ($Name) {
        'powerplan'   { Get-PowerPlanState }
        'hibernation' { Get-HibernationState }
        default       { throw "Unknown capture type: $Name" }
    }
}

function Get-EntryState {
    <#  The current state of whatever a recorded entry points at. #>
    param([hashtable] $Entry)
    switch ($Entry.kind) {
        'registry' {
            $snap = Get-RegSnapshot $Entry.path $Entry.name
            $snap.removeEmptyKey = [bool]$Entry.removeEmptyKey
            $snap
        }
        'service' { Get-ServiceState $Entry.name }
        'task'    { Get-TaskState $Entry.name }
        default   { Get-CaptureState $Entry.kind }
    }
}

function Restore-Entry {
    param([hashtable] $Entry)
    switch ($Entry.kind) {
        'registry' { Restore-RegSnapshot $Entry }
        'service'  { Set-ServiceState $Entry }
        'task' {
            if (-not $Entry.ContainsKey('enabled')) {
                Write-Log "  old backup lacks original state for $($Entry.name), left unchanged" 'warn'
                return
            }
            if (-not (Get-TaskState $Entry.name)) {
                Write-Log "  task $($Entry.name) no longer exists, skipped" 'warn'
                return
            }
            $task = Get-TaskParams $Entry.name
            if ($Entry.enabled) { Enable-ScheduledTask @task | Out-Null }
            else { Disable-ScheduledTask @task | Out-Null }
        }
        'powerplan'   { Set-PowerPlanState $Entry }
        'hibernation' {
            $mode = if ($Entry.enabled) { 'on' } else { 'off' }
            Invoke-CheckedCli powercfg.exe "/hibernate $mode" | Out-Null
        }
        default { throw "Unknown backup entry: $($Entry.kind)" }
    }
}

# --- apply / undo ------------------------------------------------------------

function Set-CatalogTweak {
    param([hashtable] $Tweak)
    $ErrorActionPreference = 'Stop'
    $id = $Tweak.id
    $name = Get-ItemProp $Tweak 'name' $id
    Write-Log "Applying tweak: $name" 'step'
    $backup = @()
    $changes = @()
    foreach ($reg in $Tweak.registry) {
        $snap = Get-RegSnapshot $reg.path $reg.name
        $snap.removeEmptyKey = [bool]$reg.removeEmptyKey
        $backup += $snap
        $changes += @{ kind='registry'; reg=$reg }
    }
    foreach ($svc in $Tweak.services) {
        $current = Get-ServiceState $svc.name
        if (-not $current) {
            Write-Log "  service $($svc.name) absent, skipped" 'dim'
            continue
        }
        $backup += $current
        $changes += @{ kind='service'; name=$svc.name; startup=(Get-ItemProp $svc 'startup' 'Disabled') }
    }
    foreach ($task in $Tweak.tasks) {
        $current = Get-TaskState $task
        if (-not $current) {
            Write-Log "  task $task absent, skipped" 'dim'
            continue
        }
        $backup += $current
        if ($current.enabled) { $changes += @{ kind='task'; params=(Get-TaskParams $task) } }
    }
    foreach ($capture in $Tweak.capture) { $backup += Get-CaptureState $capture }

    # Never change an extra target that an older backup cannot restore.
    $file = Get-TweakBackupPath $id
    $hasBackup = Test-Path -LiteralPath $file
    if ($hasBackup) {
        $saved = Get-TweakBackup $id
        foreach ($target in $backup) {
            if (-not ($saved | Where-Object {
                $_.kind -eq $target.kind -and $_.name -eq $target.name -and $_.path -eq $target.path
            })) { throw "Backup for $id lacks $(Get-EntryLabel $target). Undo the old tweak before reapplying." }
        }
    }

    # A capture tweak is restored from its state, not by replaying payloads.
    $undo = if ($Tweak.capture) { $null } else { $Tweak.undo }
    $redo = if ($Tweak.capture) { $null } else { $Tweak.apply }
    Start-JournalEntries -Entries $backup -BackupId $id -UndoPayload $undo -RedoPayload $redo
    try {
        if (-not $hasBackup) {
            $original = @(foreach ($entry in $backup) {
                $legacy = if ($entry.kind -eq 'powerplan') { Get-LegacyPowerPlanState }
                if ($legacy) { $legacy } else { $entry }
            })
            Save-TweakBackup -Id $id -Entries $original
        }
        foreach ($change in $changes) {
            switch ($change.kind) {
                'registry' {
                    $reg = $change.reg
                    Set-RegValue $reg.path $reg.name (Get-ItemProp $reg 'type' 'DWord') $reg.value
                    Write-Log "  reg: $($reg.path)\$($reg.name)" 'dim'
                }
                'service' {
                    if ($change.startup -eq 'Disabled') { Stop-Service -Name $change.name -Force }
                    Set-Service -Name $change.name -StartupType $change.startup
                }
                'task' {
                    $argsTask = $change.params
                    Disable-ScheduledTask @argsTask | Out-Null
                }
            }
        }
        if ($Tweak.apply) { Invoke-Payload -Path $Tweak.apply | Out-Null }
    } finally {
        Complete-JournalEntries
    }
    Write-Log "$name applied" 'ok'
    $true
}

function Undo-CatalogTweak {
    param([hashtable] $Tweak)
    $ErrorActionPreference = 'Stop'
    $file = Get-TweakBackupPath $Tweak.id
    $hasBackup = Test-Path -LiteralPath $file
    $entries = @()
    if ($hasBackup) {
        $entries = Get-TweakBackup $Tweak.id
        if (-not $entries) { throw "Empty backup: $file" }
    } elseif ($Tweak.registry -or $Tweak.services -or $Tweak.tasks -or -not $Tweak.undo) {
        Write-Log "$($Tweak.id): no backup, nothing to restore" 'warn'
        return $true
    }
    # For capture tweaks the undo payload only covers machines without a backup.
    $usePayload = $Tweak.undo -and -not ($hasBackup -and $Tweak.capture)

    $errors = @()
    $restore = @()
    $before = @()
    if (-not $Journal) {
        $restore = @(foreach ($entry in $entries) { $entry })
    } else {
        foreach ($entry in $entries) {
            if ($entry.kind -eq 'task' -and -not $entry.ContainsKey('enabled')) { $restore += $entry; continue }
            try { $before += Get-EntryState $entry; $restore += $entry }
            catch { $errors += "$(Get-EntryLabel $entry) : $($_.Exception.Message)" }
        }
        $legacyText = $null
        if (-not $hasBackup) {
            foreach ($capture in $Tweak.capture) {
                $before += Get-CaptureState $capture
                $legacy = if ($capture -eq 'powerplan') { Get-LegacyPowerPlanState }
                if ($legacy) { $legacyText = ConvertTo-Json -InputObject @($legacy) -Depth 8 }
            }
        }
        $undo = if ($Tweak.capture) { $null } else { $Tweak.apply }
        $redo = if ($Tweak.capture) { $null } else { $Tweak.undo }
        Start-JournalEntries -Entries $before -BackupId $Tweak.id -UndoPayload $undo -RedoPayload $redo -BackupText $legacyText
    }

    try {
        foreach ($entry in $restore) {
            try { Restore-Entry $entry }
            catch { $errors += "$(Get-EntryLabel $entry) : $($_.Exception.Message)" }
        }
        if ($errors) { throw ($errors -join '; ') }
        if ($usePayload) { Invoke-Payload -Path $Tweak.undo | Out-Null }
        if ($hasBackup) {
            Remove-Item -LiteralPath $file -Force -ErrorAction Stop
            if (@($Tweak.capture) -contains 'powerplan' -and (Test-Path -LiteralPath (Get-LegacyPowerPlanFile))) {
                Remove-Item -LiteralPath (Get-LegacyPowerPlanFile) -Force -ErrorAction Stop
            }
        }
    } finally {
        Complete-JournalEntries
    }
    Write-Log "$($Tweak.id) reverted" 'ok'
    $true
}

function Invoke-CatalogScript {
    param([hashtable] $Script)
    $name = Get-ItemProp $Script 'name' (Get-ItemProp $Script 'id' '?')
    Write-Log "Running: $name" 'step'
    Invoke-Payload -Path (Get-ItemProp $Script 'run' '') | Out-Null
    Write-Log "$name finished" 'ok'
    $true
}
