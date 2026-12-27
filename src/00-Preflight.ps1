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

$Toolbox.Preset   = $env:TOOLBOX_PRESET
$Toolbox.AppIds   = $env:TOOLBOX_APPS
$Toolbox.TweakIds = $env:TOOLBOX_TWEAKS
$Toolbox.ScriptIds= $env:TOOLBOX_SCRIPTS
$Toolbox.Action   = if ($env:TOOLBOX_ACTION) { $env:TOOLBOX_ACTION.ToLower() } else { 'install' }
$Toolbox.DryRun   = ($env:TOOLBOX_DRYRUN -eq '1')
$Toolbox.KeepOpen = ($env:TOOLBOX_KEEPOPEN -eq '1')
$Toolbox.Restore  = $env:TOOLBOX_RESTORE
$Toolbox.RestoreApps = ($env:TOOLBOX_RESTORE_APPS -eq '1')

# '1' or 'full' = ids, categories and install state; 'short' = names only.
$Toolbox.ListStyle = if ($env:TOOLBOX_LIST) { $env:TOOLBOX_LIST.ToLower() } else { '' }

$Toolbox.Mode =
    if     ($env:TOOLBOX_HISTORY -eq '1') { 'history' }
    elseif ($Toolbox.ListStyle -and $Toolbox.ListStyle -ne '0') { 'list' }
    elseif ($Toolbox.Restore) { 'restore' }
    elseif ($Toolbox.Preset -or $Toolbox.AppIds -or $Toolbox.TweakIds -or $Toolbox.ScriptIds) { 'headless' }
    else   { 'gui' }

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

function Get-EnvCarryOver {
    # Start-Process -Verb RunAs goes through ShellExecute, and the elevated
    # child gets a FRESH environment block -- nothing set in the calling shell
    # survives. So every TOOLBOX_* variable is re-emitted into the command the
    # elevated process runs.
    $seen  = @{}
    $lines = @("`$env:TOOLBOX_BASE='$($Toolbox.BaseUrl.Replace("'", "''"))'")
    $seen['TOOLBOX_BASE'] = $true

    foreach ($item in Get-ChildItem Env: | Where-Object { $_.Name -like 'TOOLBOX_*' }) {
        if ($seen[$item.Name]) { continue }
        $value = ('' + $item.Value).Replace("'", "''")
        $lines += "`$env:$($item.Name)='$value'"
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
    if ($File) { "$prefix; & '$($File.Replace("'", "''"))'" }
    else       { "$prefix; irm '$($url.Replace("'", "''"))' | iex" }
}

function Restart-ToolboxElevated {
    # Re-launch the same entry point in an elevated PowerShell 5.1 host.
    $inner = Get-ElevatedCommand -File $PSCommandPath
    $exe  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $sta  = if ($Toolbox.Mode -eq 'gui') { ' -STA' } else { '' }
    $argl = "-NoProfile -ExecutionPolicy Bypass$sta -NoLogo -Command `"$($inner.Replace('"', '\"'))`""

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
    $changes = ($Mode -notin 'list', 'history') -and -not $DryRun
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
    $entry = if ($File) { "-File `"$File`"" }
             else { "-Command `"irm '$($BaseUrl.Replace("'", "''"))' | iex`"" }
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
if ($Toolbox.Action -notin 'install','uninstall') {
    Write-Host 'Invalid TOOLBOX_ACTION. Use install or uninstall.' -ForegroundColor Red
    Exit-Toolbox 2
    return
}

if ($Toolbox.Mode -eq 'restore' -and
    ($Toolbox.Preset -or $Toolbox.AppIds -or $Toolbox.TweakIds -or $Toolbox.ScriptIds -or $env:TOOLBOX_ACTION)) {
    Write-Host 'TOOLBOX_RESTORE cannot be combined with a preset, ids or TOOLBOX_ACTION.' -ForegroundColor Red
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

if ($Toolbox.Mode -notin 'list', 'history' -and -not $Toolbox.DryRun) {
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
