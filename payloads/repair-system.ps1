Write-Log '  running DISM /RestoreHealth (this takes a few minutes)' 'dim'
Invoke-CheckedCli -FilePath 'dism.exe' -Arguments '/Online /Cleanup-Image /RestoreHealth' | Out-Null
Write-Log '  running SFC /scannow' 'dim'
Invoke-CheckedCli -FilePath 'sfc.exe' -Arguments '/scannow' | Out-Null
