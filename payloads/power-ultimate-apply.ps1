# Stable destination GUID makes repeated runs independent of the display language.
$template = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$owned = '5f66e6c6-3982-4520-8794-a7df2b601915'
$list = (Invoke-CheckedCli powercfg.exe '/list').Output
$target = if ($list -match $template) { $template } else { $owned }
# Left by 1.1: the engine records the previous plan now, but keep using the
# plan 1.1 chose. The file itself is only removed by Undo.
$stateFile = Join-Path $Toolbox.BackupDir 'ultimate-power-plan.state.json'
if (Test-Path -LiteralPath $stateFile) {
    $target = (Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json).target
    if ($target -notin $template,$owned) { throw 'Invalid stored power plan' }
}
if ($list -notmatch $target) {
    if ($target -eq $template) { throw 'Original power plan is no longer available' }
    Invoke-CheckedCli powercfg.exe "/duplicatescheme $template $owned" | Out-Null
}
Invoke-CheckedCli powercfg.exe "/setactive $target" | Out-Null
