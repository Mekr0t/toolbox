# =============================================================================
#  Toolbox :: preflight  (run mode, elevation, apartment state, globals)
# =============================================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Toolbox = @{
    Name       = 'Toolbox'
    Version    = '{{VERSION}}'
    BuildDate  = '{{BUILD_DATE}}'
    BaseUrl    = '{{BASE_URL}}'.TrimEnd('/')
    DataDir    = (Join-Path $env:ProgramData 'Toolbox')
    Manifest   = $null
    WebError   = ''        # why the server did not answer last time, '' once it does
    Offline    = $null     # @{ Date } while files of the saved copy are in use, see 32-Offline
}

# Local development override:  $env:TOOLBOX_BASE = 'http://localhost:8080'
if ($env:TOOLBOX_BASE) { $Toolbox.BaseUrl = $env:TOOLBOX_BASE.TrimEnd('/') }

# Filled in by build.ps1. A release build reads only its own immutable folder on
# a web server; a folder base is already a copy of one release.
$Toolbox.ReleaseId = '{{RELEASE_ID}}'
$Toolbox.ContentBase = if ($Toolbox.ReleaseId -and $Toolbox.BaseUrl -match '^https?://') {
    '{0}/r/{1}' -f $Toolbox.BaseUrl, $Toolbox.ReleaseId
} else { $Toolbox.BaseUrl }

# What Get-RemoteText accepts from that location, see Get-TextHash.
$Toolbox.Files = @{
    #{{FILE_HASHES}}
}
$Toolbox.SelfHash = '{{SELF_HASH}}'

$Toolbox.BackupDir = Join-Path $Toolbox.DataDir 'backups'
$Toolbox.HistoryDir = Join-Path $Toolbox.DataDir 'history'
$Toolbox.LogFile   = Join-Path $Toolbox.DataDir ('toolbox-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))

# --- run mode ----------------------------------------------------------------
# iex cannot take parameters, so the one-liner is configured with environment
# variables instead:
#
#   $env:TOOLBOX_PRESET='dev'; irm https://host | iex     install a preset, no GUI
#   $env:TOOLBOX_APPS='vscode,git'; irm https://host | iex
#   $env:TOOLBOX_LIST='1'; irm https://host | iex         print every id and stop
#   $env:TOOLBOX_LIST='short'                             just the names, grouped
#   $env:TOOLBOX_DRYRUN='1'                               log actions, change nothing
#   $env:TOOLBOX_ACTION='uninstall'                       reverse instead of apply
#   $env:TOOLBOX_HISTORY='1'                              list recorded operations
#   $env:TOOLBOX_RESTORE='last'                           restore one (or an id)
#   $env:TOOLBOX_RESTORE_APPS='1'                         including its apps
#   $env:TOOLBOX_UPDATES='1'                              list apps with updates
#   $env:TOOLBOX_ACTION='update'                          update apps / a preset
#   $env:TOOLBOX_REINSTALL='1'                            do not skip installed apps
#   $env:TOOLBOX_RETRY='last'                             redo what failed (or an id)
#   $env:TOOLBOX_IMPORT='list.json'                       use your own list
#   $env:TOOLBOX_EXPORT='list.json'                       save the installed apps

$Toolbox.Preset   = $env:TOOLBOX_PRESET
$Toolbox.AppIds   = $env:TOOLBOX_APPS
$Toolbox.TweakIds = $env:TOOLBOX_TWEAKS
$Toolbox.ScriptIds= $env:TOOLBOX_SCRIPTS
$Toolbox.Action   = if ($env:TOOLBOX_ACTION) { $env:TOOLBOX_ACTION.ToLower() } else { 'install' }
$Toolbox.DryRun   = ($env:TOOLBOX_DRYRUN -eq '1')
$Toolbox.KeepOpen = ($env:TOOLBOX_KEEPOPEN -eq '1')
$Toolbox.Restore  = $env:TOOLBOX_RESTORE
$Toolbox.RestoreApps = ($env:TOOLBOX_RESTORE_APPS -eq '1')
$Toolbox.Reinstall = ($env:TOOLBOX_REINSTALL -eq '1')
$Toolbox.Retry    = $env:TOOLBOX_RETRY
$Toolbox.Import   = $env:TOOLBOX_IMPORT
$Toolbox.Export   = $env:TOOLBOX_EXPORT
$Toolbox.Updates  = ($env:TOOLBOX_UPDATES -eq '1')
$Toolbox.History  = ($env:TOOLBOX_HISTORY -eq '1')

# '1' or 'full' = ids, categories and install state; 'short' = names only.
$Toolbox.ListStyle = if ($env:TOOLBOX_LIST) { $env:TOOLBOX_LIST.ToLower() } else { '' }

function Get-RunMode {
    param([hashtable] $Config)
    if     ($Config.History) { 'history' }
    elseif ($Config.ListStyle -and $Config.ListStyle -ne '0') { 'list' }
    elseif ($Config.Updates) { 'updates' }
    elseif ($Config.Export)  { 'export' }
    elseif ($Config.Restore) { 'restore' }
    elseif ($Config.Retry)   { 'retry' }
    elseif ($Config.Preset -or $Config.AppIds -or $Config.TweakIds -or $Config.ScriptIds -or $Config.Import) { 'headless' }
    else   { 'gui' }
}
$Toolbox.Mode = Get-RunMode $Toolbox

function Get-ModeProblem {
    # -> why the variables cannot be used together, or nothing
    param([hashtable] $Config, [bool] $ActionSet)
    if ($Config.Action -notin 'install', 'uninstall', 'update') { return 'Invalid TOOLBOX_ACTION. Use install, uninstall or update.' }
    # These two have always ignored every other variable, and change nothing.
    if ($Config.Mode -in 'history', 'list') { return }

    if ($Config.Mode -in 'updates', 'export', 'restore', 'retry') {
        $names = [ordered]@{
            Preset = 'TOOLBOX_PRESET'; AppIds = 'TOOLBOX_APPS'; TweakIds = 'TOOLBOX_TWEAKS'; ScriptIds = 'TOOLBOX_SCRIPTS'
            Import = 'TOOLBOX_IMPORT'; Export = 'TOOLBOX_EXPORT'; Restore = 'TOOLBOX_RESTORE'; Retry = 'TOOLBOX_RETRY'
        }
        $others = @($names.Keys | Where-Object { $_ -ne $Config.Mode -and $Config[$_] } | ForEach-Object { $names[$_] })
        if ($ActionSet) { $others += 'TOOLBOX_ACTION' }
        if ($others) { return "TOOLBOX_$($Config.Mode.ToUpper()) cannot be combined with $($others -join ', ')." }
        return
    }
    if (@($Config.AppIds -split '[,;]' | Where-Object { $_.Trim() -eq 'all' }).Count -and $Config.Action -ne 'update') {
        return "TOOLBOX_APPS='all' is only valid with TOOLBOX_ACTION='update'."
    }
    if ($Config.Action -eq 'update' -and -not ($Config.Preset -or $Config.AppIds -or $Config.Import)) {
        return "TOOLBOX_ACTION='update' needs TOOLBOX_APPS, TOOLBOX_PRESET or TOOLBOX_IMPORT."
    }
    if ($Config.Action -eq 'update' -and ($Config.TweakIds -or $Config.ScriptIds)) {
        return "TOOLBOX_ACTION='update' cannot be combined with TOOLBOX_TWEAKS or TOOLBOX_SCRIPTS: only apps have updates."
    }
}

function Resolve-ToolboxPath {
    # Relative to the PowerShell location, which is not the process directory.
    param([string] $Path)
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
}

function Get-PathProblem {
    # A missing drive or a web address cannot be resolved to a file.
    param([hashtable] $Paths)
    foreach ($name in $Paths.Keys) {
        if (-not $Paths[$name]) { continue }
        try { [void](Resolve-ToolboxPath $Paths[$name]) }
        catch { return "$name is not a usable file path: $($_.Exception.GetBaseException().Message)" }
    }
}

function Test-ToolboxAdmin {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($identity)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-OneShotHost {
    # True when this host was started to run one command and quit
    # (powershell -Command / -File), false at an interactive prompt. Calling
    # exit in an interactive session would close the user's terminal.
    [Environment]::CommandLine -match '\s-(?:c|f|e|ec|Command|File|EncodedCommand)\b'
}

function Exit-Toolbox {
    param([int] $Code = 0)
    $global:LASTEXITCODE = $Code
    if (Test-OneShotHost) { exit $Code }
}

function ConvertTo-PSLiteral {
    <#  Text -> a single-quoted PowerShell string. Everything put into a command
        text goes through here: PowerShell also ends such a string at U+2018 to
        U+201B, so doubling the apostrophe alone is not enough. #>
    param([string] $Text)
    "'" + [Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text) + "'"
}

function ConvertTo-NativeArgument {
    <#  Text -> one quoted argument of a Windows command line. A backslash is
        special only in front of a double quote, including the closing one. #>
    param([string] $Text)
    '"' + ($Text -replace '(\\*)"', '$1$1\"' -replace '(\\+)\z', '$1$1') + '"'
}

function Get-EnvCarryOver {
    # Start-Process -Verb RunAs goes through ShellExecute, and the elevated
    # child gets a FRESH environment block -- nothing set in the calling shell
    # survives. So every TOOLBOX_* variable is re-emitted into the command the
    # elevated process runs. A name cannot be quoted there, so only plain ones
    # are carried over (ASCII by code point: -match would let look-alikes in).
    $seen  = @{}
    $lines = @('$env:TOOLBOX_BASE=' + (ConvertTo-PSLiteral $Toolbox.BaseUrl))
    $seen['TOOLBOX_BASE'] = $true

    foreach ($item in Get-ChildItem Env: | Where-Object { $_.Name -cmatch '\A[Tt][Oo][Oo][Ll][Bb][Oo][Xx]_[A-Za-z0-9_]+\z' }) {
        if ($seen[$item.Name]) { continue }
        $value = '' + $item.Value
        # The elevated process starts in another folder.
        if ($item.Name -in 'TOOLBOX_IMPORT', 'TOOLBOX_EXPORT' -and $value) { $value = Resolve-ToolboxPath $value }
        $lines += '$env:{0}={1}' -f $item.Name, (ConvertTo-PSLiteral $value)
        $seen[$item.Name] = $true
    }
    # A relaunched headless run owns its console window, so hold it open at the
    # end -- otherwise the window closes and takes the output with it.
    if ($Toolbox.Mode -ne 'gui' -and -not $seen['TOOLBOX_KEEPOPEN']) {
        $lines += "`$env:TOOLBOX_KEEPOPEN='1'"
    }
    $lines -join '; '
}

function Get-ElevatedCommand {
    param([string] $File)
    $prefix = Get-EnvCarryOver
    # ContentBase, so the elevated window runs the release that is running now.
    $url = if ($Toolbox.ContentBase) { $Toolbox.ContentBase } else { $Toolbox.BaseUrl }
    if ($File) { "$prefix; & $(ConvertTo-PSLiteral $File)" }
    else       { "$prefix; irm $(ConvertTo-PSLiteral $url) | iex" }
}

function Get-ElevatedArguments {
    param([string] $File)
    $sta = if ($Toolbox.Mode -eq 'gui') { ' -STA' } else { '' }
    $command = Get-ElevatedCommand -File $File
    # After & 'file' the host would turn every failure code into 1.
    if ($File) { $command += '; exit $LASTEXITCODE' }
    "-NoProfile -ExecutionPolicy Bypass$sta -NoLogo -Command $(ConvertTo-NativeArgument $command)"
}

function Restart-ToolboxElevated {
    # Re-launch the same entry point in an elevated PowerShell 5.1 host.
    $exe  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $argl = Get-ElevatedArguments -File $PSCommandPath

    try {
        if ($Toolbox.Mode -eq 'gui') {
            Start-Process -FilePath $exe -ArgumentList $argl -Verb RunAs | Out-Null
            return 0
        }
        # Headless: wait, so the caller gets a real exit code back. Not -Wait: that
        # would also wait for what the run started, such as a restarted Explorer.
        $proc = Start-Process -FilePath $exe -ArgumentList $argl -Verb RunAs -PassThru
        [void]$proc.Handle
        $proc.WaitForExit()
        return $proc.ExitCode
    } catch {
        Write-Host 'Elevation was cancelled. Toolbox needs Administrator to install software.' -ForegroundColor Yellow
        return 1
    }
}

# --- PowerShell 7 ------------------------------------------------------------
# The journal, the ACLs and the tweaks are written for Windows PowerShell 5.1.
# PowerShell 7 lacks some of the .NET calls and turns date-like JSON strings
# into DateTime, so only the read-only catalog modes stay in it.

function Get-LaunchAction {
    <#  -> 'stay', 'elevated' (RunAs), 'inline' (5.1, same rights) or 'refuse'.
        The relaunched process is Desktop edition, so it can never loop. #>
    param([string] $Mode, [string] $Edition, [bool] $Elevated, [bool] $Sta, [bool] $DryRun)
    $changes = ($Mode -notin 'list', 'history', 'updates', 'export') -and -not $DryRun
    if ($changes -and -not $Elevated) { return 'elevated' }
    if ($Edition -eq 'Core' -and $Mode -ne 'list' -and -not ($Mode -eq 'headless' -and $DryRun)) { return 'inline' }
    if ($Mode -eq 'gui' -and -not $Sta) { if ($DryRun) { return 'refuse' } else { return 'elevated' } }
    'stay'
}

function Test-ToolboxFile {
    # With irm | iex inside somebody's own script, $PSCommandPath is that
    # script, and starting it again would repeat everything it does.
    param([string] $Path)
    [bool]($Path -and [IO.File]::Exists($Path) -and
        (Select-String -LiteralPath $Path -Pattern '#region 00-Preflight.ps1' -SimpleMatch -Quiet))
}

function Get-InlineArguments {
    param([string] $Mode, [string] $File, [string] $BaseUrl)
    $sta = if ($Mode -eq 'gui') { ' -STA' } else { '' }
    if (-not $File -and $BaseUrl -notmatch '^https?://') { $File = Join-Path $BaseUrl 'toolbox.ps1' }
    $entry = if ($File) { "-File $(ConvertTo-NativeArgument $File)" }
             else { "-Command $(ConvertTo-NativeArgument "irm $(ConvertTo-PSLiteral $BaseUrl) | iex")" }
    "-NoProfile -ExecutionPolicy Bypass$sta -NoLogo $entry"
}

function Restart-ToolboxInline {
    # The child inherits the environment, so TOOLBOX_* needs no carrying over.
    param([string] $File)
    $exe  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $url  = if ($Toolbox.ContentBase) { $Toolbox.ContentBase } else { $Toolbox.BaseUrl }
    $argl = Get-InlineArguments -Mode $Toolbox.Mode -File $File -BaseUrl $url
    # 5.1 would load PowerShell 7 modules from an inherited PSModulePath. Without
    # the variable it builds its own default.
    $modules = $env:PSModulePath
    try {
        Remove-Item Env:PSModulePath -ErrorAction SilentlyContinue
        if ($Toolbox.Mode -eq 'gui') {
            Start-Process -FilePath $exe -ArgumentList $argl | Out-Null
            return 0
        }
        $proc = Start-Process -FilePath $exe -ArgumentList $argl -NoNewWindow -PassThru
        [void]$proc.Handle   # without this ExitCode can stay empty
        # Not -Wait: that would also wait for every program the run started.
        $proc.WaitForExit()
        return $proc.ExitCode
    } catch {
        # Antivirus software may refuse a process whose command line is irm | iex.
        Write-Host "Cannot start Windows PowerShell 5.1: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host 'Nothing was changed. Open Windows PowerShell (powershell.exe) and run Toolbox there.' -ForegroundColor Yellow
        return 1
    } finally {
        if ($null -ne $modules) { $env:PSModulePath = $modules }
    }
}

# --- data folder permissions -------------------------------------------------
# The history and backups decide what an elevated restore writes, so normal
# users may read them but not change them. SIDs, because names are localized.

function New-ToolboxAcl {
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    foreach ($rule in @(
        @('S-1-5-18',     'FullControl'),       # SYSTEM
        @('S-1-5-32-544', 'FullControl'),       # Administrators
        @('S-1-5-32-545', 'ReadAndExecute'))) { # Users
        $sid = New-Object Security.Principal.SecurityIdentifier($rule[0])
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule(
            $sid, $rule[1], 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    $acl
}

function Assert-NotReparsePoint {
    param([string] $Path)
    if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) {
        throw "$Path is a link or junction. Remove it and run Toolbox again."
    }
}

function Test-ToolboxAcl {
    # Already locked down: a normal user can neither own the folder like this
    # nor have written to it since.
    param([Security.AccessControl.DirectorySecurity] $Acl)
    $owner = $Acl.GetOwner([Security.Principal.SecurityIdentifier])
    [bool]($Acl.AreAccessRulesProtected -and $owner -and $owner.Value -in 'S-1-5-18', 'S-1-5-32-544')
}

function Test-FolderProtected {
    param([string] $Path)
    try { Test-ToolboxAcl ([IO.Directory]::GetAccessControl($Path, 'Owner, Access')) }
    catch { $false }
}

function Set-FolderAcl {
    param([string] $Path, [Security.AccessControl.DirectorySecurity] $Acl)
    [IO.Directory]::SetAccessControl($Path, $Acl)
}

function Reset-FileAcl {
    # Owner Administrators, and only the rules of the folder.
    param([string] $Path)
    $acl = New-Object Security.AccessControl.FileSecurity
    $acl.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
    $acl.SetAccessRuleProtection($false, $false)
    [IO.File]::SetAccessControl($Path, $acl)
}

function Move-UntrustedHistory {
    # Renamed, never deleted. Without the .json extension nothing lists them.
    $moved = 0
    foreach ($file in [IO.Directory]::GetFiles($Toolbox.HistoryDir, '*.json')) {
        [IO.File]::Move($file, ('{0}.untrusted-{1}' -f $file, [guid]::NewGuid().ToString('N').Substring(0, 8)))
        $moved++
    }
    if ($moved) {
        Write-Host ("{0} history file(s) in {1} were there before the folder was protected. They are not trusted and were renamed to *.untrusted-*." -f
            $moved, $Toolbox.HistoryDir) -ForegroundColor Yellow
    }
}

function Protect-ToolboxData {
    # DataDir first: nothing is created inside it before it is known to be real.
    $trusted = $true
    foreach ($dir in $Toolbox.DataDir, $Toolbox.BackupDir, $Toolbox.HistoryDir) {
        [void][IO.Directory]::CreateDirectory($dir)
        Assert-NotReparsePoint $dir
        if ($dir -ne $Toolbox.BackupDir -and -not (Test-FolderProtected $dir)) { $trusted = $false }
        if ($dir -eq $Toolbox.HistoryDir -and -not $trusted) {
            # Lock normal users out, but keep inheritance on until the files are
            # renamed: if this run dies in between, the next one still sees an
            # unprotected folder instead of trusting them.
            $interim = New-Object Security.AccessControl.DirectorySecurity
            $interim.SetOwner((New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')))
            $interim.SetAccessRuleProtection($false, $false)
            Set-FolderAcl $dir $interim
            Move-UntrustedHistory
        }
        Set-FolderAcl $dir (New-ToolboxAcl)
    }
    # docs/using.md tells people to start the script in it by hand: one that was
    # there before the lockdown is put aside right away, see 32-Offline.
    $copy = Join-Path $Toolbox.DataDir 'offline'
    if ([IO.Directory]::Exists($copy)) {
        Assert-NotReparsePoint $copy
        if (-not (Test-FolderProtected $copy)) { [IO.Directory]::Move($copy, ('{0}.untrusted-{1}' -f $copy, [guid]::NewGuid().ToString('N').Substring(0, 8))) }
    }
    # A file somebody else created earlier would keep its own owner and rules.
    foreach ($dir in $Toolbox.BackupDir, $Toolbox.HistoryDir) {
        foreach ($file in [IO.Directory]::GetFiles($dir, '*.json')) {
            Assert-NotReparsePoint $file
            Reset-FileAcl $file
        }
    }
}

if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
    Write-Host 'Toolbox only runs on Windows.' -ForegroundColor Red
    return
}

# Listing the catalog changes nothing, and a dry run does not either, so
# neither needs Administrator. Only the GUI needs an STA thread.
$problem = Get-ModeProblem -Config $Toolbox -ActionSet ([bool]$env:TOOLBOX_ACTION)
if (-not $problem -and $Toolbox.Mode -notin 'list', 'history') {
    $problem = Get-PathProblem @{ TOOLBOX_IMPORT = $Toolbox.Import; TOOLBOX_EXPORT = $Toolbox.Export }
}
if ($problem) {
    Write-Host $problem -ForegroundColor Red
    Exit-Toolbox 2
    return
}

$isAdmin = Test-ToolboxAdmin
$isSta   = [Threading.Thread]::CurrentThread.GetApartmentState() -eq 'STA'
$launch  = Get-LaunchAction -Mode $Toolbox.Mode -Edition $PSVersionTable.PSEdition -Elevated $isAdmin -Sta $isSta -DryRun $Toolbox.DryRun

if ($launch -eq 'refuse') {
    Write-Host 'GUI preview requires PowerShell -STA.' -ForegroundColor Yellow
    Exit-Toolbox 2
    return
}
if ($launch -eq 'inline') {
    Write-Host 'Continuing in Windows PowerShell 5.1...' -ForegroundColor Cyan
    $code = Restart-ToolboxInline -File $(if (Test-ToolboxFile $PSCommandPath) { $PSCommandPath })
    Exit-Toolbox $code
    return
}
if ($launch -eq 'elevated') {
    $why = @()
    if (-not $isAdmin) { $why += 'Administrator' }
    if ($Toolbox.Mode -eq 'gui' -and -not $isSta) { $why += 'STA thread (WPF)' }
    Write-Host ("Relaunching Toolbox: needs {0}..." -f ($why -join ' + ')) -ForegroundColor Cyan
    $code = Restart-ToolboxElevated
    Exit-Toolbox $code
    return
}

if ($Toolbox.Mode -notin 'list', 'history', 'updates', 'export' -and -not $Toolbox.DryRun) {
    try { Protect-ToolboxData }
    catch {
        Write-Host "Cannot secure $($Toolbox.DataDir): $($_.Exception.Message)" -ForegroundColor Red
        if ($Toolbox.KeepOpen) { [void](Read-Host 'Press Enter to close') }
        Exit-Toolbox 1
        return
    }
} else {
    $Toolbox.LogFile = $null
}
