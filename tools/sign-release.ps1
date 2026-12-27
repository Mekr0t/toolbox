<#
    Signs a release built with build.ps1 -Release: writes SHA256SUMS.sig.
    The key is RELEASE_KEY (CI) or the DPAPI file of new-release-key.ps1.

        .\tools\sign-release.ps1
#>
[CmdletBinding()]
param(
    [string] $Path,
    [string] $KeyFile,
    [string] $PublicKey,
    [string] $Expect
)

$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $MyInvocation.MyCommand.Path
$root  = Split-Path -Parent $tools
. (Join-Path $tools 'release-lib.ps1')
if (-not $Path)      { $Path = Join-Path $root 'dist' }
if (-not $PublicKey) { $PublicKey = Join-Path (Join-Path $root 'keys') 'release.pub.xml' }

try {
    $publicXml = Read-PublicKey $PublicKey
    # Never sign a list that does not describe the folder.
    $id = Assert-ReleaseContent -Path $Path -Expect $Expect
    $folder = (Get-Item -LiteralPath $Path).FullName
    $sums = [IO.File]::ReadAllBytes((Join-Path $folder 'SHA256SUMS'))
    $signature = New-DataSignature -Data $sums -PrivateXml (Get-PrivateKeyXml -KeyFile $KeyFile)
    if (-not (Test-DataSignature -Data $sums -Signature $signature -PublicXml $publicXml)) {
        throw "the private key does not belong to $PublicKey"
    }
    [IO.File]::WriteAllText((Join-Path $folder 'SHA256SUMS.sig'), $signature, (New-Object Text.ASCIIEncoding))
} catch {
    Write-Host "Signing failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
Write-Host "Signed release $id." -ForegroundColor Green
exit 0
