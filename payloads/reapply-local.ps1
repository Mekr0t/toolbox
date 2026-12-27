param([Parameter(Mandatory)][string] $Preset)
$ErrorActionPreference = 'Stop'
$folder = Split-Path -Parent $PSScriptRoot
$files = Get-Content -LiteralPath (Join-Path $folder 'hashes.json') -Raw | ConvertFrom-Json
if (-not $files.'toolbox.ps1' -or -not $files.'manifest.json') { throw 'Incomplete snapshot' }
foreach ($file in $files.PSObject.Properties) {
    $hash = (Get-FileHash -LiteralPath (Join-Path $folder $file.Name) -Algorithm SHA256).Hash
    if ($hash -ne $file.Value) { throw "Toolbox snapshot changed: $($file.Name)" }
}
Get-ChildItem Env:TOOLBOX_* | Remove-Item
$env:TOOLBOX_BASE = $folder
$env:TOOLBOX_PRESET = $Preset
& (Join-Path $folder 'toolbox.ps1')
exit $LASTEXITCODE
