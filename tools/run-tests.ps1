# Loaded by smoke-test.ps1 after history-tests.ps1, app-tests.ps1 and
# plan-tests.ps1, whose helpers it uses. Package managers are small .cmd files
# with a chosen exit code; nothing is downloaded or installed.

$CheckGroup = 'run'

function Get-StepsText {
    # kind:id=status, with the reason in brackets.
    param([object[]] $Steps)
    @($Steps | ForEach-Object { '{0}:{1}={2}{3}' -f $_.Kind, $_.Id, $_.Status, $(if ($_.Reason) { "[$($_.Reason)]" }) }) -join ' '
}

function New-FakeTool {
    param([string] $Name, [int] $ExitCode, [string[]] $Output)
    $dir = Join-Path $testDir ('tool-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    $path = Join-Path $dir "$Name.cmd"
    Set-Content -LiteralPath $path -Encoding ASCII -Value (@('@echo off') + @($Output | ForEach-Object { "echo $_" }) + "exit $ExitCode")
    $path
}

# Mocks, in the scope of each check: both sources are stand-ins.
$SourceMocks = {
    $tool = @{ winget = $null; choco = $null }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    function Get-WingetPath { $tool.winget }
    function Initialize-Winget { [bool]$tool.winget }
    function Initialize-Choco { [bool]$tool.choco }
    function Install-ViaChoco {
        param($Id)
        if (-not (Initialize-Choco)) { Set-AttemptError 'choco is not available'; return $false }
        (Invoke-Cli -FilePath $tool.choco -Arguments $Id).Success
    }
}

function New-FailedAction {
    # As the history holds it, after a round trip through the file format.
    param([hashtable] $With)
    $action = @{ kind = 'install'; item = @{ id = 'a'; name = 'A' }; status = 'failed'; error = '' }
    foreach ($key in $With.Keys) { $action[$key] = $With[$key] }
    ConvertTo-Hashtable ($action | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
}

Check 'run: the steps before, during and after' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $a, $b = $Toolbox.Manifest.apps
    $c = New-TestApp 'c'; $Toolbox.Manifest.apps += $c
    $seen = New-Object Collections.ArrayList
    function Install-CatalogApp {
        param($App)
        $live = @($Sync.Steps | Where-Object { $_.Id -eq $App.id })[0]
        [void]$seen.Add("$(Get-StepsText $Sync.Steps) / $($live.Started.Kind) $($null -eq $live.Seconds) / $($Sync.OperationId -eq (Get-Newest).id)")
        $App.id -eq 'a'
    }
    $r = Invoke-Worker @((Step-Of 'install' $b), (Step-Of 'install' $a), (Step-Of 'install' $c), (Step-Of 'script' @{ id = 's'; name = 'S'; run = 'x' }))
    Assert-Text $seen[0] 'install:b=skipped[installed] install:a=running install:c=pending script:s=pending / Utc True / True'
    Assert-Text $seen[1] 'install:b=skipped[installed] install:a=ok install:c=running script:s=pending / Utc True / True'
    Assert-Text (Get-StepsText $r.Steps) 'install:b=skipped[installed] install:a=ok install:c=failed script:s=ok'
    $op = Get-Newest
    if ($r.OperationId -ne $op.id -or $r.Steps[0].Name -ne 'B' -or -not $r.Steps[0].IsSynchronized) { throw 'id, name or lock' }
    if (@($r.Steps | Where-Object { $_.Seconds -isnot [double] }).Count -or @($op.actions | Where-Object { $null -eq $_.seconds }).Count) { throw 'seconds' }
    if ($r.Steps[1].Failure -or -not $r.Steps[2].Failure.Cause -or -not $op.actions[2].error) { throw 'failure' }
    $true
}

Check 'run: added requirements are in the steps from the start' {
    $base = New-TestApp 'base'; $top = New-TestApp 'top' @('base')
    $Toolbox = New-AppSandbox $base, $top
    $first = @{ text = '' }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    function Install-CatalogApp { if (-not $first.text) { $first.text = Get-StepsText $Sync.Steps }; $false }
    $r = Invoke-Worker @(Step-Of 'install' $top)
    Assert-Text $first.text 'install:base=running install:top=pending'
    Assert-Text (Get-StepsText $r.Steps) 'install:base=failed install:top=failed'
    $why = $r.Steps[1].Failure
    $values = $why.Values
    Assert-Text (Get-Text $why.Cause @values) 'It needs BASE, which could not be installed.'
    $sum = Get-RunSummary -Operation (Get-Newest)
    $sum.State -eq 'failed' -and $sum.RetryCount -eq 2 -and $why.Message -eq 'needs BASE, which failed'
}

Check 'run: a cancel skips the rest, and the history can still retry it' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    function Install-CatalogApp { $Sync.Cancel = $true; $true }
    $a, $b = $Toolbox.Manifest.apps
    $r = Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'install' $b))
    Assert-Text (Get-StepsText $r.Steps) 'install:a=ok install:b=skipped[cancelled]'
    $op = Get-Newest
    if ($op.actions[1].status -ne 'skipped' -or $op.actions[1].reason) { throw 'the history changed' }
    foreach ($sum in (Get-RunSummary -Operation $op), (Get-RunSummary -Steps $r.Steps)) {
        Assert-Text "$($sum.State) $($sum.Ok) $($sum.Failed) $($sum.Skipped) $($sum.RetryCount)" 'cancelled 1 0 1 1'
    }
    $true
}

Check 'run: the restore point is the first step, before it exists' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $a = $Toolbox.Manifest.apps[0]
    $point = $Toolbox.Manifest.scripts[0]
    $seen = @{}
    function Invoke-Payload { $seen.text = Get-StepsText $Sync.Steps; Start-Sleep -Milliseconds 120; if ($mock.cancel) { $Sync.Cancel = $true }; if ($mock.fail) { throw 'is turned off' }; $true }
    foreach ($plan in @(Step-Of 'install' $a), @((Step-Of 'install' $a), (Step-Of 'script' $point))) {
        $r = Invoke-Worker $plan -RestorePoint
        Assert-Text $seen.text 'point:restore-point=running install:a=pending'
        Assert-Text (Get-StepsText $r.Steps) 'point:restore-point=ok install:a=ok'
        $op = Get-Newest
        if ($r.Steps[0].Name -ne 'Point' -or $op.pointSeconds -lt 0.1 -or $r.Steps[0].Seconds -ne $op.pointSeconds) { throw "point: $($op.pointSeconds)" }
        # Not a task of the plan, so in no count.
        foreach ($sum in (Get-RunSummary -Operation $op), (Get-RunSummary -Steps $r.Steps)) {
            Assert-Text "$($sum.State) $($sum.Ok) $($sum.Installed) $($sum.Scripts) $($sum.Point)" 'done 1 1 0 created'
        }
        if ((Get-RunSummary -Operation $op).Seconds -lt $op.pointSeconds) { throw 'the total lacks the point' }
    }
    # Asked for as a script only: a script of the plan like any other.
    $r = Invoke-Worker @(Step-Of 'script' $point)
    $sum = Get-RunSummary -Operation (Get-Newest)
    Assert-Text "$(Get-StepsText $r.Steps) $($sum.Scripts) $($sum.Point)" 'script:restore-point=ok 1 created'
    if ((Get-Newest).ContainsKey('pointSeconds')) { throw 'pointSeconds without a point' }

    $mock.cancel = $true
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    Assert-Text "$(Get-StepsText $r.Steps) '$($r.OperationId)'" "point:restore-point=ok install:a=skipped[cancelled] ''"
    $mock.cancel = $false; $mock.fail = $true
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    Assert-Text "$(Get-StepsText $r.Steps) '$($r.OperationId)'" "point:restore-point=failed install:a=pending ''"
    $why = $r.Steps[0].Failure
    $sum = Get-RunSummary -Steps $r.Steps
    $why.Cause -eq $FailureTexts.point[0] -and $why.Message -eq 'is turned off' -and $sum.State -eq 'failed' -and
    $sum.Point -eq 'none' -and $sum.Failed -eq 1 -and $sum.RetryCount -eq 0
}

Check 'run: a dry run shows its steps and claims nothing' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $Toolbox.DryRun = $true
    $a, $b = $Toolbox.Manifest.apps
    $r = Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'install' $b), (Step-Of 'script' $Toolbox.Manifest.scripts[0])) -RestorePoint
    Assert-Text (Get-StepsText $r.Steps) 'point:restore-point=skipped[dry run] install:a=skipped[dry run] install:b=skipped[installed]'
    $sum = Get-RunSummary -Steps $r.Steps
    Assert-Text "$($sum.State) $($sum.Ok) $($sum.Skipped) $($sum.Point) $($sum.RetryCount)" 'done 0 2 none 0'
    -not $ran.Count -and -not $r.OperationId
}

Check 'run: restore and retry have steps too' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'V' 'DWord' 1
        $tweak = New-RegTweak 'steps' $key @{ V = 2 }
        $Toolbox.Manifest = @{ apps = @(); tweaks = @($tweak); scripts = @(@{ id = 's'; name = 'S'; run = 'payloads/none.ps1' }) }
        function Invoke-Payload { throw 'wsl.exe failed (exit 5)' }
        $r = Invoke-Worker @((Step-Of 'tweak' $tweak), (Step-Of 'script' $Toolbox.Manifest.scripts[0]))
        $x = Get-Newest
        Assert-Text (Get-StepsText $r.Steps) 'tweak:steps=ok script:s=failed'
        # Any tool may use 5 for something of its own.
        Assert-Text "$($r.Steps[1].Failure.Code) | $($r.Steps[1].Failure.Cause)" "wsl exit 5 | $($FailureTexts.tool[0])"
        Assert-Text "$($x.actions[1].exitCode) $($x.actions[1].source) $($x.actions[1].error)" '5 wsl wsl.exe failed (exit 5)'
        if ($r.Log -notmatch 'S : wsl\.exe failed \(exit 5\)' -or $r.Log -notmatch '\(wsl exit 5\)') { throw $r.Log }
        $sum = Get-RunSummary -Operation $x
        Assert-Text "$($sum.State) $($sum.Ok) $($sum.Tweaks) $($sum.Failed) $($sum.RetryCount)" 'warnings 1 1 1 1'

        $r = Invoke-Worker -Restore $x.id
        Assert-Text (Get-StepsText $r.Steps) 'revert:steps=ok'
        $sum = Get-RunSummary -Operation (Get-Newest)
        Assert-Text "$($sum.State) $($sum.Tweaks) $($sum.RetryCount)" 'done 1 0'

        $Toolbox.Manifest.scripts = @()
        $r = Invoke-Worker -Retry $x.id
        Assert-Text (Get-StepsText $r.Steps) 'script:s=failed'
        $r.OperationId -eq (Get-Newest).id -and $r.Steps[0].Failure.Cause -eq $FailureTexts.gone[0]
    } finally { Remove-TestKey $key }
}

Check 'run: two failing sources, and nothing leaks into the next step' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'
    $a.fix = 'help'
    $Toolbox = New-AppSandbox $a, $b
    . $SourceMocks
    $tool.winget = New-FakeTool 'winget' -1978335226 @('Found A', 'Installer failed with exit code: 1603', 'Installer log is available at: C:\x\y.log')
    $tool.choco = New-FakeTool 'choco' 1 @('Failures', ' - a (exited 1) - Error while running', '100%%')
    $r = Invoke-Worker @(Step-Of 'install' $a)
    $action = (Get-Newest).actions[0]
    Assert-Text "$($action.source) $($action.exitCode) $($action.installerCode)" 'winget -1978335226 1603'
    Assert-Text $action.error ('winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED), installer exit 1603: Installer failed with exit code: 1603; ' +
        'choco exit 1: - a (exited 1) - Error while running')
    foreach ($why in $r.Steps[0].Failure, (Get-FailureInfo $action)) {
        Assert-Text "$($why.Code) | $($why.Cause) | $($why.Fix)" ('winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED), installer exit 1603 | ' +
            "$($FailureTexts.installer[0]) | help")
    }
    if ($r.Log -notmatch 'every source exhausted' -or $r.Log -notmatch 'ended with an error\. \(winget 0x8A150006') { throw $r.Log }

    # The second source knows better than the first.
    $tool.choco = New-FakeTool 'choco' 1618
    [void](Invoke-Worker @(Step-Of 'install' $a))
    $why = Get-FailureInfo (Get-Newest).actions[0]
    Assert-Text "$($why.Code) | $($why.Cause)" "choco exit 1618 | $($FailureTexts.busy[0])"
    # The first one ran, the second one is not there.
    $tool.choco = $null
    [void](Invoke-Worker @(Step-Of 'install' $a))
    $action = (Get-Newest).actions[0]
    Assert-Text (Get-FailureInfo $action).Cause $FailureTexts.installer[0]
    if ($action.error -notmatch 'choco: choco is not available$') { throw $action.error }
    # The other way round: the message of one source is not the cause of the other.
    $tool.winget = $null; $tool.choco = New-FakeTool 'choco' 1
    [void](Invoke-Worker @(Step-Of 'install' $a))
    $why = Get-FailureInfo (Get-Newest).actions[0]
    Assert-Text "$($why.Code) | $($why.Cause)" "choco exit 1 | $($FailureTexts.tool[0])"
    $tool.choco = $null
    [void](Invoke-Worker @(Step-Of 'install' $a))
    $why = Get-FailureInfo (Get-Newest).actions[0]
    $values = $why.Values
    Assert-Text (Get-Text $why.Cause @values) 'winget is not available on this PC.'

    # a fails, b works through the second source.
    $tool.winget = New-FakeTool 'winget' -1978335212 'No package found'
    $tool.choco = New-FakeTool 'choco' 0
    Set-Content -LiteralPath $tool.choco -Encoding ASCII -Value '@if "%1"=="a" exit 740', '@exit 0'
    $r = Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'install' $b))
    $op = Get-Newest
    Assert-Text (@($op.actions | ForEach-Object { "$($_.status) $($_.source) $($_.exitCode) '$($_.error)'" }) -join ' | ') (
        "failed winget -1978335212 'winget 0x8A150014 (NO_APPLICATIONS_FOUND): No package found; choco exit 740: no message' | ok choco 0 ''")
    # Outside of a step nothing is collected.
    Start-Attempt 'winget'; Set-AttemptResult 5 'x'; Set-AttemptError 'x'
    $null -eq $StepAttempts
}

Check 'run: errors that are thrown keep their kind' {
    $a = New-TestApp 'a'
    $a.install = @(@{ type = 'download'; url = 'http://127.0.0.1:9/x.msi' })
    $Toolbox = New-AppSandbox $a
    . $SourceMocks
    $mock = @{ throw = { } }
    function Invoke-WebRequest { & $mock.throw }
    function Set-CatalogTweak { & $mock.throw }
    function Invoke-CatalogScript { & $mock.throw }
    $tweak = Step-Of 'tweak' @{ id = 't'; name = 'T' }
    $cases = @(
        @((Step-Of 'install' $a), { throw (New-Object Net.WebException 'x', ([Net.WebExceptionStatus]::NameResolutionFailure)) }, 'network'),
        @((Step-Of 'install' $a), { throw (New-Object Net.WebException 'x', ([Net.WebExceptionStatus]::ProtocolError)) }, 'server'),
        @($tweak, { throw (New-Object Security.SecurityException 'x') }, 'access'),
        @($tweak, { throw (New-Object InvalidOperationException 'x', (New-Object UnauthorizedAccessException)) }, 'access'),
        @($tweak, { throw "a : $((New-Object ComponentModel.Win32Exception 5).Message); b : other" }, 'access'),
        @($tweak, { throw (New-Object ComponentModel.Win32Exception 112) }, 'disk'),
        @($tweak, { throw 'HKCU:\x changed since' }, 'changed'),
        @($tweak, { throw 'Backup for t lacks HKCU:\x. Undo the old tweak before reapplying.' }, 'oldbackup'),
        @((Step-Of 'script' @{ id = 's'; name = 'S' }), { throw 'payloads/s.ps1 does not match this Toolbox build (hash mismatch). Nothing was run.' }, 'payload'),
        @((Step-Of 'script' @{ id = 's'; name = 'S' }), { throw 'winget unavailable' }, 'nomanager'),
        @((Step-Of 'script' @{ id = 's'; name = 'S' }), { throw 'C:\x y\winget.exe failed (exit -1978335188)' }, 'updateall'),
        @((Step-Of 'script' @{ id = 's'; name = 'S' }), { throw 'something new' }, 'unknown'))
    foreach ($case in $cases) {
        $mock.throw = $case[1]
        [void](Invoke-Worker @($case[0]))
        $action = (Get-Newest).actions[0]
        $why = Get-FailureInfo $action
        if ($why.Cause -ne $FailureTexts[$case[2]][0]) { throw "$($case[1]) -> $($why.Cause) / $($action | ConvertTo-Json -Compress)" }
        if (-not $action.error -or $why.Message -ne $action.error -or $why.Fix) { throw "message of $($case[2])" }
    }
    # The history itself cannot be written.
    function Save-Operation { throw 'disk full' }
    $r = Invoke-Worker @($tweak)
    $r.Steps[0].Failure.Cause -eq $FailureTexts.history[0] -and $r.OperationId -eq $null
}

Check 'run: exit codes and their causes' {
    $cases = @(
        @('winget', -1978335226, 'installer', 'winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)'),
        @('winget', -1978335216, 'unsuitable', 'winget 0x8A150010 (NO_APPLICABLE_INSTALLER)'),
        @('winget', -1978335215, 'hash', 'winget 0x8A150011 (INSTALLER_HASH_MISMATCH)'),
        @('winget', -1978335212, 'notfound', 'winget 0x8A150014 (NO_APPLICATIONS_FOUND)'),
        @('winget', -1978335224, 'download', 'winget 0x8A150008 (DOWNLOAD_FAILED)'),
        @('winget', -1978335163, 'source', 'winget 0x8A150045 (SOURCE_OPEN_FAILED)'),
        @('winget', -1978334969, 'network', 'winget 0x8A150107 (INSTALL_NO_NETWORK)'),
        @('winget', -2147012889, 'network', 'winget 0x80072EE7'),
        @('winget', -2147024891, 'access', 'winget 0x80070005'),
        @('winget', -1978335174, 'policy', 'winget 0x8A15003A (BLOCKED_BY_POLICY)'),
        @('winget', -1978334961, 'policy', 'winget 0x8A15010F (INSTALL_BLOCKED_BY_POLICY)'),
        @('winget', -1978334966, 'restart', 'winget 0x8A15010A (INSTALL_REBOOT_REQUIRED_FOR_INSTALL)'),
        @('winget', -1978334974, 'busy', 'winget 0x8A150102 (INSTALL_INSTALL_IN_PROGRESS)'),
        @('winget', -1978334971, 'disk', 'winget 0x8A150105 (INSTALL_DISK_FULL)'),
        @('winget', -1978334964, 'cancelled', 'winget 0x8A15010C (INSTALL_CANCELLED_BY_USER)'),
        @('winget', -1978334975, 'inuse', 'winget 0x8A150101 (INSTALL_PACKAGE_IN_USE)'),
        @('winget', -1978335231, 'tool', 'winget 0x8A150001 (INTERNAL_ERROR)'),
        @('winget', -1978335199, 'tool', 'winget 0x8A150021'),
        @('choco', 1, 'tool', 'choco exit 1'),
        @('choco', -1, 'tool', 'choco exit -1'),
        @('choco', 1603, 'installer', 'choco exit 1603'),
        @('download', 1618, 'busy', 'download exit 1618'),
        @('download', 1602, 'cancelled', 'download exit 1602'),
        @('choco', 1638, 'version', 'choco exit 1638'),
        @('download', 5, 'denied', 'download exit 5'),
        @('download', 740, 'admin', 'download exit 740'),
        @('choco', 112, 'disk', 'choco exit 112'),
        @('scoop', 5, 'tool', 'scoop exit 5'))
    foreach ($case in $cases) {
        $why = Get-FailureInfo (New-FailedAction @{ source = $case[0]; exitCode = $case[1]; error = 'x' })
        Assert-Text "$($why.Code) | $($why.Cause)" "$($case[3]) | $($FailureTexts[$case[2]][0])"
    }
    $why = Get-FailureInfo (New-FailedAction @{ kind = 'uninstall'; source = 'choco'; exitCode = 1603; error = 'x'; item = @{ id = 'a'; fix = 'help' } })
    Assert-Text "$($why.Cause)$($why.Fix)" $FailureTexts.uninstaller[0]
    # A restart to finish is no reason to fail, and never a cause.
    foreach ($code in 3010, 1641) { if ($InstallerErrors[$code]) { throw "$code is an error" } }
    # Every key leads to a text, and the texts are plain keys for a translation.
    foreach ($key in @($WingetErrors.Values | ForEach-Object { $_[1] }) + @($InstallerErrors.Values)) {
        if ($key -and -not $FailureTexts[$key]) { throw "no text for $key" }
    }
    foreach ($key in $FailureTexts.Keys) {
        if (@($FailureTexts[$key]).Count -ne 2 -or "$($FailureTexts[$key])" -match '[^\x20-\x7E]' -or $FailureTexts[$key][1] -match '[{}]') { throw "text $key" }
    }
    $true
}

Check 'run: what counts as the reason in the output of a tool' {
    $StepAttempts = New-Object Collections.ArrayList
    foreach ($case in @(
        @(-1978335226, "A`r`nInstaller failed with exit code: 0x80070643 : Fatal error during installation.`r`nLog: C:\a.log", 'Installer failed with exit code: 0x80070643 : Fatal error during installation.', -2147023293),
        @(-1978335226, "Le programme a echoue avec le code : 1618`n", 'Le programme a echoue avec le code : 1618', 1618),
        @(-1978335215, "Installer hash does not match: 12`r  - `r 50%", 'Installer hash does not match: 12', $null),
        @(1, '', '', $null))) {
        Start-Attempt 'winget'
        Set-AttemptResult $case[0] $case[1]
        Assert-Text "$($StepAttempts[-1].Line) | $($StepAttempts[-1].InstallerCode)" "$($case[2]) | $($case[3])"
    }
    Get-InstallerKey -2147023293 | ForEach-Object { Assert-Text $_ 'installer' }
    $true
}

Check 'run: entries of an older Toolbox give a sensible result' {
    # No source, exit code or seconds; a failed provider left no message at all.
    $cases = @(
        @{ error = '' }, 'unrecorded', '',
        @{ error = 'interrupted' }, 'interrupted', '',
        @{ error = 'it is no longer in the catalog' }, 'gone', '',
        @{ kind = 'tweak'; error = 'Requested registry access is not allowed.' }, 'access', '',
        @{ kind = 'script'; error = 'dism.exe failed (exit 87)' }, 'tool', 'dism exit 87',
        @{ kind = 'script'; error = 'nope'; item = @{ id = 'restore-point' } }, 'point', '')
    for ($i = 0; $i -lt $cases.Count; $i += 3) {
        $why = Get-FailureInfo (New-FailedAction $cases[$i])
        Assert-Text "$($why.Cause) $($why.Code)" "$($FailureTexts[$cases[$i + 1]][0]) $($cases[$i + 2])"
    }
    if (Get-FailureInfo (New-FailedAction @{ status = 'ok' })) { throw 'a cause for a success' }
    $Toolbox = New-Sandbox
    $op = New-Operation -Kind 'run' -Title 'Old' -Plan @(
        (Step-Of 'install' @{ id = 'a'; name = 'A' }), (Step-Of 'update' @{ id = 'b'; name = 'B' }), (Step-Of 'uninstall' @{ id = 'c'; name = 'C' }),
        (Step-Of 'untweak' @{ id = 'd'; name = 'D' }), (Step-Of 'script' @{ id = 'e'; name = 'E' }), (Step-Of 'install' @{ id = 'f'; name = 'F' }),
        (Step-Of 'install' @{ id = 'g'; name = 'G' }))
    $op.status = 'failed'; $op.started = '2026-01-01T10:00:00.0000000Z'; $op.finished = '2026-01-01T10:04:49.0000000Z'
    foreach ($action in $op.actions) { $action.status = 'ok' }
    $op.actions[0].reboot = $true
    $op.actions[5].status = 'skipped'; $op.actions[5].reason = 'installed'
    $op.actions[6].status = 'failed'
    Save-Operation $op
    $sum = Get-RunSummary -Operation (Read-Operation $op.id)
    Assert-Text ('{0} {1} {2} {3} / {4} {5} {6} {7} {8} / {9} {10} {11} {12}' -f $sum.State, $sum.Ok, $sum.Failed, $sum.Skipped, $sum.Installed, $sum.Updated,
        $sum.Uninstalled, $sum.Tweaks, $sum.Scripts, $sum.Seconds, $sum.Point, ($sum.Restart -join ','), $sum.RetryCount) 'warnings 5 1 1 / 1 1 1 1 1 / 289 none A 1'
    # Already in place is no warning; a run that died is.
    $op.actions[6].status = 'ok'; $op.status = 'done'
    if ((Get-RunSummary -Operation $op).State -ne 'done') { throw 'skipped is a warning' }
    $op.status = 'interrupted'
    (Get-RunSummary -Operation $op).State -eq 'failed'
}

# --- settings of the window, as options of a run -------------------------------

function New-CountedTool {
    # Writes a line into calls.txt at every start. Fails with -ExitCode so many times, then works.
    param([string] $Name, [int] $ExitCode, [int] $Failures = 99)
    $path = New-FakeTool $Name 0
    Set-Content -LiteralPath $path -Encoding ASCII -Value @(
        '@echo off', 'echo %*>>"%~dp0calls.txt"', 'for /f %%n in (''%SystemRoot%\System32\find.exe /c /v "" ^< "%~dp0calls.txt"'') do set n=%%n',
        "if %n% GTR $Failures exit 0", 'echo Something went wrong', "exit $ExitCode")
    $path
}

function Get-Calls { param([string] $Tool) $file = Join-Path (Split-Path $Tool) 'calls.txt'; if (Test-Path $file) { @(Get-Content $file).Count } else { 0 } }

Check 'run: a passing cause is tried again, as often as the settings say' {
    $a = New-TestApp 'a'
    $Toolbox = New-AppSandbox $a
    . $SourceMocks
    $network = -1978334969; $hash = -1978335215; $busy = -1978334974
    # exit code, failures, retries -> calls, status, retries in the record
    foreach ($case in @(
        @($network, 1, 1, '2 ok 1'), @($network, 1, 0, '1 failed '), @($network, 99, 2, '3 failed 2'), @($network, 2, 2, '3 ok 2'),
        @($busy, 1, 1, '2 ok 1'), @($hash, 1, 2, '1 failed '), @($network, 1, $null, '1 failed '))) {
        $tool.winget = New-CountedTool 'winget' $case[0] $case[1]
        $RunOptions = if ($null -ne $case[2]) { @{ Retries = $case[2]; Wait = 0 } }   # the console passes none
        $r = Invoke-Worker @(Step-Of 'install' $a)
        $record = (Get-Newest).actions[0]
        Assert-Text "$(Get-Calls $tool.winget) $($record.status) $($record.retries)" $case[3]
        if ([int]$record.retries -ne $r.Steps[0].Retries) { throw 'the live step says something else' }
        if ($record.retries -and $r.Log -notmatch "Trying again in 0 s \(1 of $($case[2])\)") { throw $r.Log }
        # The record is about the last try only.
        if ($record.status -eq 'failed' -and @([regex]::Matches($record.error, 'winget 0x')).Count -ne 1) { throw $record.error }
        if ($r.Failed -ne [int]($record.status -eq 'failed')) { throw "counted $($r.Failed) times" }
    }
    # An update and an uninstall too.
    $RunOptions = @{ Retries = 1; Wait = 0 }
    foreach ($kind in 'update', 'uninstall') {
        $tool.winget = New-CountedTool 'winget' $busy 1
        [void](Invoke-Worker @(Step-Of $kind $a))
        Assert-Text "$kind $(Get-Calls $tool.winget) $((Get-Newest).actions[0].status)" "$kind 2 ok"
    }
    # The wait: longer each time, and longest for another installation. A cancel ends it.
    $slept = @{ n = 0 }
    function Start-Sleep { $slept.n++; $Sync.Cancel = $true }
    $RunOptions = @{ Retries = 2; Wait = 10 }
    foreach ($case in @(@($network, 10), @($busy, 30))) {
        $tool.winget = New-CountedTool 'winget' $case[0]
        $r = Invoke-Worker @(Step-Of 'install' $a)
        if ($r.Log -notmatch "Trying again in $($case[1]) s \(1 of 2\)") { throw $r.Log }
        $record = (Get-Newest).actions[0]
        Assert-Text "$(Get-Calls $tool.winget) $($record.status) $($record.retries)" '1 failed '
        if (-not (Get-FailureInfo $record).Code) { throw 'the cause was lost' }
    }
    $slept.n -eq 2
}

Check 'run: tweaks, scripts and the restore point are never tried again' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $calls = @{ n = 0 }
    function Invoke-Payload { $calls.n++; throw (New-Object Net.WebException 'x', ([Net.WebExceptionStatus]::NameResolutionFailure)) }
    function Set-CatalogTweak { $calls.n++; throw (New-Object Net.WebException 'x', ([Net.WebExceptionStatus]::NameResolutionFailure)) }
    $RunOptions = @{ Retries = 2; Wait = 0 }
    [void](Invoke-Worker @((Step-Of 'script' @{ id = 's'; name = 'S'; run = 'payloads/s.ps1' }), (Step-Of 'tweak' @{ id = 't'; name = 'T' })))
    if ($calls.n -ne 2) { throw "$($calls.n) calls" }
    if (@((Get-Newest).actions | Where-Object { $_.retries -or $_.status -ne 'failed' }).Count) { throw 'records' }
    [void](Invoke-Worker @(Step-Of 'install' $Toolbox.Manifest.apps[0]) -RestorePoint)
    $calls.n -eq 3
}

Check 'run: the preferred package manager goes first, the other one is the fallback' {
    $types = { param($App, $Manager) @(Get-InstallSteps $App $Manager | ForEach-Object { $_.type }) -join ' ' }
    $app = @{ install = @(@{ type = 'download' }, @{ type = 'winget' }, @{ type = 'scoop' }, @{ type = 'choco' }) }
    Assert-Text (& $types $app 'choco') 'download choco scoop winget'
    Assert-Text (& $types $app 'winget') 'download winget scoop choco'
    Assert-Text (& $types $app '') 'download winget scoop choco'
    Assert-Text (& $types @{ install = @(@{ type = 'winget' }) } 'choco') 'winget'
    if (@(Get-InstallSteps @{} 'choco').Count) { throw 'steps out of nothing' }

    $a = New-TestApp 'a'
    $Toolbox = New-AppSandbox $a
    . $SourceMocks
    function Uninstall-ViaChoco { param($Id) (Invoke-Cli -FilePath $tool.choco -Arguments $Id).Success }
    foreach ($case in @(@('choco', 0, 'choco 0 1'), @('choco', 1, 'winget 1 1'), @('winget', 0, 'winget 1 0'), @($null, 0, 'winget 1 0'))) {
        foreach ($kind in 'install', 'uninstall') {
            $tool.winget = New-CountedTool 'winget' 0 0
            $tool.choco = New-CountedTool 'choco' $case[1] $(if ($case[1]) { 99 } else { 0 })
            $RunOptions = if ($case[0]) { @{ Manager = $case[0] } }
            [void](Invoke-Worker @(Step-Of $kind $a))
            $record = (Get-Newest).actions[0]
            Assert-Text "$($record.source) $(Get-Calls $tool.winget) $(Get-Calls $tool.choco)" $case[2]
            if ($record.status -ne 'ok') { throw "$kind $($record.error)" }
        }
    }
    $true
}

Check 'run: without automatic dependencies a missing one stops the app' {
    $base = New-TestApp 'base'; $top = New-TestApp 'top' @('base')
    $Toolbox = New-AppSandbox $base, $top
    $calls = New-Object Collections.ArrayList
    $world = @{ base = $false; top = $false }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Install-CatalogApp { param($App) [void]$calls.Add($App.id); $true }
    $RunOptions = @{ AddNeeds = $false }
    $r = Invoke-Worker @(Step-Of 'install' $top)
    if ($calls.Count -or $r.Steps.Count -ne 1) { throw "installed: $calls" }
    $why = Get-FailureInfo (Get-Newest).actions[0]
    $values = $why.Values
    Assert-Text (Get-Text $why.Cause @values) 'It needs BASE, which is not installed.'
    # In the plan it still goes first; there or not certain, it is no obstacle.
    [void](Invoke-Worker @((Step-Of 'install' $top), (Step-Of 'install' $base)))
    Assert-Text "$calls" 'base top'
    foreach ($state in $true, $null) { $calls.Clear(); $world.base = $state; [void](Invoke-Worker @(Step-Of 'install' $top)); Assert-Text "$calls" 'top' }
    $calls.Clear(); $world.base = $false; $RunOptions = @{ AddNeeds = $true }
    [void](Invoke-Worker @(Step-Of 'install' $top))
    "$calls" -eq 'base top'
}

Check 'run: the diagnostic mode logs the command and all that it printed' {
    $a = New-TestApp 'a'
    $Toolbox = New-AppSandbox $a
    . $SourceMocks
    $tool.winget = New-FakeTool 'winget' 0 (@(1..20 | ForEach-Object { "Line $_ of the output" }) + '-', '10 MB / 55 MB', 'xx  40%%')
    $lines = { param($Log) @([regex]::Matches($Log, 'Line \d+ of')).Count }
    $r = Invoke-Worker @(Step-Of 'install' $a)
    if ((& $lines $r.Log) -ge 13 -or $r.Log -match 'exit code|install --id') { throw $r.Log }
    $RunOptions = @{ Detail = $true }
    $r = Invoke-Worker @(Step-Of 'install' $a)
    if ((& $lines $r.Log) -ne 20 -or $r.Log -match '55 MB|40%') { throw $r.Log }
    if ($r.Log -notmatch '> .+winget\.cmd install --id Test\.a --exact' -or $r.Log -notmatch 'exit code 0 after [\d.,]+ s') { throw $r.Log }
    $true
}

Check 'run: the options reach the real runspace' {
    $base = New-TestApp '_zzbase'; $top = New-TestApp '_zztop' @('_zzbase')
    $own = @{ id = '_zzown'; name = '_ZZOWN'; install = @(@{ type = 'script'; path = 'payloads/_none.ps1' }) }
    $Toolbox = New-AppSandbox $base, $top, $own
    function Start-InstallerGuard { }   # the real one writes to HKLM
    if (-not (Start-ToolboxPlan -Plan @((Step-Of 'install' $top), (Step-Of 'install' $own)) -Options @{ Manager = 'choco'; AddNeeds = $false; Retries = 2; Wait = 0; Detail = $true })) { throw 'refused' }
    if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
    $Sync.Shell.Dispose(); $Sync.Shell = $null
    $line = ''; $log = @(while ($Sync.LogQueue.TryDequeue([ref]$line)) { $line }) -join "`n"
    if ($log -match 'is not recognized|Worker failed') { throw $log }
    Assert-Text (Get-StepsText $Sync.Steps) 'install:_zztop=failed install:_zzown=failed'
    (Get-Newest).actions[0].error -eq 'needs _ZZBASE, which is not installed'
}

Check 'run: the real runspace fills the steps and is reset by the next run' {
    $Toolbox = New-Sandbox
    $Toolbox.Manifest = @{ apps = @(); tweaks = @(); scripts = @() }
    function Start-InstallerGuard { }   # the real one writes to HKLM
    $a = @{ id = 'a'; name = 'A'; run = 'payloads/_none.ps1' }
    if (-not (Start-ToolboxPlan -Plan @((Step-Of 'script' $a), (Step-Of 'untweak' @{ id = '_never'; name = 'N' })))) { throw 'refused' }
    if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
    $Sync.Shell.Dispose(); $Sync.Shell = $null
    $line = ''; $log = @(while ($Sync.LogQueue.TryDequeue([ref]$line)) { $line })
    Assert-Text (Get-StepsText $Sync.Steps) 'script:a=failed untweak:_never=ok'
    if ($Sync.OperationId -ne (Get-Newest).id -or -not $Sync.Steps[0].Failure.Cause -or $log -match 'Worker failed') { throw ($log -join ' / ') }
    # The next run starts without them, before its plan is known.
    $mutex = New-ToolboxMutex
    [void](Enter-ToolboxMutex $mutex)
    try {
        [void](Start-ToolboxPlan -Plan @(Step-Of 'script' $a))
        if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
    } finally { $mutex.ReleaseMutex(); $mutex.Dispose(); $Sync.Error = '' }
    $Sync.Shell.Dispose(); $Sync.Shell = $null
    while ($Sync.LogQueue.TryDequeue([ref]$line)) { }
    @($Sync.Steps).Count -eq 0 -and $Sync.OperationId -eq ''
}

Check 'run: numbers no exit code can be, and what a crash leaves behind' {
    # A damaged history file, or a size in the output of a tool.
    foreach ($source in 'winget', 'choco') {
        foreach ($code in 9999999999, 'abc', '99999999999999999999', 1.5, $true) {
            $why = Get-FailureInfo (New-FailedAction @{ source = $source; exitCode = $code; installerCode = $code; error = 'x {0} }' })
            if (-not $why.Cause -or $why.Code) { throw "$source $code : $($why.Code)" }
            [void](Get-FailureLine $why)
        }
    }
    Assert-Text (Get-FailureInfo (New-FailedAction @{ source = 'winget'; exitCode = 2316632070 })).Code 'winget 0x8A150006 (SHELLEXEC_INSTALL_FAILED)'
    [void](Get-FailureInfo (New-FailedAction @{ error = 'x.exe failed (exit 9999999999)' }))
    $StepAttempts = New-Object Collections.ArrayList
    Start-Attempt 'winget'
    Set-AttemptResult ([int]-1978335226) "Total size: 9999999999`nInstaller failed with exit code: 1603"
    Assert-Text "$($StepAttempts[0].ExitCode) $($StepAttempts[0].InstallerCode)" '-1978335226 1603'

    # A restore has no retry, neither live nor in the history.
    if ((Get-RunSummary -Steps @(@{ Kind = 'revert'; Id = 't'; Status = 'failed' })).RetryCount) { throw 'a restore offers a retry' }

    $Toolbox = New-PointSandbox
    . $PointMocks
    function Set-RecordResult { throw 'crash' }
    $r = Invoke-Worker @((Step-Of 'install' $Toolbox.Manifest.apps[0]), (Step-Of 'install' $Toolbox.Manifest.apps[1]))
    $op = Get-Newest
    if (@($op.actions | Where-Object { $_.status -in 'running', 'pending' }).Count) { throw 'a step is left running' }
    $r.Failed -and (Get-RunSummary -Operation $op).Failed -eq (Get-HistorySummary -Operation $op -Preview @()).Failed
}

Check 'run: the state of the power plan is read in the runspace of the window' {
    $tweak = @($Toolbox.Manifest.tweaks | Where-Object { $_.detect.powerplan })[0]
    $Toolbox = @{ Manifest = @{ tweaks = @($tweak) } }
    $query = Start-TweakQuery
    try {
        if (-not $query.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'timed out' }
        $state = $query.State.Found[[string]$tweak.id]
    } finally { $query.Shell.Dispose() }
    $state -and $state -eq (Get-TweakState $tweak)
}

Check 'run: the console history names the cause' {
    $Toolbox = New-Sandbox
    $op = New-Operation -Kind 'run' -Title 'Two' -Plan @((Step-Of 'install' @{ id = 'a'; name = 'A' }), (Step-Of 'install' @{ id = 'b'; name = 'B' }))
    $op.status = 'failed'
    foreach ($action in $op.actions) { $action.status = 'failed'; $action.error = 'x'; $action.source = 'choco'; $action.exitCode = 1618 }
    Save-Operation $op
    $lines = New-Object Collections.ArrayList
    function Write-Console { param($Level, $Text) [void]$lines.Add($Text) }
    [void](Show-ToolboxHistory)
    Assert-Text $lines[1] '  A: Another installation was running. (choco exit 1618)  and 1 more'
    $true
}

# --- what an app that stays still needs ------------------------------------------

# Mocks, in the scope of each check: $world is what is on the PC, $fail says which
# uninstalls return false, 'throw' instead, and 'gone' fails but removes the app.
$UninstallMocks = {
    $world = @{}
    $fail = @{}
    $calls = New-Object Collections.ArrayList
    $looks = @{ n = 0 }
    function Get-DetectedState { param($Apps) $looks.n++; , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Install-CatalogApp { param($App) $world[$App.id] = $true; $true }
    function Uninstall-CatalogApp {
        param($App)
        [void]$calls.Add($App.id)
        if ($fail[$App.id] -eq 'throw') { throw 'the uninstaller broke' }
        if ($fail[$App.id] -eq 'gone') { $world[$App.id] = $false }
        if ($fail[$App.id]) { return $false }
        $world[$App.id] = $false
        $true
    }
}

function New-UninstallSandbox {
    # top needs mid, mid needs base; other stands alone.
    $apps = (New-TestApp 'base'), (New-TestApp 'mid' @('base')), (New-TestApp 'top' @('mid')), (New-TestApp 'other')
    New-AppSandbox $apps
}

function Invoke-Uninstall {
    param([string[]] $Ids)
    foreach ($app in $Toolbox.Manifest.apps) { $world[$app.id] = $true }
    $calls.Clear()
    Invoke-Worker @($Ids | ForEach-Object { $id = $_; Step-Of 'uninstall' @($Toolbox.Manifest.apps | Where-Object { $_.id -eq $id })[0] })
}

Check 'run: what a failed uninstall still needs is kept, the rest goes' {
    $Toolbox = New-UninstallSandbox
    . $UninstallMocks
    foreach ($mode in 'false', 'throw') {
        $fail.top = $mode
        $r = Invoke-Uninstall 'top', 'mid', 'base', 'other'
        Assert-Text "$calls" 'top other'
        Assert-Text (Get-StepsText $r.Steps) 'uninstall:top=failed uninstall:mid=skipped[needed] uninstall:base=skipped[needed] uninstall:other=ok'
        $op = Get-Newest
        # The history and the live steps name the app that failed, also two steps away.
        Assert-Text (@($op.actions[1, 2] | ForEach-Object { "$($_.status) $($_.reason) $($_.neededBy.id) $($_.neededBy.name)" }) -join '; ') 'skipped needed top TOP; skipped needed top TOP'
        Assert-Text "$($r.Steps[1].NeededBy.id) $($r.Steps[2].NeededBy.name)" 'top TOP'
        if ($r.Failed -ne 1 -or $r.Log -notmatch 'MID was kept: TOP could not be uninstalled and still needs it' -or $r.Log -notmatch 'warn\|\S+ BASE was kept') { throw $r.Log }
        foreach ($sum in (Get-RunSummary -Operation $op), (Get-RunSummary -Steps $r.Steps)) {
            Assert-Text "$($sum.State) $($sum.Ok) $($sum.Failed) $($sum.Skipped) $($sum.RetryCount)" 'warnings 1 1 2 3'
        }
    }
    # The app in between is not in the plan.
    $r = Invoke-Uninstall 'top', 'base'
    Assert-Text "$(Get-StepsText $r.Steps) / $calls" 'uninstall:top=failed uninstall:base=skipped[needed] / top'
    # The one in the middle fails: what is above it has gone, what is below stays.
    $fail.top = $null; $fail.mid = 'false'
    $r = Invoke-Uninstall 'top', 'mid', 'base'
    Assert-Text "$(Get-StepsText $r.Steps) / $($r.Steps[2].NeededBy.id)" 'uninstall:top=ok uninstall:mid=failed uninstall:base=skipped[needed] / mid'
    $true
}

Check 'run: a failed uninstall keeps nothing for an app that is certainly gone' {
    $Toolbox = New-UninstallSandbox
    . $UninstallMocks
    $fail.top = 'gone'
    $r = Invoke-Uninstall 'top', 'mid', 'base'
    Assert-Text "$(Get-StepsText $r.Steps) / $calls" 'uninstall:top=failed uninstall:mid=ok uninstall:base=ok / top mid base'
    if ($r.Log -match 'TOP is installed and needs') { throw $r.Log }
    # One look before, one after the failure, one at the end.
    Assert-Text "$($looks.n)" '3'
    # Nothing later depends on it: no extra look.
    $looks.n = 0; $fail.top = 'false'
    [void](Invoke-Uninstall 'top', 'other')
    Assert-Text "$($looks.n) $calls" '2 top other'
    # It cannot be told whether it is still there: keep what it needs.
    $fail.top = 'false'
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { if ($calls.Count) { $null } else { $true } }) }
    $r = Invoke-Uninstall 'top', 'mid'
    Assert-Text "$(Get-StepsText $r.Steps) / $calls" 'uninstall:top=failed uninstall:mid=skipped[needed] / top'
    $true
}

Check 'run: a retry takes what was kept along, users first' {
    $Toolbox = New-UninstallSandbox
    . $UninstallMocks
    $fail.top = 'false'
    [void](Invoke-Uninstall 'top', 'mid', 'base', 'other')
    $first = Get-Newest
    Assert-Text (@(Get-RetryActions $first | ForEach-Object { $_.item.id }) -join ' ') 'top mid base'
    $fail.top = $null; $calls.Clear()
    $r = Invoke-Worker -Retry $first.id
    Assert-Text "$(Get-StepsText $r.Steps) / $calls" 'uninstall:top=ok uninstall:mid=ok uninstall:base=ok / top mid base'
    $true
}

Check 'run: a restore keeps what is still needed, and can take it out later' {
    $Toolbox = New-UninstallSandbox
    . $UninstallMocks
    foreach ($app in $Toolbox.Manifest.apps) { $world[$app.id] = $false }
    $base, $mid, $top = $Toolbox.Manifest.apps[0..2]
    [void](Invoke-Worker @((Step-Of 'install' $base), (Step-Of 'install' $mid), (Step-Of 'install' $top)))
    $run = Get-Newest
    $fail.top = 'false'
    $r = Invoke-Worker -Restore $run.id -Apps
    Assert-Text "$(Get-StepsText $r.Steps) / $calls" 'uninstall:top=failed uninstall:mid=skipped[needed] uninstall:base=skipped[needed] / top'
    $source = Read-Operation $run.id
    Assert-Text (@($source.actions | ForEach-Object { [bool]$_.restored }) -join ' ') 'False False False'
    Assert-Text "$((Get-Newest).actions[1].neededBy.id) $(@(Get-RetryActions (Get-Newest)).Count)" 'top 0'
    $fail.top = $null; $calls.Clear()
    $r = Invoke-Worker -Restore $run.id -Apps
    Assert-Text "$calls" 'top mid base'
    @((Read-Operation $run.id).actions | Where-Object { $_.restored }).Count -eq 3
}

Check 'run: the build refuses a fix that is not a script' {
    if (@($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'docker' })[0].fix -ne 'install-wsl') { throw 'docker has no fix' }
    $copy = Join-Path $testDir ('build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $copy 'tools') -Force | Out-Null
    foreach ($item in 'build.ps1', 'src', 'catalog', 'payloads') { Copy-Item (Join-Path $root $item) $copy -Recurse }
    Copy-Item (Join-Path $root 'tools\release-lib.ps1') (Join-Path $copy 'tools')
    Copy-Item (Join-Path $root 'toolbox.config.example.json') (Join-Path $copy 'toolbox.config.json')
    Set-Content -LiteralPath (Join-Path $copy 'catalog\apps\zz.json') -Value '[{"id":"x1","name":"X1","install":[],"fix":"nope"}]'
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'   # the child writes to stderr
    try { $out = & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copy 'build.ps1') 2>&1 | Out-String }
    finally { $ErrorActionPreference = $saved }
    $LASTEXITCODE -ne 0 -and ($out -replace '\s+', '') -match "'fix'thatisnotascript"
}
