$path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$name = 'SystemRestorePointCreationFrequency'
Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop
$before = Get-RegSnapshot $path $name
try {
    Set-RegValue $path $name 'DWord' 0
    Checkpoint-Computer -Description ('Toolbox {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm')) `
        -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop -WarningAction Stop
} finally {
    Restore-RegSnapshot $before
}
Write-Log '  restore point created' 'ok'
