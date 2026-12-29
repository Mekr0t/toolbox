# =============================================================================
#  Toolbox :: icons of installed programs
# =============================================================================
# For the apps the catalog may not ship a logo of, the icon of the program on
# this PC is shown. Nothing is downloaded or saved. Where it lies was written by
# somebody else (HKCU needs no elevation, and this window is elevated), so only
# files on a local disk are read, as data, and nothing in them is ever run.

$MaxIconPath = 1024   # characters; whatever is longer is not looked at

function Resolve-LocalFile {
    <#  -> the path, when it is rooted on a local fixed drive and nothing on the
        way is a link: a link can lead to a share, and merely opening one hands
        over the user's credentials. Looked at one level at a time, so that a
        link is seen before anything behind it is touched. #>
    param([string] $Path)
    try {
        if ($Path.Length -gt $MaxIconPath) { return }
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

function Get-IconLocation {
    <#  A DisplayIcon value ("C:\x.exe",0 or C:\x.dll,-101 or a plain path,
        variables allowed) -> @{ Path; Index } of a file that may be read. #>
    param([string] $Raw)
    try {
        # The value may have any length, and a variable in it may add 32 KB.
        if ($Raw.Length -gt $MaxIconPath) { return }
        $path = [Environment]::ExpandEnvironmentVariables($Raw).Trim()
        if ($path.Length -gt $MaxIconPath) { return }
        $index = 0
        # Cut at the last comma: one pattern for all of it backtracks for seconds.
        $comma = $path.LastIndexOf(',')
        if ($comma -ge 0) {
            $number = $path.Substring($comma + 1).Trim()
            if ($number -match '^-?\d{1,6}$') {
                $index = [int]$number
                $path = $path.Substring(0, $comma).TrimEnd()
            }
        }
        if ($path -match '^"([^"]+)"$') { $path = $Matches[1] }
        elseif ($path.Contains('"')) { return }
        if ($path -notmatch '\.(ico|exe|dll)$') { return }
        $path = Resolve-LocalFile $path
        if (-not $path -or -not [IO.File]::Exists($path)) { return }
        if ($path -match '\.ico$') {
            if ([IO.FileInfo]::new($path).Length -gt 1MB) { return }
            $index = 0
        }
        @{ Path = $path; Index = $index }
    } catch { }
}

$IconApi = @{}

function Get-IconApi {
    # Emitted in memory: Add-Type would compile through files in TEMP and takes
    # several times as long.
    if (-not $IconApi.Type) {
        $module = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
            [Reflection.AssemblyName]::new('ToolboxIcons'), [Reflection.Emit.AssemblyBuilderAccess]::Run).DefineDynamicModule('ToolboxIcons')
        $type = $module.DefineType('ToolboxIcons', 'Public, Class')
        $calls = @(
            , @('PrivateExtractIconsW', [uint32], [Type[]]@([string], [int], [int], [int], [IntPtr[]], [uint32[]], [uint32], [uint32]))
            , @('DestroyIcon', [bool], [Type[]]@([IntPtr]))
        )
        foreach ($call in $calls) {
            $method = $type.DefinePInvokeMethod($call[0], 'user32.dll', 'Public, Static, PinvokeImpl',
                [Reflection.CallingConventions]::Standard, $call[1], $call[2],
                [Runtime.InteropServices.CallingConvention]::Winapi, [Runtime.InteropServices.CharSet]::Unicode)
            $method.SetImplementationFlags('PreserveSig')
        }
        $IconApi.Type = $type.CreateType()
    }
    $IconApi.Type
}

function Get-FileIcon {
    # PrivateExtractIcons reads the file as data: no code of it is loaded.
    param([string] $Path, [int] $Index)
    $api = Get-IconApi
    $handles = [IntPtr[]]::new(1)
    [void]$api::PrivateExtractIconsW($Path, $Index, 48, 48, $handles, [uint32[]]::new(1), 1, 0)
    if ($handles[0] -eq [IntPtr]::Zero) { return }
    try {
        $image = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($handles[0],
            [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
        $image.Freeze()
        $image
    } finally { [void]$api::DestroyIcon($handles[0]) }
}

function Get-AppxLogo {
    <#  The logo AppxManifest.xml names, from inside the package folder. The
        file it names rarely exists as such: it comes in sizes, of which the
        smallest of 48 px or more is taken. #>
    param([string] $Folder)
    $folder = Resolve-LocalFile $Folder
    if (-not $folder) { return }
    $manifest = Resolve-LocalFile "$folder\AppxManifest.xml"
    if (-not $manifest -or [IO.FileInfo]::new($manifest).Length -gt 1MB) { return }

    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = 'Prohibit'
    $settings.XmlResolver = $null
    $xml = [Xml.XmlDocument]::new()
    $xml.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create($manifest, $settings)
    try { $xml.Load($reader) } finally { $reader.Dispose() }

    foreach ($query in '//*[local-name()="VisualElements"]/@Square44x44Logo',
                       '/*/*[local-name()="Properties"]/*[local-name()="Logo"]') {
        $node = $xml.SelectSingleNode($query)
        if (-not $node) { continue }
        $logo = $node.get_InnerText().Trim()   # the adapter hides it on an attribute
        # Resolve-LocalFile refuses "..", a drive or a share in the middle.
        if ($logo.Length -gt $MaxIconPath -or $logo -notmatch '\.png$' -or [IO.Path]::IsPathRooted($logo)) { continue }
        $directory = Resolve-LocalFile (Split-Path "$folder\$logo")
        if (-not $directory) { continue }
        $stem = [IO.Path]::GetFileNameWithoutExtension($logo)
        $qualifier = '((targetsize|scale)-\d+|altform-unplated)'
        $pattern = '^' + [regex]::Escape($stem) + "(\.$qualifier(_$qualifier)*)?\.png`$"
        $ranked = foreach ($file in [IO.Directory]::GetFiles($directory, "$stem*.png") | Select-Object -First 100) {
            if ([IO.Path]::GetFileName($file) -notmatch $pattern) { continue }
            $file = Resolve-LocalFile $file
            if (-not $file) { continue }
            # Only the width is read here: decoding every size takes too long.
            $head = [byte[]]::new(20)
            $stream = [IO.File]::OpenRead($file)
            try { $read = $stream.Read($head, 0, 20) } finally { $stream.Dispose() }
            if ($read -lt 20) { continue }
            $width = 256 * $head[18] + $head[19]
            # Too small ranks behind big enough; at one size unplated wins.
            $rank = 2 * $(if ($width -ge 48) { $width - 48 } else { 1000 - $width }) + [int]($file -notmatch 'altform-unplated')
            [pscustomobject]@{ Rank = $rank; File = $file }
        }
        foreach ($entry in $ranked | Sort-Object Rank) {
            if ([IO.FileInfo]::new($entry.File).Length -gt 1MB) { continue }
            $image = ConvertTo-PngImage ([IO.File]::ReadAllBytes($entry.File))
            if ($image) { return $image }
        }
    }
}

function Get-LocalIconImage {
    <#  -> the icon from the first source that gives one, or nothing. Asked once
        per source, until Reset-FailedIcons. #>
    param([string] $Sources)
    if (-not $Ui.LocalIcons) { $Ui.LocalIcons = @{} }
    if ($Ui.LocalIcons.ContainsKey($Sources)) { return $Ui.LocalIcons[$Sources] }
    $image = $null
    foreach ($source in $Sources -split "`n") {
        try {
            if ($source.StartsWith('appx:')) { $image = Get-AppxLogo $source.Substring(5) }
            elseif ($source.StartsWith('file:')) {
                $location = Get-IconLocation $source.Substring(5)
                if ($location) { $image = Get-FileIcon $location.Path $location.Index }
            }
        } catch { $image = $null }   # the initials stay
        if ($image) { break }
    }
    $Ui.LocalIcons[$Sources] = $image
    $image
}

function Get-ItemIconImage {
    <#  The catalog's icon wins. Without one, the installed program's own,
        except for the preinstalled apps, which are there to be removed. Reading
        a program can take long, so what has not been read yet is only queued
        for Step-LocalIcons and the initials stand in until then. #>
    param([hashtable] $Item)
    $id = [string]$Item['id']
    $image = Get-IconImage $id
    if ($image) { return $image }
    $all = if ($Toolbox.Manifest) { Get-ItemProp $Toolbox.Manifest 'icons' $null }
    if ($all -is [hashtable] -and $all.ContainsKey($id)) { return }
    $source = [string]$Item['iconSource']
    if (-not $source -or (Test-Debloat $Item)) { return }
    if ($Ui.LocalIcons -and $Ui.LocalIcons.ContainsKey($source)) { return $Ui.LocalIcons[$source] }
    if (-not $Ui.IconQueue) { $Ui.IconQueue = [Collections.ArrayList]::new() }
    if (-not $Ui.IconQueue.Contains($source)) { [void]$Ui.IconQueue.Add($source) }
}

function Reset-FailedIcons {
    # After a scan: a program that was only half installed may have its icon now.
    if (-not $Ui.LocalIcons) { return }
    $failed = @($Ui.LocalIcons.Keys | Where-Object { -not $Ui.LocalIcons[$_] })
    foreach ($source in $failed) { $Ui.LocalIcons.Remove($source) }
    foreach ($row in $Rows['apps']) {
        if ($failed -contains $row.IconSource) { [void](Get-ItemIconImage $row.Cb.Tag) }   # queues it
    }
}

function Step-LocalIcons {
    # Called by the heartbeat: one program per tick, so the window stays awake.
    if (-not $Ui.IconQueue -or -not $Ui.IconQueue.Count) { return }
    $source = $Ui.IconQueue[0]
    $Ui.IconQueue.RemoveAt(0)
    if (-not (Get-LocalIconImage $source)) { return }
    foreach ($row in $Rows['apps']) {
        if ($row.IconSource -ceq $source) { Set-IconHost $row.Icon $row.Cb.Tag 28 }
    }
    if ($Ui.DetailId -and [string](Get-DetailApp)['iconSource'] -ceq $source) { Update-Detail }
}
