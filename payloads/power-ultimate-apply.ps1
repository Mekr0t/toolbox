# Stable destination GUID makes repeated runs independent of the display language.
$template = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
$list = (Invoke-CheckedCli powercfg.exe '/list').Output
$target = if ($list -match $template) { $template } else { $owned }
$stateFile = Join-Path $Toolbox.BackupDir 'ultimate-power-plan.state.json'
if (Test-Path -LiteralPath $stateFile) {
    $target = (Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json).target
    if ($target -notin $template,$owned) { throw 'Invalid stored power plan' }
} else {
    $active = (Invoke-CheckedCli powercfg.exe '/getactivescheme').Output
    if ($active -notmatch '\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b') { throw 'Cannot identify current power plan' }
    $state = @{ previous=$Matches[0]; target=$target; created=($list -notmatch $target) }
    $state | ConvertTo-Json | Set-Content -LiteralPath $stateFile -Encoding UTF8
}
if ($list -notmatch $target) {
    if ($target -eq $template) { throw 'Original power plan is no longer available' }
    Invoke-CheckedCli powercfg.exe "/duplicatescheme $template $owned" | Out-Null
}
Invoke-CheckedCli powercfg.exe "/setactive $target" | Out-Null
