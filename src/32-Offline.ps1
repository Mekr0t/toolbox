# =============================================================================
#  Toolbox :: saved copy of this release
# =============================================================================
# <data folder>\offline\toolbox.ps1       this script, to start without internet
# <data folder>\offline\<key>\...         manifest.json, payloads\ and saved.json
#
# The key comes from the hash of the script, so every build has a folder of its
# own and an update never mixes two releases. A saved file is only ever used
# when it matches the hashes inside the running script: who can write to the
# folder does not matter for that. The folder is locked to administrators all
# the same, because people start the saved toolbox.ps1 themselves.

function Get-OfflinePath {
    <#  Where a file of this release is saved. Nothing below the data folder may
        be a link; what does not exist yet is fine. #>
    param([string] $Path)
    $parts = if ($Path -ceq 'toolbox.ps1') { , $Path } else { @($Toolbox.SelfHash.Substring(0, 16)) + $Path.Split('/') }
    $current = Join-Path $Toolbox.DataDir 'offline'
    foreach ($part in @('') + $parts) {
        if ($part) { $current = Join-Path $current $part }
        if (-not [IO.File]::Exists($current) -and -not [IO.Directory]::Exists($current)) { continue }
        if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) { throw "$current is a link or junction." }
    }
    $current
}

function Get-OfflineText {
    # -> the saved text when it is there and is exactly what this build expects.
    param([string] $Path)
    if (-not $Toolbox.SelfHash) { return }
    try {
        $text = Remove-Bom ([IO.File]::ReadAllText((Get-OfflinePath $Path)))
        Assert-ContentHash -Path $Path -Text $text
        $text
    } catch { }
}

function Get-OfflineDate {
    # When the copy was saved. Only shown, never trusted for anything.
    try {
        $saved = ConvertFrom-Json ([IO.File]::ReadAllText((Get-OfflinePath 'saved.json')))
        [DateTime]::Parse($saved.saved, [Globalization.CultureInfo]::InvariantCulture, 'RoundtripKind').ToLocalTime()
    } catch { try { [IO.File]::GetLastWriteTime((Get-OfflinePath 'manifest.json')) } catch { } }
}

function Protect-OfflineFolder {
    <#  One folder of the copy, locked like the rest of the data folder. One that
        was there before anybody locked it may belong to a normal user: it is
        renamed, never used and never deleted. #>
    param([string] $Path)
    if ([IO.Directory]::Exists($Path)) {
        Assert-NotReparsePoint $Path
        if (-not (Test-FolderProtected $Path)) {
            [IO.Directory]::Move($Path, ('{0}.untrusted-{1}' -f $Path, [guid]::NewGuid().ToString('N').Substring(0, 8)))
        }
    }
    [void][IO.Directory]::CreateDirectory($Path)
    Assert-NotReparsePoint $Path
    Set-FolderAcl $Path (New-ToolboxAcl)
}

function Save-OfflineCopy {
    <#  Saves this release: what is missing or damaged is fetched and checked,
        the script itself last, then the mark that the copy is complete, and only
        then the copies of other releases go. -> $true when it wrote anything. #>
    $root = Join-Path $Toolbox.DataDir 'offline'
    $key = $Toolbox.SelfHash.Substring(0, 16)
    $own = Join-Path $root $key
    # Two windows must not save, or remove, at the same time.
    $gate = New-Object Threading.Mutex($false, "$(Get-ToolboxMutexName)-copy")
    if (-not (Enter-ToolboxMutex $gate)) { $gate.Dispose(); throw 'another window is saving it' }
    try {
        foreach ($folder in $root, $own, (Join-Path $own 'payloads')) { Protect-OfflineFolder $folder }
        $mark = Get-OfflinePath 'saved.json'
        $wrote = $false
        foreach ($name in @($Toolbox.Files.Keys | Sort-Object) + 'toolbox.ps1') {
            $file = Get-OfflinePath $name
            if (-not (Get-OfflineText $name)) {
                $text = Get-RemoteText $name -WebOnly
                if (-not $wrote) { [IO.File]::Delete($mark) }
                Write-AtomicFile -Path $file -Text $text
                $wrote = $true
            }
            # A new file belongs to the account that made it, not to Administrators.
            Reset-FileAcl $file
        }
        if (-not [IO.File]::Exists($mark)) {
            Write-AtomicFile -Path $mark -Text (ConvertTo-Json ([ordered]@{
                release = $Toolbox.ReleaseId; version = $Toolbox.Version; saved = [DateTime]::UtcNow.ToString('o') }))
            Reset-FileAcl $mark
            $wrote = $true
        }
        foreach ($other in [IO.Directory]::GetDirectories($root)) {
            # A link among them is removed itself, never followed.
            if ((Split-Path -Leaf $other) -cmatch '\A[0-9a-f]{16}\z' -and (Split-Path -Leaf $other) -cne $key) { [IO.Directory]::Delete($other, $true) }
        }
        # Of a run that was killed while it wrote.
        foreach ($left in [IO.Directory]::GetFiles($root, 'toolbox.ps1.*.tmp')) { [IO.File]::Delete($left) }
        $wrote
    } finally { $gate.ReleaseMutex(); $gate.Dispose() }
}

function Test-CatalogMismatch {
    # An error text that is about wrong content, not about the connection.
    param([string] $Message)
    $Message -match 'does not match this Toolbox build|is not part of this Toolbox build'
}
