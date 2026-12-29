# Loaded by smoke-test.ps1. Throwaway keys, temp folders and a web server on
# localhost. Nothing is elevated, installed or sent anywhere.

$CheckGroup = 'release'
. (Join-Path $PSScriptRoot 'release-lib.ps1')

function Start-TestSite {
    # Serves a folder the way Caddy does; NoCharset drops the charset header.
    param([string] $Folder)
    $probe = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = $probe.LocalEndpoint.Port
    $probe.Stop()
    $listener = New-Object Net.HttpListener
    $listener.Prefixes.Add("http://localhost:$port/")
    $listener.Start()
    $options = [hashtable]::Synchronized(@{ NoCharset = $false })
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($listener, $folder, $options)
        while ($listener.IsListening) {
            try {
                $context = $listener.GetContext()
                $rel = $context.Request.Url.AbsolutePath.Trim('/')
                $file = [IO.Path]::Combine($folder, $rel.Replace('/', '\'))
                if ([IO.Directory]::Exists($file)) { $file = [IO.Path]::Combine($file, 'toolbox.ps1') }
                if ([IO.File]::Exists($file)) {
                    $bytes = [IO.File]::ReadAllBytes($file)
                    $context.Response.ContentType = if ($options.NoCharset) { 'text/plain' } else { 'text/plain; charset=utf-8' }
                    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
                } else { $context.Response.StatusCode = 404 }
                $context.Response.Close()
            } catch { }
        }
    }).AddArgument($listener).AddArgument($Folder).AddArgument($options)
    [void]$ps.BeginInvoke()
    @{ Url = "http://localhost:$port"; Listener = $listener; Shell = $ps; Options = $options; Folder = $Folder }
}

function Build-TestRelease {
    param([string] $Out, [string] $Version, [string] $Url, [switch] $Plain)
    $location = Get-Location
    try {
        & (Join-Path $root 'build.ps1') -Release:(-not $Plain) -Version $Version -OutDir $Out -BaseUrl $Url 6>$null
    } finally { Set-Location $location }
}

function Get-BuiltState {
    # What the built script's preflight would put into $Toolbox for this base.
    param([string] $Script, [string] $BaseUrl)
    $copy = $Toolbox.Clone()
    $copy.BaseUrl = $BaseUrl
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($Script, [ref]$null, [ref]$null)
    $wanted = '$Toolbox.ReleaseId', '$Toolbox.ContentBase', '$Toolbox.Files', '$Toolbox.SelfHash'
    $found = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
        $n.Left.Extent.Text -in $wanted }, $true))
    if ($found.Count -ne $wanted.Count) { throw "found $($found.Count) preflight assignments" }
    $Toolbox = $copy
    foreach ($statement in $found) { . ([scriptblock]::Create($statement.Extent.Text)) }
    $copy
}

function Copy-Folder {
    param([string] $From, [string] $To)
    if (Test-Path -LiteralPath $To) { Remove-Item -LiteralPath $To -Recurse -Force }
    Copy-Item -LiteralPath $From -Destination $To -Recurse
}

function Set-TestSignature {
    param([string] $Folder, [string] $PrivateXml = $script:key.Private)
    $data = [IO.File]::ReadAllBytes((Join-Path $Folder 'SHA256SUMS'))
    [IO.File]::WriteAllText((Join-Path $Folder 'SHA256SUMS.sig'), (New-DataSignature -Data $data -PrivateXml $PrivateXml))
}

function New-TestKeyPair {
    $rsa = New-RsaProvider -KeySize 3072
    try { @{ Private = $rsa.ToXmlString($true); Public = $rsa.ToXmlString($false) } }
    finally { $rsa.Dispose() }
}

function New-Publication {
    # r/<id> + root copies + r/current, as the server script leaves them.
    param([string] $Web, [string] $Release, [string] $Id)
    New-Item -ItemType Directory -Path (Join-Path $Web 'r') -Force | Out-Null
    Copy-Folder $Release (Join-Path $Web "r\$Id")
    foreach ($name in Get-ReleaseFileList $Release) {
        if ($name -notmatch '(^|/)toolbox\.ps1$' -and $name -ne 'manifest.json') { continue }
        $target = Join-Path $Web $name.Replace('/', '\')
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $Release $name.Replace('/', '\')) -Destination $target -Force
    }
    [IO.File]::WriteAllText((Join-Path $Web 'r\current'), $Id)
}

function Invoke-Script {
    # A tools script in this process: its messages and exit code.
    param([string] $Name, [hashtable] $Arguments)
    $global:LASTEXITCODE = 0
    $out = & (Join-Path $PSScriptRoot $Name) @Arguments 6>&1 | Out-String
    [pscustomobject]@{ Output = $out; ExitCode = $global:LASTEXITCODE }
}

function Edit-File {
    param([string] $Path)
    [IO.File]::AppendAllText($Path, "`n# tampered`n")
}

if ($CheckGroup -notin $Group) { return }   # the helpers above serve offline-tests.ps1 too

$script:work = Join-Path $testDir 'release'
$script:web = Join-Path $work 'web'
New-Item -ItemType Directory -Path $web -Force | Out-Null
$script:site = Start-TestSite $web
$script:rel = Join-Path $work 'rel'
$script:key = New-TestKeyPair
$script:otherKey = New-TestKeyPair
$script:pub = Join-Path $work 'release.pub.xml'
[IO.File]::WriteAllText($pub, $key.Public)
$savedReleaseKey = $env:RELEASE_KEY
$env:RELEASE_KEY = $null

try {
Build-TestRelease -Out $rel -Version '9.9.9' -Url $site.Url

Check 'release: build writes a complete, unsigned release' {
    if ((Assert-ReleaseContent -Path $rel -Expect '9.9.9') -cne '9.9.9') { throw 'wrong id' }
    $names = @(Get-ReleaseFileList $rel)
    foreach ($name in 'RELEASE', 'toolbox.ps1', 'manifest.json', 'minimal/toolbox.ps1', 'payloads/reapply-local.ps1') {
        if ($names -cnotcontains $name) { throw "$name is not listed" }
    }
    Assert-Fails { Assert-SignedRelease -Path $rel -PublicXml $key.Public } 'not signed'
    $true
}

Check 'release: invalid ids are rejected, and by the build too' {
    foreach ($bad in '1.0', 'v1.0.0', '1.0.0-', '1.0.0-RC1', '1.0.0;x', "1.0.0`n", '../1.0.0', ('1.0.0-' + 'a' * 80)) {
        if (Test-ReleaseId $bad) { throw "accepted '$bad'" }
    }
    Assert-Fails { Build-TestRelease -Out (Join-Path $work 'bad') -Version '1.0' -Url $site.Url } 'not a release id'
    (Test-ReleaseId '1.3.0') -and (Test-ReleaseId '1.3.0-rc.1')
}

Check 'release: the content hash ignores BOM and line endings, nothing else' {
    $a = Get-TextHash "line 1`nline 2`n"
    $a -ceq (Get-TextHash "$([char]0xFEFF)line 1`r`nline 2`r`n") -and $a -cne (Get-TextHash "line 1`nline 2") -and
    $a -cne (Get-TextHash "line 1`nline 3`n")
}

Check 'release: only a release build over http reads from r/<id>' {
    $script = Join-Path $rel 'toolbox.ps1'
    $http = Get-BuiltState $script 'https://t.example.com'
    $folder = Get-BuiltState $script 'C:\copy'
    $plain = Join-Path $work 'plain'
    Build-TestRelease -Out $plain -Version '9.9.9' -Url $site.Url -Plain
    if (Test-Path -LiteralPath (Join-Path $plain 'RELEASE')) { throw 'a plain build wrote RELEASE' }
    $dev = Get-BuiltState (Join-Path $plain 'toolbox.ps1') 'https://t.example.com'
    $http.ContentBase -ceq 'https://t.example.com/r/9.9.9' -and $folder.ContentBase -ceq 'C:\copy' -and
    $dev.ContentBase -ceq 'https://t.example.com' -and $http.Files.ContainsKey('manifest.json')
}

Check 'release: the elevated relaunch keeps the base and runs the same release' {
    . (Get-PreflightCode 'ConvertTo-PSLiteral', 'Get-EnvCarryOver', 'Get-ElevatedCommand')
    $Toolbox = @{ Mode = 'gui'; BaseUrl = 'https://t.example.com'; ContentBase = 'https://t.example.com/r/9.9.9' }
    $command = Get-ElevatedCommand
    $command -match "TOOLBOX_BASE='https://t.example.com';" -and $command -match "irm 'https://t.example.com/r/9.9.9' \| iex"
}

New-Publication -Web $web -Release $rel -Id '9.9.9'
Set-TestSignature (Join-Path $web 'r\9.9.9')

Check 'release: every content file passes the check, over http with and without a charset' {
    $Toolbox = Get-BuiltState (Join-Path $rel 'toolbox.ps1') $site.Url
    try {
        foreach ($charset in $false, $true) {
            $site.Options.NoCharset = $charset
            foreach ($name in @($Toolbox.Files.Keys) + 'toolbox.ps1') {
                if (-not (Get-RemoteText $name)) { throw "nothing for $name" }
            }
        }
    } finally { $site.Options.NoCharset = $false }
    $true
}

Check 'release: the check also passes from a folder, with a BOM or CRLF' {
    $folder = Join-Path $work 'variants'
    Copy-Folder $rel $folder
    $Toolbox = Get-BuiltState (Join-Path $rel 'toolbox.ps1') $folder
    foreach ($eol in "`n", "`r`n") {
        foreach ($bom in $true, $false) {
            foreach ($name in @($Toolbox.Files.Keys) + 'toolbox.ps1') {
                $path = Join-Path $folder $name.Replace('/', '\')
                $text = [IO.File]::ReadAllText($path).Replace("`r`n", "`n").Replace("`n", $eol)
                [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding($bom)))
                [void](Get-RemoteText $name)
            }
        }
    }
    $true
}

Check 'release: a changed or unknown file is refused and never runs' {
    $Toolbox = Get-BuiltState (Join-Path $rel 'toolbox.ps1') $site.Url
    $live = Join-Path $web 'r\9.9.9'
    $marker = Join-Path $work 'ran.txt'
    $payload = Join-Path $live 'payloads\flush-network.ps1'
    try {
        [IO.File]::WriteAllText($payload, "Set-Content -LiteralPath '$marker' -Value x")
        Assert-Fails { Invoke-Payload 'payloads/flush-network.ps1' } 'hash mismatch'
        if (Test-Path -LiteralPath $marker) { throw 'the tampered payload ran' }
        [IO.File]::WriteAllText((Join-Path $live 'payloads\extra.ps1'), '1')
        Assert-Fails { Get-RemoteText 'payloads/extra.ps1' } 'not part of this Toolbox build'
        Assert-Fails { Get-RemoteText 'payloads/../manifest.json' } 'not part of this Toolbox build'
        Assert-Fails { Get-RemoteText 'RELEASE' } 'not part of this Toolbox build'
        Edit-File (Join-Path $live 'manifest.json')
        Assert-Fails { Get-ToolboxManifest 6>$null } 'manifest.json does not match'
        Edit-File (Join-Path $live 'toolbox.ps1')
        Assert-Fails { Get-RemoteText 'toolbox.ps1' } 'toolbox.ps1 does not match'
        # Absolute URLs are somebody else's files.
        [bool](Get-RemoteText "$($site.Url)/r/9.9.9/payloads/extra.ps1")
    } finally {
        New-Publication -Web $web -Release $rel -Id '9.9.9'
        Set-TestSignature $live
    }
}

Check 'release: the worker checks payloads too' {
    $folder = Join-Path $work 'worker'
    Copy-Folder $rel $folder
    Edit-File (Join-Path $folder 'payloads\flush-network.ps1')
    $Toolbox = Get-BuiltState (Join-Path $rel 'toolbox.ps1') $folder
    $Toolbox.DryRun = $false
    $run = Invoke-Worker @(@{ Kind = 'script'; Item = @{ id = 'x'; name = 'X'; run = 'payloads/flush-network.ps1' } })
    $run.Failed -eq 1 -and $run.Log -match 'hash mismatch'
}

function Invoke-Copy {
    param([string] $File, [hashtable] $Vars)
    $saved = @(Get-ChildItem Env:TOOLBOX_*)
    try {
        foreach ($item in $saved) { Remove-Item -LiteralPath "Env:$($item.Name)" }
        foreach ($name in $Vars.Keys) { Set-Item "env:$name" $Vars[$name] }
        $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $File 2>&1 | Out-String
        [pscustomobject]@{ Output = $out; ExitCode = $LASTEXITCODE }
    } finally {
        Get-ChildItem Env:TOOLBOX_* | Remove-Item
        foreach ($item in $saved) { Set-Item -LiteralPath "Env:$($item.Name)" -Value $item.Value }
    }
}

Check 'release: the built script stops on a tampered catalog' {
    $folder = Join-Path $work 'tampered'
    Copy-Folder $rel $folder
    Edit-File (Join-Path $folder 'manifest.json')
    $r = Invoke-Copy (Join-Path $folder 'toolbox.ps1') @{ TOOLBOX_BASE = $folder; TOOLBOX_PRESET = 'minimal'; TOOLBOX_DRYRUN = '1' }
    $r.ExitCode -eq 1 -and $r.Output -match 'does not match this Toolbox build' -and $r.Output -notmatch 'would install'
}

Check 'release: the saved scheduled copy passes its own checks and runs' {
    $Toolbox = Get-BuiltState (Join-Path $rel 'toolbox.ps1') $site.Url
    $Toolbox.Version = '9.9.9'
    $folder = Join-Path $work 'reapply'
    Save-ReapplySnapshot -Folder $folder -Preset 'fresh-install'
    $launcher = Join-Path $folder 'payloads\reapply-local.ps1'
    $code = [IO.File]::ReadAllText($launcher)
    $clear = 'Get-ChildItem Env:TOOLBOX_* | Remove-Item'
    if (-not $code.Contains($clear)) { throw 'reapply-local.ps1 changed, update this test' }
    # The real launcher (hash check included), only forced into a dry run.
    $probe = Join-Path $folder 'payloads\probe.ps1'
    [IO.File]::WriteAllText($probe, $code.Replace($clear, "$clear`n`$env:TOOLBOX_DRYRUN = '1'"))
    $saved = @(Get-ChildItem Env:TOOLBOX_*)
    try {
        $out = & powershell -NoProfile -ExecutionPolicy Bypass -Command "& '$probe' -Preset fresh-install" 2>&1 | Out-String
        $exit = $LASTEXITCODE
    } finally { foreach ($item in $saved) { Set-Item -LiteralPath "Env:$($item.Name)" -Value $item.Value } }
    if ($exit -ne 0 -or $out -notmatch 'would install' -or $out -match 'does not match') { throw "exit $exit : $out" }
    # Every saved file also passes when the saved copy is the content base.
    $Toolbox.ContentBase = $folder
    foreach ($file in (Get-Content -LiteralPath (Join-Path $folder 'hashes.json') -Raw | ConvertFrom-Json).PSObject.Properties.Name) {
        [void](Get-RemoteText $file)
    }
    $true
}

Check 'release: sign with the DPAPI file or RELEASE_KEY, then verify the folder' {
    $folder = Join-Path $work 'signed'
    Copy-Folder $rel $folder
    $keyFile = Join-Path $work 'dpapi.key'
    [IO.File]::WriteAllBytes($keyFile, (Protect-PrivateKey $key.Private))
    $signed = Invoke-Script 'sign-release.ps1' @{ Path = $folder; KeyFile = $keyFile; PublicKey = $pub }
    if ($signed.ExitCode -ne 0) { throw $signed.Output }
    $check = Invoke-Script 'verify-release.ps1' @{ Path = $folder; PublicKey = $pub; Expect = '9.9.9' }
    if ($check.ExitCode -ne 0) { throw $check.Output }
    if (($signed.Output + $check.Output) -match '<D>|<P>') { throw 'the private key was printed' }
    $first = [IO.File]::ReadAllText((Join-Path $folder 'SHA256SUMS.sig'))
    Remove-Item -LiteralPath (Join-Path $folder 'SHA256SUMS.sig')
    try {
        $env:RELEASE_KEY = $key.Private + "`r`n"
        $again = Invoke-Script 'sign-release.ps1' @{ Path = $folder; KeyFile = 'C:\nowhere'; PublicKey = $pub }
    } finally { $env:RELEASE_KEY = $null }
    $again.ExitCode -eq 0 -and $first -ceq [IO.File]::ReadAllText((Join-Path $folder 'SHA256SUMS.sig'))
}

Check 'release: signing refuses a wrong key and a folder that does not match' {
    $folder = Join-Path $work 'nosign'
    Copy-Folder $rel $folder
    $sig = Join-Path $folder 'SHA256SUMS.sig'
    try {
        $env:RELEASE_KEY = $otherKey.Private
        $wrong = Invoke-Script 'sign-release.ps1' @{ Path = $folder; PublicKey = $pub }
        $env:RELEASE_KEY = 'not a key SECRETTEXT'
        $garbage = Invoke-Script 'sign-release.ps1' @{ Path = $folder; PublicKey = $pub }
        $env:RELEASE_KEY = $key.Private
        $id = Invoke-Script 'sign-release.ps1' @{ Path = $folder; PublicKey = $pub; Expect = '9.9.8' }
        $none = Invoke-Script 'sign-release.ps1' @{ Path = $folder; PublicKey = (Join-Path $work 'absent.xml') }
        Edit-File (Join-Path $folder 'toolbox.ps1')
        $changed = Invoke-Script 'sign-release.ps1' @{ Path = $folder; PublicKey = $pub }
    } finally { $env:RELEASE_KEY = $null }
    foreach ($r in $wrong, $garbage, $id, $none, $changed) { if ($r.ExitCode -ne 1) { throw "signed: $($r.Output)" } }
    $wrong.Output -match 'does not belong' -and $garbage.Output -notmatch 'SECRETTEXT' -and -not (Test-Path -LiteralPath $sig)
}

Check 'release: verify fails on an unsigned, changed, extra, missing or foreign release' {
    $good = Join-Path $work 'good'
    Copy-Folder $rel $good
    Set-TestSignature $good
    $folder = Join-Path $work 'broken'
    $cases = @(
        @{ Pattern = 'not signed'; Break = { Remove-Item -LiteralPath (Join-Path $folder 'SHA256SUMS.sig') } }
        @{ Pattern = 'signature .* does not verify'; Break = { Set-TestSignature $folder $otherKey.Private } }
        @{ Pattern = 'signature .* does not verify'; Break = { [IO.File]::WriteAllText((Join-Path $folder 'SHA256SUMS.sig'), 'x') } }
        @{ Pattern = 'signature .* does not verify'; Break = { Edit-File (Join-Path $folder 'SHA256SUMS') } }
        @{ Pattern = 'do not match'; Break = { Edit-File (Join-Path $folder 'payloads\clean-temp.ps1') } }
        @{ Pattern = 'do not match'; Break = { [IO.File]::WriteAllText((Join-Path $folder 'payloads\more.ps1'), 'x') } }
        @{ Pattern = 'unexpected file'; Break = { [IO.File]::WriteAllText((Join-Path $folder 'more.exe'), 'x') } }
        @{ Pattern = 'do not match'; Break = { Remove-Item -LiteralPath (Join-Path $folder 'payloads\clean-temp.ps1') } }
    )
    foreach ($case in $cases) {
        Copy-Folder $good $folder
        & $case.Break
        $r = Invoke-Script 'verify-release.ps1' @{ Path = $folder; PublicKey = $pub }
        if ($r.ExitCode -ne 1 -or $r.Output -notmatch $case.Pattern) { throw "$($case.Pattern): $($r.Output)" }
    }
    $id = Invoke-Script 'verify-release.ps1' @{ Path = $good; PublicKey = $pub; Expect = '1.0.0' }
    $id.ExitCode -eq 1
}

Check 'release: verify -Url accepts the published release and catches a half-updated or tampered one' {
    $live = Join-Path $web 'r\9.9.9'
    New-Publication -Web $web -Release $rel -Id '9.9.9'
    Set-TestSignature $live
    $arguments = @{ Url = "$($site.Url)/"; PublicKey = $pub; Expect = '9.9.9' }
    $ok = Invoke-Script 'verify-release.ps1' $arguments
    if ($ok.ExitCode -ne 0) { throw $ok.Output }
    $cases = @(
        @{ Pattern = 'live /toolbox\.ps1'; File = 'toolbox.ps1' }
        @{ Pattern = 'live /manifest\.json'; File = 'manifest.json' }
        @{ Pattern = 'live /minimal/toolbox\.ps1'; File = 'minimal\toolbox.ps1' }
        @{ Pattern = 'does not match its signed hash'; File = 'r\9.9.9\payloads\clean-temp.ps1' }
        @{ Pattern = 'signature .* does not verify'; File = 'r\9.9.9\SHA256SUMS' }
    )
    try {
        foreach ($case in $cases) {
            $path = Join-Path $web $case.File
            $bytes = [IO.File]::ReadAllBytes($path)
            Edit-File $path
            $r = Invoke-Script 'verify-release.ps1' $arguments
            [IO.File]::WriteAllBytes($path, $bytes)
            if ($r.ExitCode -ne 1 -or $r.Output -notmatch $case.Pattern) { throw "$($case.File): $($r.Output)" }
        }
        # A correctly signed old release served under a newer name.
        Copy-Folder $live (Join-Path $web 'r\9.9.10')
        [IO.File]::WriteAllText((Join-Path $web 'r\current'), '9.9.10')
        $swap = Invoke-Script 'verify-release.ps1' @{ Url = $site.Url; PublicKey = $pub }
        if ($swap.ExitCode -ne 1 -or $swap.Output -notmatch 'different release') { throw $swap.Output }
        [IO.File]::WriteAllText((Join-Path $web 'r\current'), '../9.9.9')
        $odd = Invoke-Script 'verify-release.ps1' @{ Url = $site.Url; PublicKey = $pub }
        $odd.ExitCode -eq 1 -and $odd.Output -match 'valid release id'
    } finally {
        New-Publication -Web $web -Release $rel -Id '9.9.9'
        Set-TestSignature $live
    }
}

Check 'release: the launcher orders versions correctly' {
    . (Join-Path $PSScriptRoot 'start-verified.ps1')
    $order = '1.2.0', '1.3.0-alpha', '1.3.0-rc.2', '1.3.0-rc.10', '1.3.0-rc.10.1', '1.3.0', '1.10.0', '2.0.0', '10000000000000000000.0.0'
    for ($i = 1; $i -lt $order.Count; $i++) {
        if ((Compare-ReleaseId $order[$i] $order[$i - 1]) -ne 1) { throw "$($order[$i]) is not after $($order[$i - 1])" }
        if ((Compare-ReleaseId $order[$i - 1] $order[$i]) -ne -1) { throw "$($order[$i - 1]) is not before $($order[$i])" }
    }
    (Compare-ReleaseId '1.3.0' '1.3.0') -eq 0
}

Check 'release: the launcher stores only what verifies, and refuses a rollback' {
    . (Join-Path $PSScriptRoot 'start-verified.ps1')
    $store = Join-Path $work 'store'
    $live = Join-Path $web 'r\9.9.9'
    New-Publication -Web $web -Release $rel -Id '9.9.9'
    Set-TestSignature $live
    $save = { Save-VerifiedRelease -Base $site.Url -PublicXml $key.Public -StoreRoot $store }
    function Assert-Nothing { if (Test-Path -LiteralPath $store) { throw 'something was stored' } }

    Assert-Fails { Save-VerifiedRelease -Base $site.Url -PublicXml '' -StoreRoot $store } 'no public key'
    Assert-Fails { Save-VerifiedRelease -Base $site.Url -PublicXml $otherKey.Public -StoreRoot $store } 'does not verify'
    $script = Join-Path $live 'toolbox.ps1'
    $bytes = [IO.File]::ReadAllBytes($script)
    Edit-File $script
    Assert-Fails $save 'does not match its signed hash'
    [IO.File]::WriteAllBytes($script, $bytes)
    Copy-Folder $live (Join-Path $web 'r\10.0.0')
    [IO.File]::WriteAllText((Join-Path $web 'r\current'), '10.0.0')
    Assert-Fails $save 'different release'
    Assert-Nothing

    [IO.File]::WriteAllText((Join-Path $web 'r\current'), '9.9.9')
    $file = & $save
    if ($file -ne (Join-Path $store '9.9.9\toolbox.ps1')) { throw "stored at $file" }
    if ((Get-BytesHash ([IO.File]::ReadAllBytes($file))) -cne (Get-BytesHash $bytes)) { throw 'other bytes stored' }
    [void](& $save)   # the same release again is fine

    # A newer release ran here before: the older one needs -AllowOlder.
    New-Item -ItemType Directory -Path (Join-Path $store '9.10.0') | Out-Null
    Set-Content -LiteralPath (Join-Path $store '9.10.0\toolbox.ps1') -Value '1'
    Remove-Item -LiteralPath $file
    Assert-Fails $save 'older than 9\.10\.0'
    if (Test-Path -LiteralPath $file) { throw 'the older release was stored anyway' }
    $allowed = Save-VerifiedRelease -Base $site.Url -PublicXml $key.Public -StoreRoot $store -AllowOlder
    (Test-Path -LiteralPath $allowed) -and (Get-NewestStoredId $store) -ceq '9.10.0'
}

Check 'release: the launcher runs the stored file with TOOLBOX_* and returns its exit code' {
    . (Join-Path $PSScriptRoot 'start-verified.ps1')
    New-Publication -Web $web -Release $rel -Id '9.9.9'
    Set-TestSignature (Join-Path $web 'r\9.9.9')
    $saved = @(Get-ChildItem Env:TOOLBOX_*)
    try {
        $env:TOOLBOX_ACTION = 'launcher-probe'   # refused by preflight with exit 2
        $env:TOOLBOX_DRYRUN = '1'
        $code = Invoke-VerifiedStart -Base $site.Url -PublicXml $key.Public -StoreRoot (Join-Path $work 'store2') 6>$null
    } finally {
        Get-ChildItem Env:TOOLBOX_* | Remove-Item
        foreach ($item in $saved) { Set-Item -LiteralPath "Env:$($item.Name)" -Value $item.Value }
    }
    # The stored script must read from the same site, and the console stays clean.
    function Start-StoredToolbox { $env:TOOLBOX_BASE }
    $before = $env:TOOLBOX_BASE
    try {
        $env:TOOLBOX_BASE = $null
        $base = Invoke-VerifiedStart -Base $site.Url -PublicXml $key.Public -StoreRoot (Join-Path $work 'store2') 6>$null
        $left = $env:TOOLBOX_BASE
    } finally { $env:TOOLBOX_BASE = $before }
    $code -eq 2 -and $base -eq $site.Url.TrimEnd('/') -and -not $left
}

Check 'release: the launcher refuses to run without elevation' {
    $admin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($admin) {
        Write-Host '        SKIPPED: this console is elevated' -ForegroundColor Yellow
        return $true
    }
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'start-verified.ps1') -BaseUrl 'https://localhost:1' 2>&1 | Out-String
    $LASTEXITCODE -eq 1 -and $out -match 'Administrator'
}

Check 'release: the launcher in the repo pins the key of keys/' {
    . (Join-Path $PSScriptRoot 'start-verified.ps1')
    $committed = Join-Path $root 'keys\release.pub.xml'
    if (-not (Test-Path -LiteralPath $committed)) {
        Write-Host '        SKIPPED: keys/release.pub.xml does not exist yet (run tools\new-release-key.ps1)' -ForegroundColor Yellow
        return $PinnedPublicKey -ceq ''
    }
    $xml = [IO.File]::ReadAllText($committed).Trim()
    $pem = [IO.File]::ReadAllText((Join-Path $root 'keys\release.pub.pem')).Replace("`r`n", "`n")
    $PinnedPublicKey -ceq $xml -and $pem -ceq (ConvertTo-PublicPem $xml)
}

Check 'release: openssl verifies a release-lib signature with the generated PEM' {
    $openssl = (Get-Command openssl -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $openssl) {
        $git = (Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
        if ($git) { $openssl = Join-Path (Split-Path -Parent (Split-Path -Parent $git)) 'mingw64\bin\openssl.exe' }
    }
    if (-not $openssl -or -not (Test-Path -LiteralPath $openssl)) { throw 'openssl not found (it ships with Git for Windows)' }
    $pem = Join-Path $work 'pub.pem'
    $data = Join-Path $work 'data.bin'
    $sig = Join-Path $work 'data.sig'
    $bytes = [Text.Encoding]::UTF8.GetBytes("abc  toolbox.ps1`n")
    [IO.File]::WriteAllText($pem, (ConvertTo-PublicPem $key.Public))
    [IO.File]::WriteAllBytes($data, $bytes)
    [IO.File]::WriteAllBytes($sig, [Convert]::FromBase64String((New-DataSignature -Data $bytes -PrivateXml $key.Private)))
    $good = & $openssl dgst -sha256 -verify $pem -signature $sig $data
    if ($LASTEXITCODE -ne 0) { throw "openssl rejected it: $good" }
    [IO.File]::WriteAllBytes($data, $bytes + [byte]10)
    $ErrorActionPreference = 'Continue'   # the expected complaint goes to stderr
    & $openssl dgst -sha256 -verify $pem -signature $sig $data 2>&1 | Out-Null
    $LASTEXITCODE -ne 0
}

Check 'release: the key is created once and reaches gh through stdin only' {
    $keys = Join-Path $work 'keys'
    $private = Join-Path $work 'private\release.key'
    $launcher = Join-Path $work 'launcher.ps1'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'start-verified.ps1') -Destination $launcher
    # The repo's copy may already carry the real key.
    [IO.File]::WriteAllText($launcher, [regex]::Replace([IO.File]::ReadAllText($launcher),
        "(?m)^\`$PinnedPublicKey = '[^'\r\n]*'", "`$`$PinnedPublicKey = ''"))
    $gh = Join-Path $work 'gh.cmd'
    Set-Content -LiteralPath $gh -Encoding ASCII -Value '@echo off', 'echo %* > "%~dp0gh-args.txt"', 'findstr "^" > "%~dp0gh-stdin.txt"'
    $arguments = @{ PrivateKeyPath = $private; KeysDir = $keys; LauncherPath = $launcher }
    $output = & (Join-Path $PSScriptRoot 'new-release-key.ps1') @arguments 6>&1 | Out-String
    $xml = [IO.File]::ReadAllText((Join-Path $keys 'release.pub.xml'))
    . $launcher
    if ($PinnedPublicKey -cne $xml -or $xml -match '<D>') { throw 'the launcher does not pin the public key' }
    $secret = Get-PrivateKeyXml -KeyFile $private
    if ($secret -notmatch '<D>' -or $output -match '<D>') { throw 'private key missing, or printed' }
    if ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($private)) -match '<RSAKeyValue>') { throw 'stored in the clear' }
    Assert-Fails { & (Join-Path $PSScriptRoot 'new-release-key.ps1') @arguments } 'Refusing to overwrite'
    Remove-Item -LiteralPath (Join-Path $keys 'release.pub.pem')
    Assert-Fails { & (Join-Path $PSScriptRoot 'new-release-key.ps1') @arguments -SetGitHubSecret -Gh $gh } 'Refusing to overwrite'
    [IO.File]::WriteAllText((Join-Path $keys 'release.pub.pem'), (ConvertTo-PublicPem $xml))
    & (Join-Path $PSScriptRoot 'new-release-key.ps1') @arguments -SetGitHubSecret -Gh $gh 6>$null
    $sent = [IO.File]::ReadAllText((Join-Path $work 'gh-stdin.txt')).Trim()
    $said = [IO.File]::ReadAllText((Join-Path $work 'gh-args.txt'))
    $sent -ceq $secret -and $said.Trim() -ceq 'secret set RELEASE_KEY --env production'
}

Check 'release: a file reaches a process''s stdin byte for byte' {
    $source = Join-Path $work 'binary.in'
    $target = Join-Path $work 'binary.out'
    $bytes = New-Object byte[] 70000
    (New-Object Random 7).NextBytes($bytes)
    $bytes[0] = 0xEF; $bytes[1] = 0xBB; $bytes[2] = 0xBF
    [IO.File]::WriteAllBytes($source, $bytes)
    $reader = Join-Path $work 'reader.ps1'
    Set-Content -LiteralPath $reader -Encoding ASCII -Value @'
param($Target)
$out = [IO.File]::Create($Target)
[Console]::OpenStandardInput().CopyTo($out)
$out.Close()
exit 7
'@
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $code = Send-FileToProcess -FilePath $exe -InputFile $source -Arguments "-NoProfile -ExecutionPolicy Bypass -File `"$reader`" `"$target`""
    $code -eq 7 -and (Get-BytesHash ([IO.File]::ReadAllBytes($target))) -ceq (Get-BytesHash $bytes)
}

Check 'release: workflows pin every action and keep expressions out of shell code' {
    $files = @(Get-ChildItem (Join-Path $root '.github\workflows') -Filter *.yml)
    if ($files.Count -ne 4) { throw "expected 4 workflows, found $($files.Count)" }
    foreach ($file in $files) {
        foreach ($line in Get-Content -LiteralPath $file.FullName) {
            if ($line -notmatch '^\s*(-\s*)?uses:\s*(\S+)(.*)$') { continue }
            $target = $matches[2]
            $comment = $matches[3]
            if ($target -like './*') { continue }
            if ($target -cnotmatch '\Aactions/[a-z-]+@[0-9a-f]{40}\z' -or $comment -notmatch '#\s*v\d') {
                throw "$($file.Name): $target"
            }
        }
    }
    $python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $checker = Join-Path $PSScriptRoot 'check-workflows.py'
    $out = if ($python) { & $python.Source $checker (Join-Path $root '.github\workflows') 2>&1 | Out-String }
    if (-not $python -or $LASTEXITCODE -eq 3) {
        Write-Host '        SKIPPED: YAML parsing (no python with PyYAML)' -ForegroundColor Yellow
        return $true
    }
    if ($LASTEXITCODE -ne 0) { throw $out }
    $true
}
} finally {
    $env:RELEASE_KEY = $savedReleaseKey
    $site.Listener.Stop()
    $site.Listener.Close()
}
