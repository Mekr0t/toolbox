# =============================================================================
#  Toolbox :: what can be gone back to (data of the Backups page)
# =============================================================================
# The states Toolbox recorded, the restore points of Windows and what the two
# export scripts saved into the user profile. The profile is writable for every
# program of the user while this window is elevated, so names, links and JSON
# found there are data from a stranger: a name must match exactly, no link is
# followed and nothing read here ever becomes part of a command.
#
# Restore points and saved files can take seconds. Get-RestorePointList and
# Get-SavedFileList run in a background runspace that has $BackupQueryFunctions.
# What changes something answers @{ Ok; Error }, Error being an English sentence.

$BackupQueryFunctions = 'Get-ItemProp', 'Get-AppWingetId', 'Get-ShownText', 'Resolve-LocalFile', 'Get-SavedFileInfo',
    'Measure-SavedFolder', 'Read-WingetList', 'Get-SavedFileList', 'Get-RestorePointList',
    'Get-ShellApi', 'Get-RecycleProblem', 'Invoke-RecycleDelete', 'Remove-SavedFile'   # these also need $Toolbox

# Get-RestorePreview takes about half a second for every tweak of the catalog, so
# a page full of runs needs a runspace too: these functions and $Toolbox.
$PreviewQueryFunctions = 'ConvertTo-Hashtable', 'Get-ItemProp', 'Write-Log', 'ConvertTo-ExitCode', 'Set-AttemptResult', 'Invoke-Cli', 'Invoke-CheckedCli',
    'Test-OperationId', 'Get-OperationPath', 'Read-Operation', 'Get-OperationList', 'Get-ToolboxMutexName', 'Get-OperationStatus',
    'Get-TweakBackupPath', 'Read-BackupText', 'ConvertTo-RegData', 'Get-RegComparable', 'Get-RegSnapshot',
    'Get-ServiceDelayed', 'Get-ServiceState', 'Get-TaskParams', 'Get-TaskState', 'Get-PowerPlanState', 'Get-HibernationState',
    'Get-CaptureState', 'Get-EntryState', 'Get-PreviewEntryState', 'Test-RegistryEntry', 'Get-TweakState',
    'Test-StateEqual', 'Get-EntryVerdict', 'Get-BackupVerdict', 'Get-CurrentSid', 'Test-OtherUserAction', 'Test-PayloadPath',
    'Assert-RevertRecord', 'Test-StoreOnlyApp', 'Test-ActionRestorable', 'Test-ActionRetryable', 'Get-RetryActions',
    'Get-PlanAppIndex', 'Test-PlanAppPresent', 'Test-InstalledUnknown', 'Get-TweakPreview', 'Get-AppPreviewState', 'Get-RestorePreview', 'Get-HistorySummary',
    'Get-OperationStart', 'Get-TweakBackupList'

function Get-ShownText {
    # Without control and direction characters, which could disguise a name.
    param([string] $Text, [int] $Max = 128)
    $clean = ($Text -replace '[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]', ' ').Trim()
    if ($clean.Length -gt $Max) { $clean.Substring(0, $Max) + '...' } else { $clean }
}

# --- tweaks ------------------------------------------------------------------

function Get-OperationStart {
    # -> the local time, or nothing.
    param([hashtable] $Operation)
    $culture = [Globalization.CultureInfo]::InvariantCulture
    try {
        if ($Operation.started) { [DateTime]::Parse($Operation.started, $culture, 'RoundtripKind').ToLocalTime() }
        else { [DateTime]::ParseExact(([string]$Operation.id).Substring(0, 15), 'yyyyMMdd-HHmmss', $culture) }
    } catch { }
}

function Get-TweakBackupList {
    <#  -> @{ Id; Title; Kind; Started; Tweaks; State }, newest first. Kind is
        'run' or 'restore', State 'restorable', 'restored', 'none' or
        'unreadable'. Judged from the record alone; Get-RestorePreview compares
        it with the PC. #>
    param([object[]] $Operations = @(Get-OperationList))
    foreach ($op in $Operations) {
        $entry = @{ Id = [string]$op.id; Title = ''; Kind = ''; Started = Get-OperationStart $op; Tweaks = 0; State = 'unreadable' }
        if (-not $op.unreadable) {
            $tweaks = @($op.actions | Where-Object { $_.kind -in 'tweak', 'untweak', 'revert' })
            if (-not $tweaks.Count) { continue }
            $entry.Title = [string]$op.title
            $entry.Kind = [string]$op.kind
            $entry.Tweaks = $tweaks.Count
            $entry.State = if (@($tweaks | Where-Object { Test-ActionRestorable $_ }).Count) { 'restorable' }
                           elseif (@($tweaks | Where-Object { $_.restored }).Count) { 'restored' }
                           else { 'none' }
        }
        $entry
    }
}

function Remove-HistoryEntry {
    <#  Deletes one record for good. The backups behind "Undo" stay. A restore
        that points to it simply no longer finds it, see Set-RestoredFlags.
        With -OlderThan only if Test-RecordOld still agrees: another Toolbox may
        have used the record since. #>
    param([string] $Id, $OlderThan)
    if (-not (Test-OperationId $Id)) { return @{ Ok = $false; Error = 'This is not a history entry' } }
    if ($Toolbox.DryRun) { return @{ Ok = $false; Error = 'A dry run changes nothing' } }
    $mutex = $null
    $held = $false
    try {
        # While we have the lock nothing runs, in this window or another one.
        try { $mutex = New-ToolboxMutex; $held = Enter-ToolboxMutex $mutex } catch { }
        if (-not $held) { return @{ Ok = $false; Error = 'Another Toolbox operation is running' } }
        $file = Get-OperationPath $Id
        if (-not [IO.File]::Exists($file)) { return @{ Ok = $true; Error = '' } }
        foreach ($path in $Toolbox.DataDir, $Toolbox.HistoryDir, $file) {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
                return @{ Ok = $false; Error = 'The history is behind a link' }
            }
        }
        if ($OlderThan -and -not (Test-RecordOld (Read-Operation $Id) $OlderThan)) { return @{ Ok = $false; Error = '' } }
        [IO.File]::Delete($file)
        @{ Ok = $true; Error = '' }
    } catch { @{ Ok = $false; Error = [string]$_.Exception.GetBaseException().Message } }
    finally {
        if ($held) { $mutex.ReleaseMutex() }
        if ($mutex) { $mutex.Dispose() }
    }
}

# What Remove-OldHistory needs in a runspace, besides $Toolbox.
$KeepQueryFunctions = 'ConvertTo-Hashtable', 'Get-ItemProp', 'Test-OperationId', 'Get-OperationPath', 'Read-Operation', 'Get-OperationStart',
    'Test-StoreOnlyApp', 'Test-ActionRestorable', 'Get-ToolboxMutexName', 'New-ToolboxMutex', 'Enter-ToolboxMutex', 'Test-RecordOld',
    'Remove-HistoryEntry', 'Remove-OldHistory'

function Test-RecordOld {
    # Older than the limit, and without a tweak that can still be put back.
    param([hashtable] $Operation, [DateTime] $Limit)
    $start = Get-OperationStart $Operation
    if (-not $start -or $start -ge $Limit) { return $false }
    -not @($Operation.actions | Where-Object { $_.kind -notin 'install', 'uninstall', 'update', 'script' -and (Test-ActionRestorable $_) }).Count
}

function Remove-OldHistory {
    <#  Deletes the records older than -Days, except those Test-RecordOld keeps and
        those that cannot be read. The lock is taken for each one alone, so that a
        run that begins meanwhile is not refused; it sets $State.Stop first.
        -> @{ Removed; Error } #>
    param([int] $Days, [hashtable] $State)
    $limit = [DateTime]::Now.AddDays(-$Days)
    $result = @{ Removed = 0; Error = '' }
    if (-not [IO.Directory]::Exists($Toolbox.HistoryDir)) { return $result }
    foreach ($file in [IO.Directory]::GetFiles($Toolbox.HistoryDir, '*.json')) {
        if ($State.Stop) { break }
        # The id starts with the local day, which spares reading the newer ones.
        $id = [IO.Path]::GetFileNameWithoutExtension($file)
        if (-not (Test-OperationId $id) -or $id.Substring(0, 8) -gt $limit.ToString('yyyyMMdd')) { continue }
        try { $old = Test-RecordOld (Read-Operation $id) $limit } catch { continue }
        if (-not $old) { continue }
        $done = Remove-HistoryEntry $id -OlderThan $limit
        if ($done.Ok) { $result.Removed++ } elseif ($done.Error) {
            $result.Error = $done.Error
            if ($done.Error -eq 'Another Toolbox operation is running') { break }   # the rest next time
        }
    }
    $result
}

# --- restore points of Windows -----------------------------------------------

function Get-RestorePointList {
    <#  -> @{ Items = @(@{ Sequence; Name; Created; Toolbox }); Error }, newest
        first. Error is '', 'off', 'denied' (not elevated) or a message. #>
    param([string] $Key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore',
          [string] $PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore')
    $list = @{ Items = @(); Error = '' }
    try {
        $list.Items = @(Get-ComputerRestorePoint -ErrorAction Stop | Where-Object { $_ } | ForEach-Object {
            $created = try { [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime) } catch { }
            @{ Sequence = [int]$_.SequenceNumber; Name = Get-ShownText $_.Description; Created = $created
               # As create-restore-point.ps1 names them.
               Toolbox = [string]$_.Description -cmatch '^Toolbox [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}\z' }
        } | Sort-Object { $_.Sequence } -Descending)
    } catch {
        $cause = $_.Exception.GetBaseException()
        $denied = $cause -is [UnauthorizedAccessException] -or $cause.HResult -eq -2147024891 -or
            ($cause -is [Management.ManagementException] -and $cause.ErrorCode -eq 'AccessDenied')
        if ($denied) { $list.Error = 'denied'; return $list }
        $list.Error = Get-ShownText $cause.Message 300
    }
    if ($list.Items.Count) { return $list }
    # Windows says nothing about it when asked for the points.
    $off = (Get-ItemProperty -LiteralPath $PolicyKey -ErrorAction SilentlyContinue).DisableSR -eq 1 -or
           (Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue).RPSessionInterval -eq 0
    if ($off) { $list.Error = 'off' }
    $list
}

function Open-SystemRestore {
    try {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\rstrui.exe') -ErrorAction Stop
        @{ Ok = $true; Error = '' }
    } catch { @{ Ok = $false; Error = [string]$_.Exception.GetBaseException().Message } }
}

# --- saved files -------------------------------------------------------------

function Get-SavedFileInfo {
    <#  -> @{ Kind; Path; Name; Computer; Created } when the path is one that an
        export script would write directly in -Folder, and no link; else nothing. #>
    param([string] $Path, [string] $Folder)
    $name = [IO.Path]::GetFileName($Path)
    # The computer name without anything a file name cannot have or that does not show.
    $pattern = '^(?<kind>Drivers|winget)-(?<pc>[^\s\p{C}\\/:*?"<>|]{1,63})-(?<date>[0-9]{4}-[0-9]{2}-[0-9]{2})(?<json>\.json)?\z'
    if ($name -cnotmatch $pattern) { return }
    $found = $Matches
    if (($found.kind -ceq 'winget') -ne [bool]$found.json) { return }
    $created = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($found.date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$created)) { return }
    $root = Resolve-LocalFile $Folder
    $full = Resolve-LocalFile $Path
    if (-not $root -or -not $full -or $full -ne "$root\$name") { return }
    if ([IO.Directory]::Exists($full) -eq [bool]$found.json) { return }
    @{ Kind = $(if ($found.json) { 'apps' } else { 'drivers' }); Path = $full; Name = $name
       Computer = $found.pc; Created = $created }
}

function Measure-SavedFolder {
    <#  -> @{ Packages; Bytes }, Bytes being $null when it could not all be
        counted. By hand: .NET would walk into links. #>
    param([string] $Path, [int] $MaxEntries = 200000, [int] $MaxSeconds = 60)
    $size = @{ Packages = 0; Bytes = [long]0 }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $queue = New-Object Collections.Queue
    $queue.Enqueue($Path)
    $seen = 0
    $complete = $true
    while ($queue.Count) {
        $folder = $queue.Dequeue()
        try {
            foreach ($entry in [IO.DirectoryInfo]::new($folder).EnumerateFileSystemInfos()) {
                if (++$seen -gt $MaxEntries -or $watch.Elapsed.TotalSeconds -gt $MaxSeconds) { $size.Bytes = $null; return $size }
                if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($entry -is [IO.DirectoryInfo]) {
                    if ($folder -ceq $Path) { $size.Packages++ }
                    $queue.Enqueue($entry.FullName)
                } else { $size.Bytes += $entry.Length }
            }
        } catch { $complete = $false }
    }
    if (-not $complete) { $size.Bytes = $null }
    $size
}

function Read-WingetList {
    # -> the package ids of a "winget export" file. Throws on anything else.
    param([string] $Path)
    $stream = [IO.File]::Open($Path, 'Open', 'Read', 'Read')
    try {
        # From the open file: it cannot grow behind the check.
        if ($stream.Length -gt 2MB) { throw 'larger than 2 MB' }
        $bytes = [byte[]]::new($stream.Length)
        $read = 0
        while ($read -lt $bytes.Length -and ($n = $stream.Read($bytes, $read, $bytes.Length - $read))) { $read += $n }
    } finally { $stream.Dispose() }
    $data = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($bytes, 0, $read).TrimStart([char]0xFEFF))
    if ($data -isnot [Management.Automation.PSCustomObject] -or $data.Sources -isnot [Array]) { throw 'not a winget list' }
    $seen = @{}
    foreach ($source in $data.Sources) {
        foreach ($package in @($source.Packages)) {
            $id = $package.PackageIdentifier
            if ($id -isnot [string] -or $id -notmatch '^[^\s\p{C}\\/:*?"<>|]{1,128}\z' -or $seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            $id
        }
    }
}

function Get-SavedFileList {
    <#  What the export scripts saved, newest first, at most 200:
        @{ Kind = 'drivers'|'apps'; Path; Name; Computer; Created; State = 'ok'|
        'unreadable'; Packages; Bytes; Known; Ids }. Known counts the packages
        the catalog (-Apps) has; Bytes is $null when it could not be counted. #>
    param([object[]] $Apps, [string] $Folder = $env:USERPROFILE)
    $root = Resolve-LocalFile $Folder
    if (-not $root) { return }
    $catalog = @{}
    foreach ($app in $Apps) { if ($app) { $catalog[(Get-AppWingetId $app)] = $true } }
    $catalog.Remove('')
    $files = try {
        foreach ($mask in 'Drivers-*', 'winget-*') {
            [IO.Directory]::EnumerateFileSystemEntries($root, $mask) | ForEach-Object { Get-SavedFileInfo $_ $root } |
                Where-Object { $_ } | Select-Object -First 200
        }
    } catch { }
    foreach ($file in @($files | Where-Object { $_ } | Sort-Object { $_.Created }, { $_.Name } -Descending | Select-Object -First 200)) {
        $file.State = 'ok'; $file.Packages = 0; $file.Bytes = $null; $file.Known = 0; $file.Ids = @()
        try {
            if ($file.Kind -eq 'drivers') {
                $size = Measure-SavedFolder $file.Path
                $file.Packages = $size.Packages
                $file.Bytes = $size.Bytes
            } else {
                $file.Bytes = [IO.FileInfo]::new($file.Path).Length
                $file.Ids = @(Read-WingetList $file.Path)
                $file.Packages = $file.Ids.Count
                $file.Known = @($file.Ids | Where-Object { $catalog.ContainsKey($_) }).Count
            }
        } catch { $file.State = 'unreadable' }
        $file
    }
}

function Get-AppListSteps {
    <#  -File is an entry of Get-SavedFileList. -> @{ Steps; Installed; Unknown }:
        install steps with the catalog's own entries, how many of its apps are
        on the PC already, and the ids the catalog does not have. With
        -Reinstall those on the PC are installed again. #>
    param([hashtable] $File, [object[]] $Apps, [switch] $Reinstall)
    $byId = @{}
    foreach ($app in $Apps) {
        $id = if ($app) { Get-AppWingetId $app }
        if ($id -and -not $byId.ContainsKey($id)) { $byId[$id] = $app }
    }
    $result = @{ Steps = @(); Installed = 0; Unknown = @() }
    foreach ($id in $File.Ids) {
        $app = $byId[[string]$id]
        if (-not $app) { $result.Unknown += [string]$id }
        elseif (Test-PlanAppPresent $app) {
            if ($Reinstall) { $result.Steps += @{ Kind = 'install'; Item = $app; Reinstall = $true } } else { $result.Installed++ }
        } else { $result.Steps += @{ Kind = 'install'; Item = $app } }
    }
    $result
}

function Get-ShellApi {
    # Emitted in memory like Get-IconApi: Add-Type would compile through TEMP.
    $module = [AppDomain]::CurrentDomain.DefineDynamicAssembly(
        [Reflection.AssemblyName]::new('ToolboxShell'), [Reflection.Emit.AssemblyBuilderAccess]::Run).DefineDynamicModule('ToolboxShell')
    $type = $module.DefineType('ToolboxShell', 'Public, Class')
    $calls = @(
        , @('SHFileOperationW', 'shell32.dll', [int], [Type[]]@([IntPtr]))
        , @('GetVolumeNameForVolumeMountPointW', 'kernel32.dll', [bool], [Type[]]@([string], [Text.StringBuilder], [uint32]))
    )
    foreach ($call in $calls) {
        $method = $type.DefinePInvokeMethod($call[0], $call[1], 'Public, Static, PinvokeImpl',
            [Reflection.CallingConventions]::Standard, $call[2], $call[3],
            [Runtime.InteropServices.CallingConvention]::Winapi, [Runtime.InteropServices.CharSet]::Unicode)
        $method.SetImplementationFlags('PreserveSig')
    }
    $type.CreateType()
}

function Get-RecycleProblem {
    <#  -> why the Recycle Bin would not take this many bytes, or nothing. Asked
        no questions, Windows deletes such a thing for good without a word. #>
    param([string] $Path, $Bytes,
          [string] $Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\BitBucket',
          [string[]] $PolicyKeys = @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Policies\Explorer',
                                     'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'))
    # Also what has too long a path for the bin.
    if ($null -eq $Bytes) { return 'Its size could not be read, so it is not certain that the Recycle Bin takes it' }
    $drive = $Path.Substring(0, 3)
    $limit = $null
    foreach ($policy in $PolicyKeys) {
        $set = Get-ItemProperty -LiteralPath $policy -ErrorAction SilentlyContinue
        if ($set.NoRecycleFiles) { return 'The Recycle Bin is switched off' }
        # In percent of the drive.
        if ($null -ne $set.RecycleBinSize) { $limit = [IO.DriveInfo]::new($drive).TotalSize / 100 * $set.RecycleBinSize }
    }
    $name = [Text.StringBuilder]::new(64)
    if (-not (Get-ShellApi)::GetVolumeNameForVolumeMountPointW($drive, $name, 64) -or $name.ToString() -notmatch '\{[0-9a-fA-F-]{36}\}') {
        return 'The Recycle Bin of this drive could not be checked'
    }
    $volume = Get-ItemProperty -LiteralPath "$Key\Volume\$($Matches[0])" -ErrorAction SilentlyContinue
    if ($volume.NukeOnDelete) { return 'The Recycle Bin is switched off' }
    # Nothing is saved until the bin is used or set. Its default is 5 % or more.
    $own = if ($null -ne $volume.MaxCapacity) { [long]$volume.MaxCapacity * 1MB } else { [IO.DriveInfo]::new($drive).TotalSize / 100 }
    if ($null -eq $limit -or $own -lt $limit) { $limit = $own }
    if ($Bytes -ge $limit) { 'It is too big for the Recycle Bin' }
}

function Invoke-RecycleDelete {
    <#  SHFileOperation without any window, not even for errors (which the
        methods of Microsoft.VisualBasic cannot do). -> @{ Code; Aborted } #>
    param([string] $Path)
    $marshal = [Runtime.InteropServices.Marshal]
    # SHFILEOPSTRUCT: from, flags, aborted, size. Packed to 1 byte only on x86.
    $at = if ([IntPtr]::Size -eq 8) { 16, 32, 36, 56 } else { 8, 16, 18, 30 }
    $data = $from = [IntPtr]::Zero
    try {
        $from = $marshal::StringToHGlobalUni($Path + [char]0)   # a list, ended by an empty entry
        $data = $marshal::AllocHGlobal($at[3])
        $marshal::Copy([byte[]]::new($at[3]), 0, $data, $at[3])
        $marshal::WriteInt32($data, [IntPtr]::Size, 3)          # FO_DELETE
        $marshal::WriteIntPtr($data, $at[0], $from)
        # ALLOWUNDO (the bin), NOCONFIRMATION, NOERRORUI, SILENT
        $marshal::WriteInt16($data, $at[1], [int16](0x40 -bor 0x10 -bor 0x400 -bor 0x4))
        $code = (Get-ShellApi)::SHFileOperationW($data)
        @{ Code = $code; Aborted = $marshal::ReadInt32($data, $at[2]) -ne 0 }
    } finally {
        $marshal::FreeHGlobal($data)
        $marshal::FreeHGlobal($from)
    }
}

function Remove-SavedFile {
    # To the Recycle Bin, or not at all. A big folder takes a while to count.
    param([string] $Path, [string] $Folder = $env:USERPROFILE)
    if ($Toolbox.DryRun) { return @{ Ok = $false; Error = 'A dry run changes nothing' } }
    try {
        $file = Get-SavedFileInfo $Path $Folder
        if (-not $file) { return @{ Ok = $false; Error = 'This is not a file that Toolbox saved' } }
        $bytes = if ($file.Kind -eq 'drivers') { (Measure-SavedFolder $file.Path).Bytes } else { [IO.FileInfo]::new($file.Path).Length }
        $problem = Get-RecycleProblem $file.Path $bytes
        if ($problem) { return @{ Ok = $false; Error = $problem } }
        $done = Invoke-RecycleDelete $file.Path
        if ($done.Code -eq 32) { return @{ Ok = $false; Error = 'Another program is using it' } }
        if ($done.Code -or $done.Aborted -or [IO.File]::Exists($file.Path) -or [IO.Directory]::Exists($file.Path)) {
            return @{ Ok = $false; Error = "Windows did not delete it (code $($done.Code))" }
        }
        @{ Ok = $true; Error = '' }
    } catch { @{ Ok = $false; Error = [string]$_.Exception.GetBaseException().Message } }
}

function Open-SavedFolder {
    # A driver folder itself, or the profile folder with the list selected.
    param([string] $Path, [string] $Folder = $env:USERPROFILE)
    try {
        $file = Get-SavedFileInfo $Path $Folder
        if (-not $file) { return @{ Ok = $false; Error = 'This is not a file that Toolbox saved' } }
        # A checked path has no quote in it.
        $target = if ($file.Kind -eq 'drivers') { '"{0}"' -f $file.Path } else { '/select,"{0}"' -f $file.Path }
        Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList $target -ErrorAction Stop
        @{ Ok = $true; Error = '' }
    } catch { @{ Ok = $false; Error = [string]$_.Exception.GetBaseException().Message } }
}
