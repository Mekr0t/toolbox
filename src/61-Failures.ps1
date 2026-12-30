# =============================================================================
#  Toolbox :: why a step failed, and what a run did
# =============================================================================
# While a step runs, $StepAttempts of the worker collects what each source said.
# The worker makes a new list for every step; without one nothing is collected.
#
# The texts below are keys for Get-Text: fixed sentences, {0} comes from Values.
# A cause says only what is known. What may be behind it belongs in the advice.

$FailureTexts = @{
    installer   = 'The installer ran but ended with an error.',
                  'Restart the PC and try again. An older version of the app or another program may be in the way.'
    uninstaller = 'The uninstaller ran but ended with an error.',
                  'Restart the PC and try again, or remove the app in Windows Settings.'
    unsuitable  = 'No installer of this app fits this PC.',
                  'The app may need another version of Windows or another type of processor.'
    hash        = 'The downloaded installer is not the one winget expects.',
                  'The app may have a new version that winget does not know yet. Try again later.'
    notfound    = 'winget did not find this app.',
                  'It may have been renamed or removed from winget. Look for it on the website of the app.'
    source      = 'winget could not read its list of apps.',
                  'Check the internet connection and try again. If it repeats, the list may be damaged: the command "winget source reset --force" sets it up again.'
    download    = 'The installer could not be downloaded.',
                  'Check the internet connection and try again later.'
    network     = 'There was no connection to the server.',
                  'Check the internet connection and try again. A firewall, proxy or VPN may be blocking it.'
    server      = 'The server answered with an error.',
                  'The file may have been moved, or the server may be busy. Try again later.'
    policy      = 'A policy of Windows or of your organization blocked it.',
                  'Ask the administrator of this PC.'
    security    = 'The downloaded file did not pass the security check.',
                  'Do not turn the protection off because of it. Try again later, or get the app from its own website.'
    admin       = 'It needs administrator rights.',
                  'Start Toolbox as administrator and try again.'
    elevated    = 'The installer refuses to run as administrator.',
                  'Toolbox runs as administrator, so install this app yourself from its own website.'
    restart     = 'Windows has to restart first.',
                  'Restart the PC and try again.'
    busy        = 'Another installation was running.',
                  'It may have been Windows Update. Wait until it ends or restart the PC, and try again.'
    disk        = 'There was not enough free space on the disk.',
                  'Free some space and try again.'
    memory      = 'There was not enough free memory.',
                  'Close some programs and try again.'
    cancelled   = 'It was cancelled before it finished.',
                  'If you did not cancel it, another program may have closed the installer. Try again.'
    inuse       = 'The app or one of its files was in use.',
                  'Close the app and try again. If it repeats, restart the PC first.'
    dependency  = 'Something the app depends on is missing or could not be installed.',
                  'Restart the PC and try again. The website of the app may say what it needs.'
    version     = 'Another version of this app is already installed.',
                  'Uninstall that version first, then try again.'
    upgrade     = 'The installed version cannot be updated in place.',
                  'Uninstall the app and install it again. Its settings may be lost.'
    nouninstall = 'winget does not know how to uninstall this app.',
                  'Remove it in Windows Settings.'
    updateall   = 'winget could not update every app.',
                  'The log may say which ones. Update those one by one.'
    access      = 'Windows denied access.',
                  'An antivirus program or a policy of your organization may protect it. Check that Toolbox runs as administrator.'
    denied      = 'The installer ended with the code for denied access.',
                  'An antivirus program or a policy of your organization may protect it. Check that Toolbox runs as administrator.'
    nomanager   = '{0} is not available on this PC.',
                  'It may be missing or blocked. Toolbox tries to set it up when it installs an app.'
    nosource    = 'winget has no source for this app, so it cannot update it.',
                  'Update it in the app itself or from its website.'
    needs       = 'It needs {0}, which could not be installed.',
                  'Solve that one first, then retry both.'
    missing     = 'It needs {0}, which is not installed.',
                  'Add it to the plan too, or let Toolbox add dependencies in Settings.'
    gone        = 'It is no longer in the catalog.',
                  'Toolbox cannot repeat it. It may have a new name in the catalog.'
    payload     = 'A file from the server does not belong to this version of Toolbox, so it was not run.',
                  'Start Toolbox again. If it repeats, the server may be damaged or somebody may have changed the file.'
    history     = 'The history could not be written, so nothing was changed.',
                  'The disk may be full, or an antivirus program may protect the folder of Toolbox.'
    interrupted = 'The run was cut off before this step finished.',
                  'The PC may have restarted, or Toolbox may have been closed. Check the result and try again.'
    otheruser   = 'It changed settings of another user account.',
                  'Sign in as that user and restore it there.'
    changed     = 'Some settings were changed after that run, so they were left as they are.',
                  'If you want the older values back, set them by hand.'
    oldbackup   = 'The older backup of this tweak does not cover all of its settings.',
                  'Undo the tweak first, then apply it again.'
    point       = 'Windows could not create the restore point.',
                  'System Protection may be turned off or blocked by a policy.'
    tool        = 'The tool that did this ended with an error that Toolbox does not know.',
                  'The message and the log may say more. Try again, and restart the PC if it repeats.'
    unknown     = 'Toolbox does not know why this failed.',
                  'The message and the log may say more. Try again, and restart the PC if it repeats.'
    unrecorded  = 'No reason was recorded.',
                  'Retry it to see the reason.'
}

# Names from doc/windows/package-manager/winget/returnCodes.md of winget-cli,
# without APPINSTALLER_CLI_ERROR_. A name without a text stays an unknown cause.
$WingetErrors = @{
    '0x8A150001' = 'INTERNAL_ERROR', ''
    '0x8A150003' = 'COMMAND_FAILED', ''
    '0x8A150005' = 'CTRL_SIGNAL_RECEIVED', 'cancelled'
    '0x8A150006' = 'SHELLEXEC_INSTALL_FAILED', 'installer'
    '0x8A150008' = 'DOWNLOAD_FAILED', 'download'
    '0x8A15000A' = 'INDEX_INTEGRITY_COMPROMISED', 'source'
    '0x8A15000B' = 'SOURCES_INVALID', 'source'
    '0x8A15000F' = 'SOURCE_DATA_MISSING', 'source'
    '0x8A150010' = 'NO_APPLICABLE_INSTALLER', 'unsuitable'
    '0x8A150011' = 'INSTALLER_HASH_MISMATCH', 'hash'
    '0x8A150014' = 'NO_APPLICATIONS_FOUND', 'notfound'
    '0x8A150015' = 'NO_SOURCES_DEFINED', 'source'
    '0x8A150017' = 'NO_MANIFEST_FOUND', 'notfound'
    '0x8A150019' = 'COMMAND_REQUIRES_ADMIN', 'admin'
    '0x8A15001B' = 'MSSTORE_BLOCKED_BY_POLICY', 'policy'
    '0x8A15001C' = 'MSSTORE_APP_BLOCKED_BY_POLICY', 'policy'
    '0x8A15001E' = 'MSSTORE_INSTALL_FAILED', ''
    '0x8A15002C' = 'UPDATE_ALL_HAS_FAILURE', 'updateall'
    '0x8A15002D' = 'INSTALLER_SECURITY_CHECK_FAILED', 'security'
    '0x8A15002E' = 'DOWNLOAD_SIZE_MISMATCH', 'download'
    '0x8A15002F' = 'NO_UNINSTALL_INFO_FOUND', 'nouninstall'
    '0x8A150030' = 'EXEC_UNINSTALL_COMMAND_FAILED', 'uninstaller'
    '0x8A15003A' = 'BLOCKED_BY_POLICY', 'policy'
    '0x8A15003F' = 'SOURCE_DATA_INTEGRITY_FAILURE', 'source'
    '0x8A150044' = 'RESTAPI_ENDPOINT_NOT_FOUND', 'source'
    '0x8A150045' = 'SOURCE_OPEN_FAILED', 'source'
    '0x8A150049' = 'MSI_INSTALL_FAILED', 'installer'
    '0x8A15004B' = 'FAILED_TO_OPEN_ALL_SOURCES', 'source'
    '0x8A150056' = 'INSTALLER_PROHIBITS_ELEVATION', 'elevated'
    '0x8A150060' = 'ARCHIVE_SCAN_FAILED', 'security'
    '0x8A150068' = 'PACKAGE_IS_PINNED', ''
    '0x8A15006D' = 'SERVICE_UNAVAILABLE', ''
    '0x8A150086' = 'INSTALLER_ZERO_BYTE_FILE', 'download'
    '0x8A15008E' = 'UPDATE_INSTALL_TECHNOLOGY_MISMATCH', 'upgrade'
    '0x8A150101' = 'INSTALL_PACKAGE_IN_USE', 'inuse'
    '0x8A150102' = 'INSTALL_INSTALL_IN_PROGRESS', 'busy'
    '0x8A150103' = 'INSTALL_FILE_IN_USE', 'inuse'
    '0x8A150104' = 'INSTALL_MISSING_DEPENDENCY', 'dependency'
    '0x8A150105' = 'INSTALL_DISK_FULL', 'disk'
    '0x8A150106' = 'INSTALL_INSUFFICIENT_MEMORY', 'memory'
    '0x8A150107' = 'INSTALL_NO_NETWORK', 'network'
    '0x8A150108' = 'INSTALL_CONTACT_SUPPORT', 'installer'
    '0x8A15010A' = 'INSTALL_REBOOT_REQUIRED_FOR_INSTALL', 'restart'
    '0x8A15010B' = 'INSTALL_REBOOT_INITIATED', ''
    '0x8A15010C' = 'INSTALL_CANCELLED_BY_USER', 'cancelled'
    '0x8A15010D' = 'INSTALL_ALREADY_INSTALLED', 'version'
    '0x8A15010E' = 'INSTALL_DOWNGRADE', 'version'
    '0x8A15010F' = 'INSTALL_BLOCKED_BY_POLICY', 'policy'
    '0x8A150110' = 'INSTALL_DEPENDENCIES', 'dependency'
    '0x8A150111' = 'INSTALL_PACKAGE_IN_USE_BY_APPLICATION', 'inuse'
    '0x8A150113' = 'INSTALL_SYSTEM_NOT_SUPPORTED', 'unsuitable'
    '0x8A150114' = 'INSTALL_UPGRADE_NOT_SUPPORTED', 'upgrade'
    '0x8A150115' = 'INSTALL_CUSTOM_ERROR', 'installer'
}

# Exit codes of Windows Installer and of installers that pass a Windows error on.
# 3010 and 1641 are not here: they mean success with a restart.
$InstallerErrors = @{
    5 = 'denied'; 112 = 'disk'; 225 = 'security'; 740 = 'admin'; 1223 = 'cancelled'
    1602 = 'cancelled'; 1603 = 'installer'; 1618 = 'busy'; 1625 = 'policy'; 1633 = 'unsuitable'; 1638 = 'version'
}

# --- what a step tried -------------------------------------------------------

function Start-Attempt {
    param([string] $Source)
    if ($null -eq $StepAttempts) { return }
    [void]$StepAttempts.Add(@{ Source = $Source.ToLower(); ExitCode = $null; InstallerCode = $null; Line = ''; Message = ''; Kind = '' })
}

function Set-AttemptResult {
    # Called by Invoke-Cli. The last tool of a source counts.
    param($ExitCode, [string] $Output)
    if (-not $StepAttempts.Count) { return }
    $attempt = $StepAttempts[$StepAttempts.Count - 1]
    $attempt.ExitCode = $ExitCode
    $attempt.InstallerCode = $null
    # Words only: no progress bars and spinners, and not where the log is.
    $lines = @($Output -split "`r`n|`n|`r" | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -match '\p{L}{3}' -and $_ -notmatch ':\s*"?[A-Za-z]:\\\S*$' })
    $attempt.Line = if ($lines) { [string]$lines[-1] } else { '' }
    if ($attempt.Source -ne 'winget' -or $null -eq $ExitCode) { return }
    $known = $WingetErrors[('0x{0:X8}' -f $ExitCode)]
    if (-not $known -or $known[1] -notin 'installer', 'uninstaller') { return }
    # winget has one code for every failed installer; the real one is at the end
    # of a line, in any language: 'Installer failed with exit code: 1603'.
    foreach ($line in $lines) {
        if ($line -notmatch ':\s*(?:0x(?<hex>[0-9A-Fa-f]{8})|(?<number>\d{1,10}))(?:\s*$|\s+:)') { continue }
        $digits = if ($Matches.hex) { [Convert]::ToInt64($Matches.hex, 16) } else { $Matches.number }
        $number = ConvertTo-ExitCode $digits
        if ($null -eq $number) { continue }   # a size or the like
        $attempt.InstallerCode = $number
        $attempt.Line = $line
    }
}

function Set-AttemptError {
    # A source that failed without an exit code: an error record or a text.
    param($Problem)
    if (-not $StepAttempts.Count) { return }
    $attempt = $StepAttempts[$StepAttempts.Count - 1]
    if ($attempt.Message) { return }   # the first one is the reason
    $attempt.Message = if ($Problem -is [Management.Automation.ErrorRecord]) { [string]$Problem.Exception.Message } else { [string]$Problem }
    $attempt.Kind = Get-ErrorKind $Problem
    # A code that this error does not speak of belongs to a tool that ran earlier.
    if (-not (Read-ExitMessage $attempt.Message)) { $attempt.ExitCode = $null }
}

function Get-ErrorKind {
    # What the type of an exception says, whatever the language of its message.
    param($Problem)
    if ($Problem -isnot [Management.Automation.ErrorRecord]) { return '' }
    for ($e = $Problem.Exception; $e; $e = $e.InnerException) {
        if ($e -is [Net.WebException]) { return $(if ($e.Status -eq 'ProtocolError') { 'server' } else { 'network' }) }
        if ($e -is [UnauthorizedAccessException] -or $e -is [Security.SecurityException]) { return 'access' }
    }
    if ($Problem.CategoryInfo.Category -eq 'PermissionDenied') { return 'access' }
    ''
}

function ConvertTo-ExitCode {
    # -> an [int], or nothing. Tool output and history files may hold any number.
    param($Value)
    $number = [long]0
    if (-not [long]::TryParse([string]$Value, [ref]$number)) { return }
    if ($number -gt [int]::MaxValue -and $number -le [uint32]::MaxValue) { $number -= 4294967296 }
    if ($number -ge [int]::MinValue -and $number -le [int]::MaxValue) { [int]$number }
}

function Read-ExitMessage {
    # The message of Invoke-CheckedCli -> @{ Source; ExitCode }
    param([string] $Message)
    if ($Message -notmatch '^(?<tool>.+?) failed \(exit (?<code>-?\d{1,10})\)') { return }
    $found = $Matches
    @{ Source = ($found.tool -replace '^.*[\\/]' -replace '\.exe$').ToLower(); ExitCode = ConvertTo-ExitCode $found.code }
}

function Set-RecordResult {
    <#  Moves what the step tried into its history record: which source it was,
        its exit code and, after a failure, the reason. #>
    param([hashtable] $Record, [object[]] $Attempts, $Problem)
    if ($Problem) {
        $Record.error = [string]$Problem.Exception.Message
        $kind = Get-ErrorKind $Problem
        if ($kind) { $Record.errorKind = $kind }
        $exit = Read-ExitMessage $Record.error
        if ($exit) { $Record.source = $exit.Source; $Record.exitCode = $exit.ExitCode }
        return
    }
    $picked = $Attempts | Select-Object -Last 1
    if ($Record.status -eq 'failed') {
        $Record.error = @(foreach ($attempt in $Attempts) {
            $code = Get-CodeText $attempt.Source $attempt.ExitCode $attempt.InstallerCode
            $text = if ($attempt.Message) { $attempt.Message } else { $attempt.Line }
            '{0}: {1}' -f $(if ($code) { $code } else { $attempt.Source }), $(if ($text) { $text } else { 'no message' })
        }) -join '; '
        if (-not $Record.error) { $Record.error = 'it failed without a message' }
        # The most telling source, else the first one that got to run.
        $weak = '', 'installer', 'uninstaller', 'nomanager'
        $picked = @($Attempts | Where-Object {
            $weak -notcontains (Get-FailureKey $_.Source $_.ExitCode $_.InstallerCode $_.Kind $_.Message $_.Line) }) +
            @($Attempts | Where-Object { $_.ExitCode }) + @($Attempts) | Select-Object -First 1
    }
    if (-not $picked) { return }
    $Record.source = $picked.Source
    $Record.exitCode = $picked.ExitCode
    if ($null -ne $picked.InstallerCode) { $Record.installerCode = $picked.InstallerCode }
    if ($Record.status -ne 'failed') { return }
    # The text above is of all sources, so what this one means is kept beside it.
    $kind = Get-FailureKey '' $null $null $picked.Kind $picked.Message $picked.Line
    if ($kind) { $Record.errorKind = $kind }
}

# --- from a record to its cause ----------------------------------------------

function Get-CodeText {
    # 'winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)', 'choco exit 1' or ''
    param([string] $Source, $ExitCode, $InstallerCode)
    $ExitCode = ConvertTo-ExitCode $ExitCode
    $InstallerCode = ConvertTo-ExitCode $InstallerCode
    if (-not $ExitCode) { return '' }
    $number = { param($n) if ($n -lt -65535) { '0x{0:X8}' -f [int]$n } else { "exit $n" } }
    $text = "$Source $(& $number $ExitCode)".Trim()
    if ($Source -eq 'winget') {
        $known = $WingetErrors[('0x{0:X8}' -f [int]$ExitCode)]
        if ($known) { $text += " ($($known[0]))" }
        if ($InstallerCode) { $text += ", installer $(& $number $InstallerCode)" }
    }
    $text
}

function Get-InstallerKey {
    # Plain Windows error codes, and the same ones wrapped as 0x8007xxxx.
    param([int] $Code)
    $wrapped = ('{0:X8}' -f $Code) -like '8007*'
    if ($wrapped) { $Code = $Code -band 0xFFFF }
    if ($wrapped -and $Code -eq 5) { return 'access' }
    if ($wrapped -and $Code -ge 12000 -and $Code -lt 12200) { return 'network' }   # WinINet and WinHTTP
    [string]$InstallerErrors[$Code]
}

function Get-FailureKey {
    # The key in $FailureTexts, or '' when the cause is not known.
    param([string] $Source, $ExitCode, $InstallerCode, [string] $ErrorKind, [string] $Message, [string] $Line)
    $ExitCode = ConvertTo-ExitCode $ExitCode
    $InstallerCode = ConvertTo-ExitCode $InstallerCode
    if ($ExitCode) {
        $key = ''
        if ($Source -eq 'winget') { $key = [string]@($WingetErrors[('0x{0:X8}' -f [int]$ExitCode)])[1] }
        if ($key -in 'installer', 'uninstaller' -and $InstallerCode) {
            $exact = Get-InstallerKey $InstallerCode
            if ($exact) { $key = $exact }
        }
        if (-not $key -and $Source -in 'winget', 'choco', 'download', 'msiexec') { $key = Get-InstallerKey $ExitCode }
        if ($key) { return $key }
    }
    if ($ErrorKind) { return $ErrorKind }
    # What Toolbox itself throws.
    switch -Regex ($Message) {
        '^needs .+, which failed$'                    { return 'needs' }
        '^needs .+, which is not installed$'          { return 'missing' }
        'no longer in the catalog'                    { return 'gone' }
        '\(hash mismatch\)|not part of this Toolbox build' { return 'payload' }
        '^history cannot be written'                  { return 'history' }
        '^interrupted$'                               { return 'interrupted' }
        'changed settings of another user account'    { return 'otheruser' }
        ' changed since(;|$)'                         { return 'changed' }
        '^Backup for .+ lacks '                       { return 'oldbackup' }
        'it has no winget source'                     { return 'nosource' }
        '(winget|choco|scoop) (is not |un)available'  { return 'nomanager' }
    }
    # Windows writes its messages in its own language, so it is asked for them.
    $text = "$Message $Line"
    foreach ($pair in @((5, 'access'), (112, 'disk'), (225, 'security'), (740, 'admin'), (1223, 'cancelled'))) {
        if ($text.Contains((New-Object ComponentModel.Win32Exception $pair[0]).Message.TrimEnd('.', ' '))) { return $pair[1] }
    }
    if ($text -match 'access is (not allowed|denied)|access to the .+ is denied|unauthorized operation') { return 'access' }
    if ($text -match 'remote name could not be resolved|unable to connect to the remote server') { return 'network' }
    ''
}

function Get-FailureInfo {
    <#  Why a step failed -> @{ Cause; Advice; Code; Fix; Values; Message }, or
        nothing for one that did not fail. Takes an action of the history, also of
        an older Toolbox. Cause and Advice are keys for Get-Text, Message is the
        original text. Values fills the {0} of Cause and has to be splatted:
        $values = $info.Values; Get-Text $info.Cause @values #>
    param([hashtable] $Action)
    if (-not $Action -or $Action.status -ne 'failed') { return }
    if ($Action.Failure) { return $Action.Failure }   # a live step
    $message = [string]$Action.error
    $source = [string]$Action.source
    $code = $Action.exitCode
    if ($null -eq $code) {
        $exit = Read-ExitMessage $message
        if ($exit) { $source = $exit.Source; $code = $exit.ExitCode }
    }
    $key = Get-FailureKey $source $code $Action.installerCode ([string]$Action.errorKind) $(if (-not $Action.source) { $message })
    if ($key -eq 'installer' -and $Action.kind -eq 'uninstall') { $key = 'uninstaller' }
    if (-not $FailureTexts[$key]) {
        $key = if ($Action.item.id -eq 'restore-point') { 'point' } elseif ($code) { 'tool' }
               elseif ($message) { 'unknown' } else { 'unrecorded' }
    }
    $values = @()
    if ($key -in 'needs', 'missing') { $values = @($message -replace '^needs ' -replace ', which (failed|is not installed)$') }
    if ($key -eq 'nomanager') { $values = @(if ($source) { $source } elseif ($message -match '(\w+) (is not |un)available') { $Matches[1] }) }
    @{
        Cause = $FailureTexts[$key][0]; Advice = $FailureTexts[$key][1]
        Code = Get-CodeText $source $code $Action.installerCode
        Fix = $(if ($Action.kind -eq 'install') { [string]$Action.item.fix } else { '' })
        Values = $values; Message = $message
    }
}

function Get-FailureLine {
    # One line for the log and the console, which stay English.
    param([hashtable] $Failure)
    ($Failure.Cause -f $Failure.Values) + $(if ($Failure.Code) { " ($($Failure.Code))" })
}

# --- another try -------------------------------------------------------------

function Get-RetryCause {
    # The key in $FailureTexts of a cause that may be over in a moment, or nothing.
    param([object[]] $Attempts)
    foreach ($attempt in $Attempts) {
        $key = Get-FailureKey $attempt.Source $attempt.ExitCode $attempt.InstallerCode $attempt.Kind $attempt.Message $attempt.Line
        if ($key -in 'network', 'server', 'download', 'source', 'busy') { return $key }
    }
}

function Wait-Retry {
    # Says why there is another try, and waits. A cancel ends the wait.
    param([string] $Cause, [int] $Try)
    # Another installation takes longer than a connection that dropped.
    $seconds = [int]$RunOptions.Wait * $Try * $(if ($Cause -eq 'busy') { 3 } else { 1 })
    Write-Log "  $($FailureTexts[$Cause][0]) Trying again in $seconds s ($Try of $($RunOptions.Retries))" 'warn'
    $until = [DateTime]::UtcNow.AddSeconds($seconds)
    while (-not $Sync.Cancel -and [DateTime]::UtcNow -lt $until) { Start-Sleep -Milliseconds 200 }
}

# --- the steps of a run, for the window --------------------------------------

function New-RunStep {
    param([string] $Kind, $Item)
    [hashtable]::Synchronized(@{
        Kind = $Kind; Id = [string]$Item.id; Name = [string]$Item.name; Status = 'pending'; Reason = ''
        Started = $null; Seconds = $null; Failure = $null; Restart = $false; Retries = 0; NeededBy = $null
    })
}

function Start-RunStep {
    param([hashtable] $Step)
    $Step.Started = [DateTime]::UtcNow
    $Step.Status = 'running'
}

function Complete-RunStep {
    # The status last: whoever sees it finds the rest in place.
    param([hashtable] $Step, [string] $Status, [string] $Reason, $Seconds, $Failure, $NeededBy)
    $Step.Reason = $Reason
    $Step.NeededBy = $NeededBy
    $Step.Seconds = $Seconds
    $Step.Failure = $Failure
    $Step.Status = $Status
}

function Get-RunSummary {
    <#  What a run did, from its history record or from $Sync.Steps, which also
        knows dry runs and a restore point that failed. Seconds, Restart and Point
        are of the whole run; the restore point that was asked for is in no count,
        unless it failed. -> @{ Ok; Failed; Skipped; Seconds; Installed; Updated;
        Uninstalled; Tweaks; Scripts; Point; Restart; RetryCount; State } #>
    param([hashtable] $Operation, [object[]] $Steps)
    $sum = @{ Ok = 0; Failed = 0; Skipped = 0; Seconds = 0; Installed = 0; Updated = 0; Uninstalled = 0; Tweaks = 0; Scripts = 0
              Point = 'none'; Restart = @(); RetryCount = 0; State = 'done' }
    $counter = @{ install = 'Installed'; update = 'Updated'; uninstall = 'Uninstalled'; tweak = 'Tweaks'; untweak = 'Tweaks'; revert = 'Tweaks'; script = 'Scripts' }
    $state = if ($Operation) { Get-OperationStatus $Operation }
    $all = @(if ($Operation) { $Operation.actions } else { $Steps }) | Where-Object { $_ }
    if ($Operation.restorePoint) { $sum.Point = 'created' }
    foreach ($step in $all) {
        $status = [string]$step.status
        # What a run that ended left behind.
        if ($Operation -and $state -ne 'running') { if ($status -eq 'running') { $status = 'failed' } elseif ($status -eq 'pending') { $status = 'skipped' } }
        $sum.Seconds += [double]$step.seconds
        $isPoint = $step.kind -eq 'point' -or ($step.kind -eq 'script' -and [string]$(if ($Operation) { $step.item.id } else { $step.Id }) -eq 'restore-point')
        if ($isPoint -and $status -eq 'ok') { $sum.Point = 'created' }
        if ($step.kind -eq 'point' -or ($isPoint -and $Operation.restorePoint)) { if ($status -eq 'failed') { $sum.Failed++ }; continue }
        if ($status -eq 'ok') { $sum.Ok++; if ($counter[[string]$step.kind]) { $sum[$counter[[string]$step.kind]]++ } }
        elseif ($status -eq 'failed') { $sum.Failed++ }
        elseif ($status -eq 'skipped') { $sum.Skipped++ }
        $name = if ($Operation) { [string]$step.item.name } else { [string]$step.Name }
        if (($step.reboot -or $step.Restart) -and $sum.Restart -notcontains $name) { $sum.Restart += $name }
    }
    if ($Operation) {
        $sum.RetryCount = @(Get-RetryActions $Operation).Count
        try {
            $style = [Globalization.DateTimeStyles]::RoundtripKind
            $culture = [Globalization.CultureInfo]::InvariantCulture
            $span = ([DateTime]::Parse($Operation.finished, $culture, $style) - [DateTime]::Parse($Operation.started, $culture, $style)).TotalSeconds
            if ($span -ge 0) { $sum.Seconds = $span + [double]$Operation.pointSeconds }
        } catch { }   # never finished: what the steps took
    } else {
        # A restore is restored again instead, as Get-RetryActions has it.
        if ($all.Kind -notcontains 'revert') {
            $sum.RetryCount = @($all | Where-Object { $_.Kind -ne 'point' -and ($_.Status -eq 'failed' -or $_.Reason -in 'cancelled', 'stopped', 'needed') }).Count
        }
        if (@($all | Where-Object { $_.Reason -eq 'cancelled' }).Count) { $state = 'cancelled' }
        elseif (@($all | Where-Object { $_.Reason -eq 'stopped' }).Count) { $state = 'interrupted' }
    }
    $sum.Seconds = [Math]::Round($sum.Seconds, 1)
    $sum.State = if ($state -eq 'cancelled') { 'cancelled' }
                 elseif ($state -eq 'interrupted' -or ($state -eq 'failed' -and -not $sum.Failed) -or ($sum.Failed -and -not $sum.Ok)) { 'failed' }
                 elseif ($sum.Failed) { 'warnings' } else { 'done' }
    $sum
}
