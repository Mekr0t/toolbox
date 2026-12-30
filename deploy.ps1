<#
    Publishes a signed release from this PC over SSH. GitHub (tag -> approve)
    does the same; see docs/releases.md.

        .\deploy.ps1                   # build, sign, publish, check the live site
        .\deploy.ps1 -List
        .\deploy.ps1 -Rollback         # back to the previously active release
        .\deploy.ps1 -Activate 1.3.0

    Host and path come from toolbox.config.json, the key from
    tools\new-release-key.ps1, the server side is server/toolbox-release.
#>
[CmdletBinding(DefaultParameterSetName = 'Publish')]
param(
    [string] $HostName,
    [string] $RemotePath,
    [Parameter(ParameterSetName = 'Publish')][switch] $SkipBuild,
    [Parameter(ParameterSetName = 'List', Mandatory)][switch] $List,
    [Parameter(ParameterSetName = 'Rollback', Mandatory)][switch] $Rollback,
    [Parameter(ParameterSetName = 'Activate', Mandatory)][string] $Activate,
    [string] $KeyFile,
    [string] $PublicKey,
    [string] $Ssh = 'ssh'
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
$RemotePath = ('' + $RemotePath).TrimEnd('/')
if ($RemotePath -cnotmatch '\A(/[A-Za-z0-9_-][A-Za-z0-9_.-]*)+/dist\z' -or $HostName -notmatch '\A[A-Za-z0-9_][A-Za-z0-9_.@-]*\z') {
    throw 'Expected an SSH host and an absolute Linux deployment directory ending in /dist.'
}
$server = $RemotePath.Substring(0, $RemotePath.Length - '/dist'.Length) + '/bin/toolbox-release'

. (Join-Path $root 'tools\release-lib.ps1')
if (-not $PublicKey) { $PublicKey = Join-Path $root 'keys\release.pub.xml' }
$verify = Join-Path $root 'tools\verify-release.ps1'

function Invoke-Server {
    param([string] $Command)
    & $Ssh $HostName "$server $Command"
    if ($LASTEXITCODE -ne 0) { throw "the server refused '$Command' (exit $LASTEXITCODE)" }
}

function Test-LiveSite {
    param([string] $Id)
    $arguments = @{ Url = $config.baseUrl; PublicKey = $PublicKey }
    if ($Id) { $arguments.Expect = $Id }
    & $verify @arguments
    if ($LASTEXITCODE -ne 0) { throw 'the live site does not verify, see above' }
}

if ($List) { Invoke-Server 'list'; return }
if ($Rollback) { Invoke-Server 'rollback'; Test-LiveSite; return }
if ($PSCmdlet.ParameterSetName -eq 'Activate') {
    if (-not (Test-ReleaseId $Activate)) { throw "'$Activate' is not a release id" }
    Invoke-Server "activate $Activate"
    Test-LiveSite $Activate
    return
}

[void](Read-PublicKey $PublicKey)
$dist = Join-Path $root 'dist'
if (-not $SkipBuild) { & (Join-Path $root 'build.ps1') -Release }
$id = Assert-ReleaseContent -Path $dist

& (Join-Path $root 'tools\sign-release.ps1') -Path $dist -KeyFile $KeyFile -PublicKey $PublicKey -Expect $id
if ($LASTEXITCODE -ne 0) { throw 'signing failed' }
& $verify -Path $dist -PublicKey $PublicKey -Expect $id
if ($LASTEXITCODE -ne 0) { throw 'the signed release does not verify' }

$tar = Join-Path ([IO.Path]::GetTempPath()) "toolbox-release-$([guid]::NewGuid().ToString('N')).tar"
try {
    # Files only, named one by one: the server refuses anything else.
    $files = @(Get-ReleaseFileList $dist) + 'SHA256SUMS', 'SHA256SUMS.sig'
    & (Join-Path ([Environment]::SystemDirectory) 'tar.exe') --format ustar -cf $tar -C $dist @files
    if ($LASTEXITCODE -ne 0) { throw 'tar failed' }
    Write-Host "Publishing $id to $HostName" -ForegroundColor Cyan
    $command = Get-Command $Ssh -CommandType Application | Select-Object -First 1
    $code = Send-FileToProcess -FilePath $command.Source -Arguments "$HostName `"$server publish $id`"" -InputFile $tar
    if ($code -ne 0) { throw "publish failed (exit $code)" }
} finally {
    Remove-Item -LiteralPath $tar -Force -ErrorAction SilentlyContinue
}

Test-LiveSite $id
Write-Host 'Deployed.' -ForegroundColor Green
Write-Host "  irm $($config.baseUrl) | iex" -ForegroundColor Cyan
