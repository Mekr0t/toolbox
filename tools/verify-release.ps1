<#
    Checks a signed release, in a folder or on the live server.

        .\tools\verify-release.ps1 -Path .\dist
        .\tools\verify-release.ps1 -Url https://tools.example.com -Expect 1.3.0

    Folder: signature, every hash, nothing missing or extra, id.
    URL: the release named by r/current the same way, and that the files served
    at the root are the ones of that release. Exit code 1 on any problem.
#>
[CmdletBinding()]
param(
    [string] $Path,
    [string] $Url,
    [string] $Expect,
    [string] $PublicKey
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$tools = Split-Path -Parent $MyInvocation.MyCommand.Path
$root  = Split-Path -Parent $tools
. (Join-Path $tools 'release-lib.ps1')
if (-not $PublicKey) { $PublicKey = Join-Path (Join-Path $root 'keys') 'release.pub.xml' }

function Get-UrlBytes {
    param([string] $Base, [string] $Name)
    $address = '{0}/{1}?cb={2}' -f $Base, $Name, [DateTime]::UtcNow.Ticks
    try {
        $request = [Net.WebRequest]::Create($address)
        $request.Timeout = 30000
        $request.ReadWriteTimeout = 30000
        $response = $request.GetResponse()
        try {
            $source = $response.GetResponseStream()
            $buffer = New-Object byte[] 65536
            $data = New-Object IO.MemoryStream
            while (($read = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $data.Write($buffer, 0, $read)
                if ($data.Length -gt 20MB) { throw 'the file is larger than 20 MB' }
            }
            , $data.ToArray()
        } finally { $response.Close() }
    } catch {
        throw "cannot download $Base/$Name - $($_.Exception.Message)"
    }
}

function Assert-LiveRelease {
    param([string] $Base, [string] $PublicXml, [string] $Expect)
    $ascii = [Text.Encoding]::ASCII
    $id = $ascii.GetString((Get-UrlBytes $Base 'r/current'))
    if (-not (Test-ReleaseId $id)) { throw 'r/current does not hold a valid release id' }
    if ($Expect -and $id -cne $Expect) { throw "expected release $Expect, the server has $id active" }

    $sums = Get-UrlBytes $Base "r/$id/SHA256SUMS"
    $signature = $ascii.GetString((Get-UrlBytes $Base "r/$id/SHA256SUMS.sig"))
    if (-not (Test-DataSignature -Data $sums -Signature $signature -PublicXml $PublicXml)) {
        throw "the signature of release $id does not verify"
    }
    # Everything below is vouched for by that signature, names included.
    $hashes = [ordered]@{}
    foreach ($line in [Text.Encoding]::UTF8.GetString($sums).Split("`n")) {
        if (-not $line) { continue }
        if ($line -cnotmatch '\A([0-9a-f]{64})  (.+)\z') { throw 'SHA256SUMS has an invalid line' }
        $hash = $matches[1]
        $name = $matches[2]
        if ($name -cnotmatch $ReleaseFilePattern) { throw "SHA256SUMS lists an unexpected file: $name" }
        $hashes[$name] = $hash
    }
    foreach ($name in 'RELEASE', 'toolbox.ps1', 'manifest.json') {
        if (-not $hashes.Contains($name)) { throw "release $id has no $name" }
    }
    if ($hashes['RELEASE'] -cne (Get-BytesHash ($ascii.GetBytes($id)))) {
        throw "the signed release under r/$id is a different release"
    }
    foreach ($name in $hashes.Keys) {
        if ((Get-BytesHash (Get-UrlBytes $Base "r/$id/$name")) -cne $hashes[$name]) {
            throw "r/$id/$name does not match its signed hash"
        }
        # What the one-liners and the old layout read from the root.
        if ($name -cin 'toolbox.ps1', 'manifest.json' -or $name -cmatch '\A(?!payloads/)[^/]+/toolbox\.ps1\z') {
            if ((Get-BytesHash (Get-UrlBytes $Base $name)) -cne $hashes[$name]) {
                throw "the live /$name is not the one of release $id"
            }
        }
    }
    $id
}

try {
    if ([bool]$Path -eq [bool]$Url) { throw 'use exactly one of -Path and -Url' }
    $publicXml = Read-PublicKey $PublicKey
    if ($Path) {
        $id = Assert-SignedRelease -Path $Path -PublicXml $publicXml -Expect $Expect
        Write-Host "OK: release $id in $Path is signed and complete." -ForegroundColor Green
    } else {
        if ($PSVersionTable.PSEdition -ne 'Core') { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 }
        $id = Assert-LiveRelease -Base $Url.TrimEnd('/') -PublicXml $publicXml -Expect $Expect
        Write-Host "OK: $Url serves signed release $id." -ForegroundColor Green
    }
} catch {
    Write-Host "Verification failed: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
exit 0
