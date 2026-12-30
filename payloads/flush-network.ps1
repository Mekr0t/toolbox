foreach ($step in @(
    @{ File = 'ipconfig.exe'; Args = '/flushdns' },
    @{ File = 'ipconfig.exe'; Args = '/registerdns' },
    @{ File = 'netsh.exe';    Args = 'winsock reset' }
)) {
    Write-Log "  $($step.File) $($step.Args)" 'dim'
    Invoke-CheckedCli -FilePath $step.File -Arguments $step.Args -Quiet | Out-Null
}
# Windows protects one of the values from everybody, also from administrators.
# netsh then resets all the others and still ends with 1.
Write-Log '  netsh.exe int ip reset' 'dim'
$reset = Invoke-CheckedCli -FilePath 'netsh.exe' -Arguments 'int ip reset' -SuccessCodes @(0, 1) -Quiet
if ($reset.ExitCode -eq 1) {
    $done = @($reset.Output -split "`r?`n" | Where-Object { $_ -match 'OK!\s*$' }).Count
    if ($done -lt 10) { throw 'netsh.exe failed (exit 1)' }
    Write-Log "  $done parts reset, Windows keeps one protected value" 'dim'
}
Write-Log '  network stack reset - reboot to finish' 'warn'
