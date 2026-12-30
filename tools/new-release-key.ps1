<#
    Creates the release signing key, once.

        .\tools\new-release-key.ps1                    # create
        .\tools\new-release-key.ps1 -SetGitHubSecret   # and upload it to GitHub

    Private key: DPAPI-protected (this Windows account only) in
    %LOCALAPPDATA%\Toolbox-release\release.key. Public key: keys\release.pub.xml,
    keys\release.pub.pem (goes to the server) and inside tools\start-verified.ps1.
    Nothing is ever overwritten. When the key exists already, -SetGitHubSecret
    only uploads it.
#>
[CmdletBinding()]
param(
    [string] $PrivateKeyPath,
    [string] $KeysDir,
    [string] $LauncherPath,
    [switch] $SetGitHubSecret,
    [string] $Gh = 'gh'
)

$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $MyInvocation.MyCommand.Path
$root  = Split-Path -Parent $tools
. (Join-Path $tools 'release-lib.ps1')

if (-not $PrivateKeyPath) { $PrivateKeyPath = Get-DefaultKeyFile }
if (-not $KeysDir)        { $KeysDir = Join-Path $root 'keys' }
if (-not $LauncherPath)   { $LauncherPath = Join-Path $tools 'start-verified.ps1' }
$PrivateKeyPath, $KeysDir, $LauncherPath = @($PrivateKeyPath, $KeysDir, $LauncherPath) |
    ForEach-Object { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($_) }
$publicXmlPath = Join-Path $KeysDir 'release.pub.xml'
$publicPemPath = Join-Path $KeysDir 'release.pub.pem'

function Send-GitHubSecret {
    # The key goes through stdin only: never a command line, never a file.
    param([string] $PrivateXml)
    $command = Get-Command $Gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $command) { throw "$Gh was not found. Install the GitHub CLI and sign in." }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $command.Source
    $info.Arguments = 'secret set RELEASE_KEY --env production'
    $info.WorkingDirectory = $root
    $info.UseShellExecute = $false
    $info.RedirectStandardInput = $true
    $proc = [Diagnostics.Process]::Start($info)
    $bytes = [Text.Encoding]::ASCII.GetBytes($PrivateXml)
    $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    $proc.StandardInput.Close()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) {
        throw "gh failed (exit $($proc.ExitCode)). The key is kept; run this again with -SetGitHubSecret."
    }
    Write-Host 'RELEASE_KEY is set in the production environment.' -ForegroundColor Green
}

$existing = @($PrivateKeyPath, $publicXmlPath, $publicPemPath | Where-Object { Test-Path -LiteralPath $_ })

if ($existing.Count -eq 3 -and $SetGitHubSecret) {
    $saved = $env:RELEASE_KEY
    try {
        $env:RELEASE_KEY = $null
        $private = Get-PrivateKeyXml -KeyFile $PrivateKeyPath
    } finally { $env:RELEASE_KEY = $saved }
    Send-GitHubSecret $private
    return
}
if ($existing.Count) {
    throw "Refusing to overwrite $($existing -join ', '). To rotate the key, move these away first (see docs/releases.md)."
}

$launcher = [IO.File]::ReadAllText($LauncherPath)
$pin = "(?m)^\`$PinnedPublicKey = '[^'\r\n]*'"
if ([regex]::Matches($launcher, $pin).Count -ne 1) { throw "no `$PinnedPublicKey line in $LauncherPath" }

$rsa = New-RsaProvider -KeySize 3072
try {
    $private = $rsa.ToXmlString($true)
    $public = $rsa.ToXmlString($false)
} finally { $rsa.Dispose() }

$ascii = New-Object Text.ASCIIEncoding
[void][IO.Directory]::CreateDirectory((Split-Path -Parent $PrivateKeyPath))
[void][IO.Directory]::CreateDirectory($KeysDir)
$stream = New-Object IO.FileStream($PrivateKeyPath, [IO.FileMode]::CreateNew)
try {
    $protected = Protect-PrivateKey $private
    $stream.Write($protected, 0, $protected.Length)
} finally { $stream.Dispose() }
[IO.File]::WriteAllText($publicXmlPath, $public, $ascii)
[IO.File]::WriteAllText($publicPemPath, (ConvertTo-PublicPem $public), $ascii)
[IO.File]::WriteAllText($LauncherPath, [regex]::Replace($launcher, $pin, "`$`$PinnedPublicKey = '$public'"), $ascii)

Write-Host "Private key: $PrivateKeyPath (DPAPI, this account on this PC only)" -ForegroundColor Green
Write-Host "Public key:  $publicXmlPath, $publicPemPath" -ForegroundColor Green
Write-Host "Pinned in:   $LauncherPath" -ForegroundColor Green
Write-Host 'Commit the public files and copy release.pub.pem to the server as <ROOT>/bin/release-key.pem.' -ForegroundColor Cyan

if ($SetGitHubSecret) { Send-GitHubSecret $private }
