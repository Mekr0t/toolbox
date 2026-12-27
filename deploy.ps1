<#
    Builds and pushes dist\ to the Linux server over SSH.

        .\deploy.ps1                 # host/path from toolbox.config.json
        .\deploy.ps1 -HostName me@box -RemotePath /srv/toolbox/dist
#>
param(
    [string] $HostName,
    [string] $RemotePath,
    [switch] $SkipBuild
)

$ErrorActionPreference = 'Stop'
$root   = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $root 'toolbox.config.json'
if (-not (Test-Path $configPath)) {
    Write-Host 'No toolbox.config.json yet - copy toolbox.config.example.json first.' -ForegroundColor Yellow
    exit 1
}
$config = Get-Content $configPath -Raw | ConvertFrom-Json
if (-not $HostName)   { $HostName   = $config.deploy.host }
if (-not $RemotePath) { $RemotePath = $config.deploy.path }

if ($HostName -match 'your-server' -or $RemotePath -like '*your-server*') {
    Write-Host "deploy.host is still the placeholder - set it in toolbox.config.json." -ForegroundColor Yellow
    exit 1
}

if (-not $SkipBuild) { & (Join-Path $root 'build.ps1') }

Write-Host "Uploading to ${HostName}:${RemotePath}" -ForegroundColor Cyan
$RemotePath = $RemotePath.TrimEnd('/')
if ($RemotePath -notmatch '^(/[A-Za-z0-9_-][A-Za-z0-9_.-]*)+\z' -or -not $HostName -or $HostName.StartsWith('-')) {
    throw 'Expected an SSH host and an absolute Linux deployment directory.'
}
. (Join-Path $root 'tools\deploy-plan.ps1')
$dist = Join-Path $root 'dist'
foreach ($file in 'manifest.json','toolbox.ps1') {
    if (-not (Test-Path -LiteralPath (Join-Path $dist $file))) { throw "Missing $file. Rebuild first." }
}
$previous = ssh $HostName "mkdir -p '$RemotePath' && cd '$RemotePath' && if test -f manifest.json; then cat manifest.json; fi"
if ($LASTEXITCODE -ne 0) { throw 'Failed to prepare destination or read previous manifest.' }
$obsolete = @()
if ($previous) {
    $old = ($previous -join ' ') | ConvertFrom-Json
    $obsolete = @(Get-ObsoleteToolboxFiles -Previous $old -Dist $dist)
}
# Publish the manifest last so failed transfers can retry against the old inventory.
$upload = @(Get-ChildItem -LiteralPath $dist | Where-Object Name -ne 'manifest.json' | ForEach-Object FullName)
scp -r @upload "${HostName}:${RemotePath}/"
if ($LASTEXITCODE -ne 0) { throw "scp failed with exit code $LASTEXITCODE" }

# Retire only old catalog files. Keep the archive outside Caddy's document root.
if ($obsolete.Count) {
    $archive = '$HOME' + "/.toolbox-retired/$([guid]::NewGuid())"
    foreach ($file in $obsolete) {
        $dir = $file.Split('/')[0]
        $move = "set -e; cd '$RemotePath'; test ! -L '$dir'; if test -f '$file'; then mkdir -p `"$archive/$dir`"; mv -- '$file' `"$archive/$file`"; fi"
        ssh $HostName $move
        if ($LASTEXITCODE -ne 0) { throw "Uploaded, but could not archive $file in $archive" }
    }
    Write-Host "Retired files archived under $archive"
}

scp (Join-Path $dist 'manifest.json') "${HostName}:${RemotePath}/"
if ($LASTEXITCODE -ne 0) { throw 'Failed to publish manifest.' }

Write-Host 'Deployed.' -ForegroundColor Green
Write-Host "  irm $($config.baseUrl) | iex" -ForegroundColor Cyan
