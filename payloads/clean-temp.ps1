# Never traverse junctions or remove active installers, Prefetch or update data.
$cutoff = (Get-Date).AddDays(-7)
$freed = 0
$skipped = 0
$roots = @((Join-Path $env:LOCALAPPDATA 'Temp'), (Join-Path $env:SystemRoot 'Temp'))
foreach ($dir in $roots) {
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
    if ((Get-Item -LiteralPath $dir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $dir -File -Force) {
        if ($file.LastWriteTime -ge $cutoff -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        try {
            $bytes = $file.Length
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            $freed += $bytes
        } catch { $skipped++ }
    }
}
Write-Log ('  freed {0:N0} MB' -f ($freed / 1MB)) 'dim'
if ($skipped) { Write-Log "  skipped $skipped locked or inaccessible files" 'warn' }
