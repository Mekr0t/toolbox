$winget = Get-WingetPath
if (-not $winget) { throw 'winget unavailable' }
Invoke-CheckedCli -FilePath $winget `
           -Arguments 'upgrade --all --silent --accept-source-agreements --accept-package-agreements --disable-interactivity' `
           -SuccessCodes $WingetOk | Out-Null
