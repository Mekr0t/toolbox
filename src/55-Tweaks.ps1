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
    $temp = "$file.$([guid]::NewGuid()).tmp"
    try {
        ConvertTo-Json -InputObject $Entries -Depth 8 | Set-Content -LiteralPath $temp -Encoding UTF8 -ErrorAction Stop
        [IO.File]::Move($temp, $file)
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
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

function Set-RegValue {
    param([string] $Path, [string] $Name, [string] $Type = 'DWord', $Value)
    if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force | Out-Null }
    $key = Get-Item -LiteralPath $Path -ErrorAction Stop
    [Microsoft.Win32.Registry]::SetValue($key.Name, $Name, $Value, $Type)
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
        try { $current = Get-Service -Name $svc.name -ErrorAction Stop }
        catch {
            if ($_.FullyQualifiedErrorId -notlike 'NoServiceFoundForGivenName*') { throw }
            Write-Log "  service $($svc.name) absent, skipped" 'dim'
            continue
        }
        $backup += @{ kind='service'; name=$svc.name; startup=[string]$current.StartType; running=($current.Status -eq 'Running') }
        $changes += @{ kind='service'; name=$svc.name; startup=(Get-ItemProp $svc 'startup' 'Disabled') }
    }
    foreach ($task in $Tweak.tasks) {
        $argsTask = @{ TaskPath=([IO.Path]::GetDirectoryName($task) + '\'); TaskName=[IO.Path]::GetFileName($task) }
        try { $current = Get-ScheduledTask @argsTask -ErrorAction Stop }
        catch {
            if ($_.CategoryInfo.Category -ne 'ObjectNotFound') { throw }
            Write-Log "  task $task absent, skipped" 'dim'
            continue
        }
        if (-not $current) { continue }
        $backup += @{ kind='task'; name=$task; enabled=($current.State -ne 'Disabled') }
        if ($current.State -ne 'Disabled') { $changes += @{ kind='task'; params=$argsTask } }
    }

    # Never change an extra target that an older backup cannot restore.
    $file = Get-TweakBackupPath $id
    if (Test-Path -LiteralPath $file) {
        $saved = Get-TweakBackup $id
        foreach ($target in $backup) {
            if (-not ($saved | Where-Object {
                $_.kind -eq $target.kind -and $_.name -eq $target.name -and $_.path -eq $target.path
            })) { throw "Backup for $id lacks $($target.name). Undo the old tweak before reapplying." }
        }
    } else {
        Save-TweakBackup -Id $id -Entries $backup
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
    Write-Log "$name applied" 'ok'
    $true
}

function Undo-CatalogTweak {
    param([hashtable] $Tweak)
    $ErrorActionPreference = 'Stop'
    $file = Get-TweakBackupPath $Tweak.id
    $hasBackup = Test-Path -LiteralPath $file
    if ($hasBackup) {
        $entries = Get-TweakBackup $Tweak.id
        if (-not $entries) { throw "Empty backup: $file" }
        foreach ($entry in $entries) {
            switch ($entry.kind) {
                'registry' { Restore-RegSnapshot $entry }
                'service' {
                    Set-Service -Name $entry.name -StartupType $entry.startup
                    if ($entry.running) { Start-Service -Name $entry.name }
                }
                'task' {
                    if (-not $entry.ContainsKey('enabled')) {
                        Write-Log "  old backup lacks original state for $($entry.name), left unchanged" 'warn'
                        continue
                    }
                    $task = @{ TaskPath=([IO.Path]::GetDirectoryName($entry.name) + '\'); TaskName=[IO.Path]::GetFileName($entry.name) }
                    if ($entry.enabled) { Enable-ScheduledTask @task | Out-Null }
                    else { Disable-ScheduledTask @task | Out-Null }
                }
                default { throw "Unknown backup entry in $file" }
            }
        }
    } elseif ($Tweak.registry -or $Tweak.services -or $Tweak.tasks -or -not $Tweak.undo) {
        Write-Log "$($Tweak.id): no backup, nothing to restore" 'warn'
        return $true
    }
    if ($Tweak.undo) { Invoke-Payload -Path $Tweak.undo | Out-Null }
    if ($hasBackup) { Remove-Item -LiteralPath $file -Force -ErrorAction Stop }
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
