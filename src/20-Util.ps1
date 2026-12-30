# =============================================================================
#  Toolbox :: small utilities (used by both UI and worker)
# =============================================================================

function Test-Cmd {
    param([Parameter(Mandatory)][string] $Name)
    [bool](Get-Command $Name -CommandType Application, Cmdlet, Function -ErrorAction SilentlyContinue)
}

function Remove-Bom {
    <#  A UTF-8 BOM reaches us one of two ways: as U+FEFF when the server
        declared a utf-8 charset, or as the three characters its raw bytes
        decode to under latin-1 when it did not. Either one breaks
        ConvertFrom-Json and iex, so strip both. #>
    param([string] $Text)
    if (-not $Text) { return $Text }
    if ($Text[0] -eq [char]0xFEFF) { return $Text.Substring(1) }
    if ($Text.Length -ge 3 -and
        [int][char]$Text[0] -eq 239 -and [int][char]$Text[1] -eq 187 -and [int][char]$Text[2] -eq 191) {
        return $Text.Substring(3)
    }
    $Text
}

function Get-TextHash {
    <#  What a build records for its content files and what a download is
        checked against: SHA-256 of the text as UTF-8, without a byte-order
        mark and with CRLF turned into LF. The same file gives the same hash
        from a web server, from a folder and from either kind of checkout. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Text)
    $plain = $Text.TrimStart([char]0xFEFF).Replace("`r`n", "`n")
    $sha = [Security.Cryptography.SHA256]::Create()
    try { -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($plain)) | ForEach-Object { $_.ToString('x2') }) }
    finally { $sha.Dispose() }
}

function Assert-ContentHash {
    param([string] $Path, [string] $Text)
    if ($Path -ceq 'toolbox.ps1' -and $Toolbox.SelfHash) {
        # A script cannot contain its own hash, so it was taken with the
        # placeholder in that spot. Split, or build.ps1 would fill it in here.
        $expected = $Toolbox.SelfHash
        $Text = $Text.Replace($expected, ('{{' + 'SELF_HASH}}'))
    } else {
        $expected = $Toolbox.Files[$Path]
    }
    if (-not $expected) { throw "$Path is not part of this Toolbox build. Nothing was run." }
    if ((Get-TextHash $Text) -cne $expected) {
        throw "$Path does not match this Toolbox build (hash mismatch). Nothing was run. Start Toolbox again; if it repeats, the server is damaged or was tampered with."
    }
}

function Read-WebBytes {
    <#  A whole file, or an exception: also when the server falls silent in the
        middle or hangs up early, which Invoke-WebRequest waits for or overlooks.
        -Seconds is the longest silence, -MostSeconds the whole transfer. #>
    param([string] $Url, [int] $Seconds, [int] $MostSeconds = 120)
    $request = [Net.WebRequest]::Create($Url)
    $request.Timeout = $request.ReadWriteTimeout = $Seconds * 1000
    $request.UserAgent = 'Mozilla/5.0 (Windows NT) WindowsPowerShell/5.1'
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $response = $request.GetResponse()
    try {
        $stream = $response.GetResponseStream()
        $memory = New-Object IO.MemoryStream
        $buffer = [byte[]]::new(65536)
        while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $memory.Write($buffer, 0, $read)
            if ($watch.Elapsed.TotalSeconds -gt $MostSeconds) { throw 'The download took too long.' }
        }
        if ($response.ContentLength -ge 0 -and $memory.Length -ne $response.ContentLength) { throw 'The server broke off the download.' }
    } catch {
        # As the same kind of error, whatever went wrong on the way.
        throw (New-Object Net.WebException($_.Exception.GetBaseException().Message, [Net.WebExceptionStatus]::ReceiveFailure))
    } finally { $request.Abort(); $response.Dispose() }
    , $memory.ToArray()
}

function Get-RemoteText {
    <#  Fetches a text resource relative to the Toolbox content base (or
        absolute). A base that is not http(s) is treated as a directory and read
        off disk, so the catalog can be served from a folder -- dist\ during
        development, or a folder mapped into a VM -- with no web server.
        In a built script every relative path must match the hash recorded at
        build time. Modules loaded from src\ have no table and no check.
        When the server gives no answer, or an error instead of the file, the
        saved copy (32-Offline) stands in. An answer with the wrong content never
        falls back: it may be an attack, and somebody should see it. -WebOnly
        asks the server whatever is saved. #>
    param([Parameter(Mandatory)][string] $Path, [switch] $WebOnly)

    $absolute = $Path -match '^https?://'
    $base = if ($Toolbox.ContentBase) { $Toolbox.ContentBase } else { $Toolbox.BaseUrl }
    $checked = -not $absolute -and $null -ne $Toolbox.Files

    if ($checked -and $Path -cne 'toolbox.ps1' -and -not $Toolbox.Files.ContainsKey($Path)) {
        throw "$Path is not part of this Toolbox build. Nothing was run."
    }

    if (-not $absolute -and $base -notmatch '^https?://') {
        $text = Remove-Bom (Get-Content -LiteralPath (Join-Path $base ($Path -replace '/', '\')) -Raw -Encoding UTF8)
    } else {
        $url = if ($absolute) { $Path } else { '{0}/{1}' -f $base, $Path.TrimStart('/') }
        $url = '{0}{1}cb={2}' -f $url, $(if ($url.Contains('?')) { '&' } else { '?' }), [DateTime]::UtcNow.Ticks
        $saved = if ($checked -and -not $WebOnly) { Get-OfflineText $Path }
        # A server that was just silent is not waited for again; only a check asks it.
        if ($saved -and $Toolbox.WebError) { $Toolbox.Offline = @{ Date = Get-OfflineDate }; return $saved }
        try {
            # Checked files are always UTF-8, whatever charset the server claims.
            $text = if ($checked) {
                $seconds = if ($saved -or $WebOnly -or $Toolbox.WebError) { 10 } else { 20 }
                Remove-Bom ([Text.Encoding]::UTF8.GetString((Read-WebBytes $url $seconds)))
            } else { Remove-Bom (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 60).Content }
        } catch {
            if (-not $checked -or $WebOnly) { throw }
            $Toolbox.WebError = [string]$_.Exception.GetBaseException().Message
            if (-not $saved) { throw }
            $Toolbox.Offline = @{ Date = Get-OfflineDate }
            return $saved
        }
    }
    if ($checked) {
        Assert-ContentHash -Path $Path -Text ([string]$text)
        $Toolbox.WebError = ''
        $Toolbox.Offline = $null
    }
    $text
}

function Invoke-Cli {
    <#  Runs a console tool, streams its output into the log, returns the exit code.
        Output is redirected to temp files so large output can never deadlock us.
        In the diagnostic mode of the window the log gets the command, all it
        printed and its exit code. The arguments hold ids and paths, no secrets. #>
    param(
        [Parameter(Mandatory)][string] $FilePath,
        [string] $Arguments = '',
        [int[]]  $SuccessCodes = @(0),
        [switch] $Quiet
    )
    $out = [IO.Path]::GetTempFileName()
    $err = [IO.Path]::GetTempFileName()
    $detail = [bool]$RunOptions.Detail
    $watch = [Diagnostics.Stopwatch]::StartNew()
    if ($detail) { Write-Log "  > $FilePath $Arguments" 'dim' }
    try {
        $p = Start-Process -FilePath $FilePath -ArgumentList $Arguments -NoNewWindow -Wait -PassThru -ErrorAction Stop `
                           -RedirectStandardOutput $out -RedirectStandardError $err
        $code = $p.ExitCode
        if ($detail -or -not $Quiet) {
            foreach ($file in @($out, $err)) {
                $lines = @(Get-Content -LiteralPath $file -ErrorAction SilentlyContinue | Where-Object { $_ -and $_.Trim() })
                # All but the hundreds of steps of a spinner or a progress bar.
                if ($detail) { $lines = @($lines -notmatch '^\W*$|\d\s*[KMG]?B\s*/\s*\d|\d\s*%[\s=\]]*$') } else { $lines = @($lines | Select-Object -Last 12) }
                foreach ($line in $lines) { Write-Log "  $line" 'dim' }
            }
        }
        if ($detail) { Write-Log ('  exit code {0} after {1} s' -f $code, [Math]::Round($watch.Elapsed.TotalSeconds, 1)) 'dim' }
        $text = (Get-Content -LiteralPath $out -Raw -ErrorAction SilentlyContinue) + "`n" +
                (Get-Content -LiteralPath $err -Raw -ErrorAction SilentlyContinue)
        Set-AttemptResult $code $text
        return [pscustomobject]@{
            ExitCode = $code
            Success  = ($SuccessCodes -contains $code)
            Output   = $text
        }
    } finally {
        Remove-Item $out, $err -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-CheckedCli {
    param([string] $FilePath, [string] $Arguments, [int[]] $SuccessCodes = @(0), [switch] $Quiet)
    $result = Invoke-Cli @PSBoundParameters
    if (-not $result.Success) { throw "$FilePath failed (exit $($result.ExitCode))" }
    $result
}

function ConvertTo-Hashtable {
    # PS 5.1 has no -AsHashtable on ConvertFrom-Json.
    # NOTE: -is [psobject] is true for strings and numbers too, so the object
    # test has to be an exact type-name match or every string in the catalog
    # gets turned into a hashtable of its properties.
    param($InputObject)
    if ($null -eq $InputObject) { return $null }

    if ($InputObject.GetType().FullName -eq 'System.Management.Automation.PSCustomObject') {
        $ht = @{}
        foreach ($prop in $InputObject.PSObject.Properties) {
            $ht[$prop.Name] = ConvertTo-Hashtable $prop.Value
        }
        return $ht
    }

    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        # the leading comma stops a one-element list collapsing into a scalar
        return , @($InputObject | ForEach-Object { ConvertTo-Hashtable $_ })
    }

    $InputObject
}

function Get-ItemProp {
    <#  Safe property read off a hashtable-backed catalog item. #>
    param($Item, [string] $Name, $Default = $null)
    if ($Item -is [hashtable] -and $Item.ContainsKey($Name) -and $null -ne $Item[$Name]) { return $Item[$Name] }
    return $Default
}

function Resolve-LocalFile {
    <#  -> the path, when it is rooted on a local fixed drive and nothing on the
        way is a link: a link can lead to a share, and merely opening one hands
        over the user's credentials. Looked at one level at a time, so that a
        link is seen before anything behind it is touched. #>
    param([string] $Path)
    try {
        if ($Path.Length -gt 1024) { return }
        $text = $Path.Replace('/', '\')
        # No UNC, \\?\, \\.\, relative path or alternate stream gets past this.
        if ($text -notmatch '^[A-Za-z]:\\' -or $text.IndexOf(':', 2) -ge 0) { return }
        $parts = @($text.Substring(3).Split('\') | Where-Object { $_ })
        if (-not $parts.Count) { return }
        foreach ($part in $parts) {
            # "..", and names Windows would silently turn into something else.
            if ($part -match '[. ]$' -or $part -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])\s*(\.|$)') { return }
        }
        # A mapped drive answers Network here without being contacted.
        if ([IO.DriveInfo]::new($text.Substring(0, 3)).DriveType -ne 'Fixed') { return }
        $current = $text.Substring(0, 2)
        foreach ($part in $parts) {
            $current = "$current\$part"
            if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) { return }
        }
        $current
    } catch { }
}
