$stateFile = Join-Path $Toolbox.BackupDir 'ultimate-power-plan.state.json'
if (-not (Test-Path -LiteralPath $stateFile)) {
    Write-Log '  no original power plan recorded, left unchanged' 'warn'
    return
}
$state = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
$previous = [guid]::ParseExact($state.previous, 'D')
Invoke-CheckedCli powercfg.exe "/setactive $previous" | Out-Null
$owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
if ($state.created -and $state.target -eq $owned -and (Invoke-CheckedCli powercfg.exe '/list').Output -match $owned) {
    Invoke-CheckedCli powercfg.exe "/delete $owned" | Out-Null
}
Remove-Item -LiteralPath $stateFile -Force
