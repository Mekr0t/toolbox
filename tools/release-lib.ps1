# Shared by build.ps1, deploy.ps1 and the release tools. Runs in Windows
# PowerShell 5.1 and in PowerShell 7 on Linux. Dot-source it.
#
# A release is a folder with RELEASE (the id), toolbox.ps1, manifest.json,
# payloads\*.ps1, <preset>\toolbox.ps1, SHA256SUMS and SHA256SUMS.sig.

# 'r' and 'payloads' are folders of the server layout, never presets.
$ReleaseFilePattern = '\A(RELEASE|toolbox\.ps1|manifest\.json|payloads/[A-Za-z0-9_][A-Za-z0-9_-]*\.ps1|(?!(?:r|payloads)/)[A-Za-z0-9][A-Za-z0-9_-]*/toolbox\.ps1)\z'

function Test-ReleaseId {
    param([string] $Id)
    $Id.Length -le 64 -and $Id -cmatch '\A[0-9]+\.[0-9]+\.[0-9]+(-[a-z0-9]+(\.[a-z0-9]+)*)?\z'
}

function Get-BytesHash {
    param([byte[]] $Bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { -join ($sha.ComputeHash($Bytes) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Get-ReleaseFileList {
    # Every file except SHA256SUMS and the signature, '/' separated, ordinal order.
    param([string] $Path)
    # GetFullPath: a short 8.3 path has another length than the names below it.
    $root = [IO.Path]::GetFullPath((Get-Item -LiteralPath $Path -Force).FullName).TrimEnd('\', '/')
    $names = New-Object 'System.Collections.Generic.List[string]'
    foreach ($item in Get-ChildItem -LiteralPath $root -Recurse -Force) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "$($item.FullName) is a link" }
        if ($item.PSIsContainer) { continue }
        $name = $item.FullName.Substring($root.Length + 1).Replace('\', '/')
        if ($name -cin 'SHA256SUMS', 'SHA256SUMS.sig') { continue }
        if ($name -cnotmatch $ReleaseFilePattern) { throw "unexpected file in the release: $name" }
        $names.Add($name)
    }
    $names.Sort([StringComparer]::Ordinal)
    $names.ToArray()
}

function Get-SumsText {
    param([string] $Path)
    $root = (Get-Item -LiteralPath $Path -Force).FullName
    -join @(Get-ReleaseFileList $root | ForEach-Object {
        '{0}  {1}{2}' -f (Get-BytesHash ([IO.File]::ReadAllBytes((Join-Path $root $_)))), $_, "`n"
    })
}

function Write-ReleaseSums {
    param([string] $Path)
    $root = (Get-Item -LiteralPath $Path -Force).FullName
    [IO.File]::WriteAllText((Join-Path $root 'SHA256SUMS'), (Get-SumsText $root), (New-Object Text.UTF8Encoding($false)))
}

function Assert-ReleaseContent {
    <#  SHA256SUMS lists exactly what is in the folder and RELEASE is a valid id.
        Says nothing about who made it. Returns the id. #>
    param([string] $Path, [string] $Expect)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "no such release folder: $Path" }
    $root = (Get-Item -LiteralPath $Path -Force).FullName
    foreach ($name in 'RELEASE', 'toolbox.ps1', 'manifest.json', 'SHA256SUMS') {
        if (-not (Test-Path -LiteralPath (Join-Path $root $name) -PathType Leaf)) { throw "the release has no $name" }
    }
    $sums = [IO.File]::ReadAllBytes((Join-Path $root 'SHA256SUMS'))
    if ((Get-BytesHash $sums) -cne (Get-BytesHash ([Text.Encoding]::UTF8.GetBytes((Get-SumsText $root))))) {
        throw 'the files do not match SHA256SUMS (changed, missing or extra file)'
    }
    $id = [IO.File]::ReadAllText((Join-Path $root 'RELEASE'))
    if (-not (Test-ReleaseId $id)) { throw 'RELEASE does not hold a valid release id' }
    if ($Expect -and $id -cne $Expect) { throw "expected release $Expect, found $id" }
    $id
}

# --- keys and signatures ------------------------------------------------------

function New-RsaProvider {
    # .NET Framework's RSA.Create() is an old CSP that cannot always do SHA-256.
    param([int] $KeySize)
    if ($PSVersionTable.PSEdition -ne 'Core') {
        if ($KeySize) { return New-Object Security.Cryptography.RSACng($KeySize) }
        return New-Object Security.Cryptography.RSACng
    }
    $rsa = [Security.Cryptography.RSA]::Create()
    if ($KeySize) { $rsa.KeySize = $KeySize }
    $rsa
}

function Import-RsaXml {
    param([string] $Xml)
    $rsa = New-RsaProvider
    try { $rsa.FromXmlString($Xml.Trim([char[]]@([char]0xFEFF, ' ', "`t", "`r", "`n"))) }
    catch {
        # The .NET message can quote the input, which may be a private key.
        throw 'not a valid RSA key in .NET XML format'
    }
    if ($rsa.KeySize -lt 3072) { throw 'the RSA key is shorter than 3072 bits' }
    $rsa
}

function New-DataSignature {
    param([byte[]] $Data, [string] $PrivateXml)
    $rsa = Import-RsaXml $PrivateXml
    try {
        [Convert]::ToBase64String($rsa.SignData($Data,
            [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1))
    } finally { $rsa.Dispose() }
}

function Test-DataSignature {
    param([byte[]] $Data, [string] $Signature, [string] $PublicXml)
    try { $bytes = [Convert]::FromBase64String($Signature.Trim()) }
    catch { return $false }
    $rsa = Import-RsaXml $PublicXml
    try {
        $rsa.VerifyData($Data, $bytes,
            [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    } finally { $rsa.Dispose() }
}

function Read-PublicKey {
    param([string] $Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "no public key at $Path (tools\new-release-key.ps1 creates keys\release.pub.xml)"
    }
    [IO.File]::ReadAllText((Get-Item -LiteralPath $Path).FullName)
}

function Assert-SignedRelease {
    # Signature first, then the content the signature vouches for. Returns the id.
    param([string] $Path, [string] $PublicXml, [string] $Expect)
    $sums = Join-Path $Path 'SHA256SUMS'
    $sig = Join-Path $Path 'SHA256SUMS.sig'
    if (-not (Test-Path -LiteralPath $sums -PathType Leaf)) { throw 'the release has no SHA256SUMS' }
    if (-not (Test-Path -LiteralPath $sig -PathType Leaf)) { throw 'the release is not signed (no SHA256SUMS.sig)' }
    $bytes = [IO.File]::ReadAllBytes((Get-Item -LiteralPath $sums).FullName)
    $signature = [IO.File]::ReadAllText((Get-Item -LiteralPath $sig).FullName)
    if (-not (Test-DataSignature -Data $bytes -Signature $signature -PublicXml $PublicXml)) {
        throw 'the signature of SHA256SUMS does not verify'
    }
    Assert-ReleaseContent -Path $Path -Expect $Expect
}

function ConvertTo-DerNode {
    param([byte] $Tag, [byte[]] $Body)
    $head = New-Object 'System.Collections.Generic.List[byte]'
    $head.Add($Tag)
    if ($Body.Length -lt 128) {
        $head.Add([byte]$Body.Length)
    } else {
        $length = New-Object 'System.Collections.Generic.List[byte]'
        for ($n = $Body.Length; $n -gt 0; $n = $n -shr 8) { $length.Insert(0, [byte]($n -band 0xFF)) }
        $head.Add([byte](0x80 -bor $length.Count))
        $head.AddRange($length)
    }
    $head.AddRange($Body)
    , $head.ToArray()
}

function ConvertTo-DerInteger {
    # DER integers are signed: a leading high bit needs a zero byte in front.
    param([byte[]] $Value)
    $start = 0
    while ($start -lt $Value.Length - 1 -and $Value[$start] -eq 0) { $start++ }
    $body = [byte[]]($Value[$start..($Value.Length - 1)])
    if ($body[0] -band 0x80) { $body = [byte[]](@([byte]0) + $body) }
    , (ConvertTo-DerNode 0x02 $body)
}

function ConvertTo-PublicPem {
    # SubjectPublicKeyInfo, which .NET Framework cannot export by itself.
    param([string] $PublicXml)
    $rsa = Import-RsaXml $PublicXml
    try { $key = $rsa.ExportParameters($false) } finally { $rsa.Dispose() }
    $numbers = ConvertTo-DerNode 0x30 ([byte[]]((ConvertTo-DerInteger $key.Modulus) + (ConvertTo-DerInteger $key.Exponent)))
    # OID 1.2.840.113549.1.1.1 (rsaEncryption) and a NULL parameter
    $algorithm = [byte[]](0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00)
    $bits = ConvertTo-DerNode 0x03 ([byte[]](@([byte]0) + $numbers))
    $text = [Convert]::ToBase64String((ConvertTo-DerNode 0x30 ([byte[]]($algorithm + $bits))))
    $lines = for ($i = 0; $i -lt $text.Length; $i += 64) { $text.Substring($i, [Math]::Min(64, $text.Length - $i)) }
    "-----BEGIN PUBLIC KEY-----`n$($lines -join "`n")`n-----END PUBLIC KEY-----`n"
}

# --- private key at rest (Windows only) ---------------------------------------

function Get-DefaultKeyFile {
    Join-Path $env:LOCALAPPDATA 'Toolbox-release\release.key'
}

function Protect-PrivateKey {
    param([string] $Xml)
    Add-Type -AssemblyName System.Security
    , [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($Xml), $null,
        [Security.Cryptography.DataProtectionScope]::CurrentUser)
}

function Get-PrivateKeyXml {
    # RELEASE_KEY (CI) wins over the DPAPI file of this PC.
    param([string] $KeyFile)
    if ($env:RELEASE_KEY) { return $env:RELEASE_KEY }
    if (-not $KeyFile) { $KeyFile = Get-DefaultKeyFile }
    if (-not (Test-Path -LiteralPath $KeyFile -PathType Leaf)) {
        throw "no private key: $KeyFile does not exist and RELEASE_KEY is not set"
    }
    Add-Type -AssemblyName System.Security
    $bytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes((Get-Item -LiteralPath $KeyFile).FullName),
        $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    [Text.Encoding]::UTF8.GetString($bytes)
}

# --- transfer -----------------------------------------------------------------

function Send-FileToProcess {
    <#  The file becomes the process's stdin byte for byte. A PowerShell pipeline
        would decode and re-encode it. Returns the exit code. #>
    param([string] $FilePath, [string] $Arguments, [string] $InputFile)
    $proc = Start-Process -FilePath $FilePath -ArgumentList $Arguments -RedirectStandardInput $InputFile -NoNewWindow -PassThru
    [void]$proc.Handle   # without this ExitCode can stay empty
    $proc.WaitForExit()
    $proc.ExitCode
}
