<#
    Checks that every winget id of the catalog still exists, with read-only
    'winget show'. At most two at a time and below normal priority. Needs the
    network and takes a few minutes, so the smoke test does not run it.

        .\tools\check-winget-ids.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$winget = Get-Command winget.exe -ErrorAction SilentlyContinue
if (-not $winget) { Write-Host 'winget is not available.' -ForegroundColor Red; exit 1 }

$ids = @(foreach ($file in Get-ChildItem (Join-Path $root 'catalog\apps') -Filter *.json) {
    $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    foreach ($app in $data) {
        @($app.install) + @($app.uninstall) | Where-Object { $_ -and $_.type -eq 'winget' } | ForEach-Object { $_.id }
    }
}) | Sort-Object -Unique

$self = [Diagnostics.Process]::GetCurrentProcess()
$normal = $self.PriorityClass
$jobs = @()
try {
    # Children inherit a lowered priority.
    $self.PriorityClass = 'BelowNormal'
    foreach ($id in $ids) {
        while (@($jobs | Where-Object { -not $_.Proc.HasExited }).Count -ge 2) { Start-Sleep -Milliseconds 100 }
        $out = [IO.Path]::GetTempFileName()
        $proc = Start-Process -FilePath $winget.Source -NoNewWindow -PassThru -RedirectStandardOutput $out `
            -ArgumentList "show --id $id --exact --accept-source-agreements --disable-interactivity"
        [void]$proc.Handle   # without this ExitCode stays empty on PS 5.1
        $jobs += @{ Id = $id; Proc = $proc; Out = $out }
    }
} finally { $self.PriorityClass = $normal }

$bad = @(foreach ($job in $jobs) {
    if (-not $job.Proc.WaitForExit(120000)) { $job.Proc.Kill(); $job.Proc.WaitForExit() }
    if ($job.Proc.ExitCode -ne 0) { '{0}  (exit {1})' -f $job.Id, $job.Proc.ExitCode }
    Remove-Item -LiteralPath $job.Out -Force -ErrorAction SilentlyContinue
})

if ($bad) {
    Write-Host "Bad winget ids:" -ForegroundColor Red
    $bad | ForEach-Object { Write-Host "  $_" }
    exit 1
}
Write-Host "All $($ids.Count) winget ids exist." -ForegroundColor Green
exit 0
