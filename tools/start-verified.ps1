<#
    Starts Toolbox only after checking the release signature. Keep a copy of
    this file on your PC: it carries the public key, so a compromised server
    cannot make it run something else.

    Run in an elevated Windows PowerShell 5.1:

        .\start-verified.ps1
        $env:TOOLBOX_PRESET='dev'; .\start-verified.ps1

    It checks r/current, SHA256SUMS, its signature and toolbox.ps1, stores the
    script under %ProgramFiles%\Toolbox\Releases\<id>\ and runs that file. A
    release older than the newest one stored is refused (-AllowOlder overrides).
#>
[CmdletBinding()]
param(
    [string] $BaseUrl = 'https://tools.romansafranko.com',
    [switch] $AllowOlder
)

# Filled in by tools\new-release-key.ps1. Same as keys\release.pub.xml.
$PinnedPublicKey = '<RSAKeyValue><Modulus>3LwFAMxnqXVSQZtIHVu4xYJXAk9NpUBOYZFGTaEeK89I3dhjgjLGjCpb3BM2Df90hXYLuPIRYjn0QK2RJiUaZKQzov75CDv3ybi5xTCfBt2ny2m+zj6nHtCs5UGQUGcCRWxZcst/3535FUzC+lxsvT9JXm9Ftv8ThnaTscul2BgnRVI3IRuTyOTJDRGDnVYd1M0GvZgSupriLFbyg/ZxzJ3DGSQHdWxIb7cx8sax3/Zk4FCkZiKIKdoksDaV0CrmRF2QzijDQ86IDrSy0c07kzJ9ie22Aj/Qbxm8uizPFUKwml6FLZ6m2JVdp+aaADnfjnWFjdcHgNfITCCrZxjTJaMg8ZbTTv3XZ6EHPDNCay9Rsx+GMbUqA/bcVWcAmqGs/1PyjEspb+OGNgDjMq0zwPpHMGJ4/ZdwFB9PxyisfZ6nK1eqIe6iB4333CbkWNjkZip+T3ELvVYmybzwiKEB85VE7421pXD/8u7+27o9lui/mZooV9zB5SwTkgwjBl9d</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'

function Test-LauncherId {
    param([string] $Id)
    $Id.Length -le 64 -and $Id -cmatch '\A[0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9]+(\.[a-z0-9]+)*)?\z'
}

function Compare-DigitText {
    # Numbers of any length, without overflow.
    param([string] $Left, [string] $Right)
    $a = $Left.TrimStart('0')
    $b = $Right.TrimStart('0')
    if ($a.Length -ne $b.Length) { return [Math]::Sign($a.Length - $b.Length) }
    [Math]::Sign([string]::CompareOrdinal($a, $b))
}

function Compare-ReleaseId {
    # Semantic version order: 1.3.0-rc.2 < 1.3.0-rc.10 < 1.3.0 < 1.10.0
    param([string] $Left, [string] $Right)
    $a = $Left.Split('-', 2)
    $b = $Right.Split('-', 2)
    $x = $a[0].Split('.')
    $y = $b[0].Split('.')
    for ($i = 0; $i -lt 3; $i++) {
        $c = Compare-DigitText $x[$i] $y[$i]
        if ($c) { return $c }
    }
    if ($a.Count -ne $b.Count) { if ($a.Count -eq 1) { return 1 } else { return -1 } }
    if ($a.Count -eq 1) { return 0 }
    $x = $a[1].Split('.')
    $y = $b[1].Split('.')
    for ($i = 0; $i -lt [Math]::Min($x.Count, $y.Count); $i++) {
        $xn = $x[$i] -cmatch '\A[0-9]+\z'
        $yn = $y[$i] -cmatch '\A[0-9]+\z'
        $c = if ($xn -and $yn) { Compare-DigitText $x[$i] $y[$i] }
             elseif ($xn) { -1 }
             elseif ($yn) { 1 }
             else { [Math]::Sign([string]::CompareOrdinal($x[$i], $y[$i])) }
        if ($c) { return $c }
    }
    [Math]::Sign($x.Count - $y.Count)
}

function Get-LauncherHash {
    param([byte[]] $Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Get-LauncherBytes {
    param([string] $Base, [string] $Name)
    $client = New-Object Net.WebClient
    try { , $client.DownloadData(('{0}/{1}?cb={2}' -f $Base, $Name, [DateTime]::UtcNow.Ticks)) }
    catch { throw "cannot download $Base/$Name - $($_.Exception.Message)" }
    finally { $client.Dispose() }
}

function Test-LauncherSignature {
    param([byte[]] $Data, [string] $Signature, [string] $PublicXml)
    $rsa = New-Object Security.Cryptography.RSACng
    try {
        $rsa.FromXmlString($PublicXml)
        $rsa.VerifyData($Data, [Convert]::FromBase64String($Signature.Trim()),
            [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } finally { $rsa.Dispose() }
}

function Get-NewestStoredId {
    param([string] $StoreRoot)
    $newest = $null
    if (-not (Test-Path -LiteralPath $StoreRoot)) { return $null }
    foreach ($dir in Get-ChildItem -LiteralPath $StoreRoot -Directory -Force) {
        if (-not (Test-LauncherId $dir.Name)) { continue }
        if (-not (Test-Path -LiteralPath (Join-Path $dir.FullName 'toolbox.ps1'))) { continue }
        if (-not $newest -or (Compare-ReleaseId $dir.Name $newest) -gt 0) { $newest = $dir.Name }
    }
    $newest
}

function Start-StoredToolbox {
    # A child process of this elevated console: TOOLBOX_* is inherited.
    param([string] $File)
    $exe = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $proc = Start-Process -FilePath $exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -NoLogo -File `"$File`"" -NoNewWindow -PassThru
    [void]$proc.Handle
    $proc.WaitForExit()
    $proc.ExitCode
}

function Save-VerifiedRelease {
    # Returns the path of the stored toolbox.ps1. Throws before writing anything
    # that was not verified.
    param([string] $Base, [string] $PublicXml, [string] $StoreRoot, [switch] $AllowOlder)
    if (-not $PublicXml) { throw 'no public key is pinned in this launcher (run tools\new-release-key.ps1)' }
    $ascii = [Text.Encoding]::ASCII
    $id = $ascii.GetString((Get-LauncherBytes $Base 'r/current'))
    if (-not (Test-LauncherId $id)) { throw 'r/current does not hold a valid release id' }

    $sums = Get-LauncherBytes $Base "r/$id/SHA256SUMS"
    $signature = $ascii.GetString((Get-LauncherBytes $Base "r/$id/SHA256SUMS.sig"))
    if (-not (Test-LauncherSignature -Data $sums -Signature $signature -PublicXml $PublicXml)) {
        throw "the signature of release $id does not verify"
    }
    $hashes = @{}
    foreach ($line in [Text.Encoding]::UTF8.GetString($sums).Split("`n")) {
        if ($line -cmatch '\A([0-9a-f]{64})  (.+)\z') { $hashes[$matches[2]] = $matches[1] }
    }
    # Without this an old signed release could be served under a newer id.
    if ($hashes['RELEASE'] -cne (Get-LauncherHash $ascii.GetBytes($id))) {
        throw "the signed release under r/$id is a different release"
    }

    $newest = Get-NewestStoredId $StoreRoot
    if ($newest -and (Compare-ReleaseId $id $newest) -lt 0 -and -not $AllowOlder) {
        throw "the server offers $id, older than $newest which already ran here (-AllowOlder if you rolled back)"
    }

    $script = Get-LauncherBytes $Base "r/$id/toolbox.ps1"
    if (-not $hashes['toolbox.ps1'] -or (Get-LauncherHash $script) -cne $hashes['toolbox.ps1']) {
        throw "r/$id/toolbox.ps1 does not match its signed hash"
    }

    $folder = Join-Path $StoreRoot $id
    [void][IO.Directory]::CreateDirectory($folder)
    foreach ($dir in $StoreRoot, $folder) {
        if ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) { throw "$dir is a link or junction" }
    }
    $file = Join-Path $folder 'toolbox.ps1'
    $temp = Join-Path $folder ([guid]::NewGuid().ToString('N') + '.tmp')
    [IO.File]::WriteAllBytes($temp, $script)
    if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    [IO.File]::Move($temp, $file)
    $file
}

function Invoke-VerifiedStart {
    param([string] $Base, [string] $PublicXml, [string] $StoreRoot, [switch] $AllowOlder)
    $file = Save-VerifiedRelease -Base $Base.TrimEnd('/') -PublicXml $PublicXml -StoreRoot $StoreRoot -AllowOlder:$AllowOlder
    Write-Host "Verified release $(Split-Path -Leaf (Split-Path -Parent $file)). Starting $file" -ForegroundColor Green
    # The stored script would otherwise read from the address it was built with.
    $saved = $env:TOOLBOX_BASE
    try {
        if (-not $saved) { $env:TOOLBOX_BASE = $Base.TrimEnd('/') }
        Start-StoredToolbox $file
    } finally { $env:TOOLBOX_BASE = $saved }
}

# Dot-sourced (tests): functions only.
if ($MyInvocation.InvocationName -eq '.') { return }

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$elevated = (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if ($PSVersionTable.PSEdition -eq 'Core' -or -not $elevated) {
    Write-Host 'Run this in Windows PowerShell 5.1 (powershell.exe) started as Administrator.' -ForegroundColor Yellow
    exit 1
}
try {
    if ($BaseUrl -notmatch '\Ahttps://') { throw '-BaseUrl must start with https://' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $store = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Toolbox\Releases'
    $code = Invoke-VerifiedStart -Base $BaseUrl -PublicXml $PinnedPublicKey -StoreRoot $store -AllowOlder:$AllowOlder
} catch {
    Write-Host "Not started: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
exit $code
