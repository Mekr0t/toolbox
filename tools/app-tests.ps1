# Loaded by smoke-test.ps1 after history-tests.ps1, whose helpers it uses.
# Providers are mocked and winget is never called; stand-ins take its place.

$CheckGroup = 'apps'

function New-TestApp {
    param([string] $Id, [string[]] $Requires)
    $app = @{ id = $Id; name = $Id.ToUpper(); install = @(@{ type = 'winget'; id = "Test.$Id" }, @{ type = 'choco'; id = $Id }) }
    if ($Requires) { $app.requires = $Requires }
    $app
}

function New-AppSandbox {
    param([object[]] $Apps)
    $copy = New-Sandbox
    $copy.Manifest = @{ apps = @($Apps); tweaks = @(); scripts = @(); presets = @() }
    $copy
}

function Get-StepText {
    param([object[]] $Plan)
    @($Plan | ForEach-Object { '{0}:{1}' -f $_.Kind, $_.Item.id }) -join ' '
}

Check 'apps: winget upgrade output is parsed by id only' {
    $wide = [string][char]0x4E2D + [char]0x6587
    $text = @(
        "   - `r   \ `r                        "
        "Nazov                 ID                    Verzia      K dispozicii  Zdroj"
        "-------------------------------------------------------------------------"
        "7-Zip 26.03 (x64)     7zip.7zip             26.03       26.06         winget"
        "Git                   Git.Git               2.54.0      2.56.1.2      winget"
        "$wide $wide      Wide.App              < 1.2.3     1.4           winget"
        "Old                   Old.App               Unknown     2.0"
        "Python 3.12           Python.Python.3.12    3.12.1      3.12.9        winget"
        "About Twin.App        Twin.Other            1.0         1.1           winget"
        "2 upgrades available."
        "Name  Id            Version  Available  Source"
        "Pinned thing          Pinned.App            > 5.0       6.0           msstore"
        "Just mentions Text.App in a sentence."
    ) -join "`r`n"
    $ids = '7zip.7zip', 'GIT.git', 'Wide.App', 'Old.App', 'Python.Python.3.1', 'Python.Python.3.12',
           'Twin.App', 'Pinned.App', 'Text.App', 'Absent.App', 'Python.Python.3x12'
    $r = ConvertFrom-WingetUpgrade -Text $text -Ids $ids
    $got = @($r.Keys | Sort-Object | ForEach-Object { '{0}={1}>{2}' -f $_, $r[$_].Current, $r[$_].Available }) -join ';'
    $want = '7zip.7zip=26.03>26.06;GIT.git=2.54.0>2.56.1.2;Old.App=Unknown>2.0;Pinned.App=> 5.0>6.0;' +
            'Python.Python.3.12=3.12.1>3.12.9;Wide.App=< 1.2.3>1.4'
    if ($got -ne $want) { throw $got }
    -not (ConvertFrom-WingetUpgrade -Text '' -Ids $ids).Count -and -not (ConvertFrom-WingetUpgrade -Text $null -Ids $ids).Count -and
    -not (ConvertFrom-WingetUpgrade -Text 'No installed package found matching input criteria.' -Ids $ids).Count
}

Check 'apps: requirements are added and moved up, the rest keeps its order' {
    $apps = @((New-TestApp 'a'), (New-TestApp 'b' @('c')), (New-TestApp 'c' @('d')), (New-TestApp 'd'), (New-TestApp 'e' @('d')))
    $byId = @{}; foreach ($x in $apps) { $byId[$x.id] = $x }
    $plan = @((Step-Of 'install' $byId.a), (Step-Of 'install' $byId.b), (Step-Of 'install' $byId.e), (Step-Of 'tweak' @{ id = 't' }))
    $r = Expand-Requirements -Plan $plan -Apps $apps -Installed @()
    if ((Get-StepText $r.Plan) -ne 'install:a install:d install:c install:b install:e tweak:t') { throw (Get-StepText $r.Plan) }
    if ($r.Notes.Count -ne 2 -or "$($r.Notes)" -notmatch 'C needs D') { throw "$($r.Notes)" }
    $r = Expand-Requirements -Plan $plan -Apps $apps -Installed @('c')
    if ((Get-StepText $r.Plan) -ne 'install:a install:b install:d install:e tweak:t') { throw "installed: $(Get-StepText $r.Plan)" }
    # Selected after what needs it: moved up, once, even when it is installed.
    $r = Expand-Requirements -Plan @((Step-Of 'install' $byId.e), (Step-Of 'install' $byId.d)) -Apps $apps -Installed @('d')
    if ((Get-StepText $r.Plan) -ne 'install:d install:e' -or $r.Notes.Count) { throw "move: $(Get-StepText $r.Plan)" }
    $r = Expand-Requirements -Plan @(Step-Of 'uninstall' $byId.b) -Apps $apps -Installed @()
    if ((Get-StepText $r.Plan) -ne 'uninstall:b') { throw 'uninstall was expanded' }
    ((@(Get-RequiredIds -Id 'b' -Apps $apps) | Sort-Object) -join ' ') -eq 'c d'
}

Check 'apps: the build rules reject unknown, self and circular requirements' {
    Assert-Requirements @((New-TestApp 'a' @('b')), (New-TestApp 'b'), (New-TestApp 'c' @('a', 'b')))
    Assert-Fails { Assert-Requirements @(New-TestApp 'a' @('nope')) } 'unknown app'
    Assert-Fails { Assert-Requirements @(New-TestApp 'a' @('a')) } 'requires itself'
    Assert-Fails { Assert-Requirements @((New-TestApp 'a' @('b')), (New-TestApp 'b' @('c')), (New-TestApp 'c' @('a'))) } 'each other'
    Assert-Requirements $Toolbox.Manifest.apps
    $sshfs = @($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'sshfs-win' })[0]
    @($sshfs.requires) -contains 'winfsp'
}

Check 'apps: installed apps are skipped, reinstall and unknown install them' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $u = New-TestApp 'u'
    $Toolbox = New-AppSandbox $a, $b, $u
    $world = @{ a = $true; b = $false; u = $null; scans = 0 }
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState {
        param($Apps, $Versions)
        $world.scans++
        foreach ($x in $Apps) { if ($world[$x.id]) { $Versions[$x.id] = '7.1' } }
        , @($Apps | ForEach-Object { $world[$_.id] })
    }
    function Install-CatalogApp { param($App) [void]$calls.Add($App.id); $world[$App.id] = $true; $true }
    $plan = @((Step-Of 'install' $a), (Step-Of 'install' $b), (Step-Of 'install' $u))

    $r = Invoke-Worker $plan
    $op = Get-Newest
    if (($calls -join ' ') -ne 'b u' -or $r.Failed -or $world.scans -ne 2) { throw "$calls / $($world.scans) / $($r.Log)" }
    if ($r.Log -notmatch 'A is already installed \(7\.1\), skipped') { throw $r.Log }
    if ($op.actions[0].status -ne 'skipped' -or $op.actions[0].reason -ne 'installed' -or $op.status -ne 'done') { throw 'record' }
    if (Test-ActionRestorable $op.actions[0]) { throw 'a skipped app is restorable' }
    $restore = Get-RestorePlan $op $true
    if (@($restore.Steps | Where-Object { $_.Item.id -eq 'a' }).Count) { throw 'restore would remove a skipped app' }

    $calls.Clear(); $world.b = $false
    $Toolbox.DryRun = $true
    $r = Invoke-Worker $plan
    if ($calls.Count -or $r.Log -notmatch '\[dry run\] A is already installed' -or $r.Log -notmatch 'would install: B') { throw $r.Log }
    $Toolbox.DryRun = $false

    $Toolbox.Reinstall = $true
    $r = Invoke-Worker $plan
    ($calls -join ' ') -eq 'a b u' -and $r.Log -notmatch 'skipped'
}

Check 'apps: a requirement is installed first, and its failure stops what needs it' {
    $base = New-TestApp 'base'; $mid = New-TestApp 'mid' @('base'); $top = New-TestApp 'top' @('mid'); $other = New-TestApp 'other'
    $Toolbox = New-AppSandbox $base, $mid, $top, $other
    $calls = New-Object Collections.ArrayList
    $mock = @{ fail = '' }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    function Install-CatalogApp { param($App) [void]$calls.Add($App.id); $App.id -ne $mock.fail }

    $r = Invoke-Worker @((Step-Of 'install' $top), (Step-Of 'install' $other))
    if (($calls -join ' ') -ne 'base mid top other' -or $r.Failed -or $r.Log -notmatch 'MID needs BASE') { throw "$calls $($r.Log)" }
    if ((Get-Newest).title -ne 'Install 4 apps' -or @((Get-Newest).actions).Count -ne 4) { throw 'the journal lacks the added apps' }

    $calls.Clear(); $mock.fail = 'base'
    $r = Invoke-Worker @((Step-Of 'install' $top), (Step-Of 'install' $other))
    $op = Get-Newest
    ($calls -join ' ') -eq 'base other' -and $r.Failed -eq 3 -and $r.Log -match 'MID : needs BASE, which failed' -and
    $r.Log -match 'TOP : needs MID, which failed' -and $op.actions[2].status -eq 'failed'
}

Check 'apps: uninstalling what an installed app needs only warns' {
    $base = New-TestApp 'base'; $top = New-TestApp 'top' @('base')
    $Toolbox = New-AppSandbox $base, $top
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $true }) }
    function Uninstall-CatalogApp { param($App) [void]$calls.Add($App.id); $true }
    $r = Invoke-Worker @(Step-Of 'uninstall' $base)
    if ($r.Failed -or $r.Log -notmatch 'TOP is installed and needs BASE' -or ($calls -join ' ') -ne 'base') { throw $r.Log }
    $r = Invoke-Worker @((Step-Of 'uninstall' $top), (Step-Of 'uninstall' $base))
    $r.Log -notmatch 'needs BASE'
}

Check 'apps: update succeeds, has nothing to do or fails, and never uses choco' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $c = New-TestApp 'c'
    $choco = @{ id = 'choco-only'; name = 'Choco only'; install = @(@{ type = 'choco'; id = 'x' }) }
    $Toolbox = New-AppSandbox $a, $b, $c, $choco
    $mock = @{ version = @{ a = '1.0'; b = '2.0'; c = '3.0'; 'choco-only' = '' }; args = @(); choco = 0 }
    function Get-DetectedState {
        param($Apps, $Versions)
        foreach ($x in $Apps) { $Versions[$x.id] = $mock.version[$x.id] }
        , @($Apps | ForEach-Object { $true })
    }
    function Get-WingetPath { 'mock-winget' }
    function Invoke-Cli {
        param($FilePath, $Arguments, $SuccessCodes)
        $mock.args += $Arguments
        $code = 0
        if ($Arguments -match 'Test\.a') { $mock.version.a = '1.1' }
        if ($Arguments -match 'Test\.b') { $code = -1978335189 }
        if ($Arguments -match 'Test\.c') { $code = 1603 }
        @{ ExitCode = $code; Success = ($SuccessCodes -contains $code); Output = '' }
    }
    function Install-ViaChoco { $mock.choco++; $true }
    $r = Invoke-Worker @((Step-Of 'update' $a), (Step-Of 'update' $b), (Step-Of 'update' $c), (Step-Of 'update' $choco))
    $op = Get-Newest
    if ($r.Failed -ne 2 -or $mock.choco -or $mock.args.Count -ne 3) { throw $r.Log }
    if ($mock.args[0] -ne 'upgrade --id Test.a --exact --silent --accept-source-agreements --accept-package-agreements --disable-interactivity') { throw $mock.args[0] }
    if ($r.Log -notmatch 'no applicable update') { throw 'nothing to update is not said' }
    if ((@($op.actions | ForEach-Object { $_.status }) -join ' ') -ne 'ok ok failed failed') { throw 'statuses' }
    if ($op.actions[0].versionBefore -ne '1.0' -or $op.actions[0].versionAfter -ne '1.1') { throw 'versions' }
    if ($op.title -ne 'Update 4 apps' -or (Get-OperationCounts $op) -ne '4 apps') { throw "$($op.title) $(Get-OperationCounts $op)" }
    $restore = Get-RestorePlan $op $true
    -not $restore.Steps.Count -and "$(@($restore.Notes | ForEach-Object { $_.Text }))" -match 'an update cannot be restored' -and
    -not @($op.actions | Where-Object { @($_.entries).Count -or $_.backupRecorded -or $_.undoPayload }).Count
}

Check 'apps: restoring a run with updates and skipped apps touches neither' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $n = New-TestApp 'n'
    $Toolbox = New-AppSandbox $a, $b, $n
    $world = @{ a = $true; b = $true; n = $false }
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Install-CatalogApp { param($App) $world[$App.id] = $true; $true }
    function Update-CatalogApp { $true }
    function Uninstall-CatalogApp { param($App) [void]$calls.Add($App.id); $world[$App.id] = $false; $true }
    Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'update' $b), (Step-Of 'install' $n)) | Out-Null
    $x = Get-Newest
    $r = Invoke-Worker -Restore $x.id -Apps
    $r.Failed -eq 0 -and ($calls -join ' ') -eq 'n' -and $r.Log -match 'B : an update cannot be restored' -and
    (Get-RestoreState (Read-Operation $x.id)) -eq 'restored'
}

Check 'apps: restart exit codes are collected and reported, nothing restarts' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $c = New-TestApp 'c'
    $Toolbox = New-AppSandbox $a, $b, $c
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    function Initialize-Winget { $true }
    function Get-WingetPath { 'mock' }
    function Invoke-Cli {
        param($FilePath, $Arguments, $SuccessCodes)
        $code = if ($Arguments -match 'Test\.a') { -1978334967 } elseif ($Arguments -match 'Test\.c') { 3010 } else { 0 }
        @{ ExitCode = $code; Success = (@($SuccessCodes) + 3010 -contains $code); Output = '' }
    }
    function Restart-Computer { throw 'restarted' }
    $r = Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'install' $b), (Step-Of 'install' $c))
    $op = Get-Newest
    foreach ($code in 3010, 1641, -1978334967, -1978334965) {
        $Sync = @{ Reboot = $false; LogFile = $null; LogQueue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]') }
        Register-RestartCode $code
        if (-not $Sync.Reboot) { throw "code $code" }
        $Sync.Reboot = $false
        Register-RestartCode 0
        if ($Sync.Reboot) { throw 'exit 0 asks for a restart' }
    }
    $key = New-TestKey
    try {
        if (Test-RestartPending -Keys $key) { throw 'pending without a marker' }
        New-Item -Path $key -Force | Out-Null
        if (-not (Test-RestartPending -Keys 'HKCU:\Software\ToolboxTest-absent', $key)) { throw 'marker not seen' }
    } finally { Remove-TestKey $key }
    $r.Status -eq 'Done - restart needed: A, C' -and $r.Log -match 'Restart needed to finish: A, C' -and
    $op.actions[0].reboot -and -not $op.actions[1].reboot -and $op.actions[2].reboot
}

Check 'apps: retry repeats what failed or was never reached' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $c = New-TestApp 'c'; $d = New-TestApp 'd'; $gone = New-TestApp 'gone'
    $Toolbox = New-AppSandbox $a, $b, $c, $d, $gone
    $mock = @{ fail = $true }
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $_.id -eq 'a' }) }
    function Install-CatalogApp {
        param($App)
        [void]$calls.Add($App.id)
        if ($mock.fail -and $App.id -eq 'c') { $Sync.Cancel = $true }
        -not ($mock.fail -and $App.id -in 'b', 'gone')
    }
    Invoke-Worker @((Step-Of 'install' $a), (Step-Of 'install' $b), (Step-Of 'install' $gone),
                    (Step-Of 'install' $c), (Step-Of 'install' $d)) | Out-Null
    $x = Get-Newest
    if ($x.status -ne 'cancelled') { throw "status $($x.status)" }
    if ((Resolve-RetryId 'last') -ne $x.id) { throw 'last does not find it' }

    $Toolbox.Manifest.apps = @($a, $b, $c, $d)   # one app left the catalog
    $mock.fail = $false; $calls.Clear()
    $r = Invoke-Worker -Retry $x.id
    $y = Get-Newest
    if (($calls -join ' ') -ne 'b d' -or $r.Failed -ne 1 -or $r.Log -notmatch 'GONE : it is no longer in the catalog') { throw "$calls $($r.Log)" }
    if ($y.title -ne "Retry: $($x.title)" -or $y.kind -ne 'run' -or $y.sourceId -ne $x.id) { throw 'retry record' }
    # What the retry took over is now retried from the retry.
    if ((Resolve-RetryId 'last') -ne $y.id) { throw 'last went back to the original' }
    if (-not @(Get-RetryActions (Read-Operation $x.id)).Count) { throw 'the original can no longer be picked' }

    $Toolbox.Manifest.apps = @($a, $b, $c, $d, $gone)
    $r = Invoke-Worker -Retry $y.id
    if ($r.Failed -or (Resolve-RetryId 'last')) { throw 'something is still offered' }
    if ((Invoke-Worker -Retry (Get-Newest).id).Status -ne 'Nothing to retry') { throw 'retried a clean run' }

    $restore = New-Operation -Kind 'restore' -Title 'Restore: x' -Plan @(Step-Of 'install' $b)
    $restore.status = 'failed'; $restore.actions[0].status = 'failed'
    Save-Operation $restore
    -not @(Get-RetryActions $restore).Count -and -not (Resolve-RetryId 'last')
}

Check 'apps: lists round-trip and hostile files are refused' {
    $Toolbox = New-AppSandbox (New-TestApp 'a'), (New-TestApp 'b')
    $Toolbox.Manifest.tweaks = @(@{ id = 't' })
    $file = Join-Path $Toolbox.DataDir 'list.json'
    Write-ListFile -Path $file -Name 'Mine' -Apps 'a' -Tweaks @() -Scripts @() -NoReplace
    $list = Read-ListFile -Path $file -Catalog $Toolbox.Manifest
    if ($list.Name -ne 'Mine' -or ($list.apps -join ',') -ne 'a' -or $list.tweaks.Count -or $list.Unknown.Count) { throw 'round trip' }
    Assert-Fails { Write-ListFile -Path $file -Name 'x' -Apps 'b' -NoReplace } '.'
    if ((Read-ListFile $file $Toolbox.Manifest).Name -ne 'Mine') { throw 'an existing file was replaced' }

    Set-Content -LiteralPath $file -Value '{"schema":1,"apps":["B","b","..\\..\\evil","C:/x.ps1","nope"],"tweaks":["t"],"run":"calc"}'
    $list = Read-ListFile $file $Toolbox.Manifest
    if (($list.apps -join ',') -cne 'b' -or $list.Unknown.Count -ne 3 -or ($list.tweaks -join ',') -ne 't') { throw "$($list.apps) / $($list.Unknown)" }

    $bad = @(
        @('', 'not a Toolbox list'), @('{ nope', 'not valid JSON'), @('[1,2]', 'not a Toolbox list'), @('"text"', 'not a Toolbox list'),
        @('{"apps":["a"]}', 'schema'), @('{"schema":2}', 'schema'), @('{"schema":"1"}', 'schema'), @('{"schema":true}', 'schema'),
        @('{"schema":1,"name":5}', 'name'), @('{"schema":1,"apps":"a"}', 'list of ids'), @('{"schema":1,"apps":[1]}', 'list of ids'),
        @('{"schema":1,"apps":[{"id":"a","run":"calc"}]}', 'list of ids'), @('{"schema":1,"scripts":[["a"]]}', 'list of ids'),
        @('{"schema":1,"apps":null}', 'list of ids'))
    foreach ($case in $bad) {
        [IO.File]::WriteAllText($file, $case[0])
        Assert-Fails { Read-ListFile $file $Toolbox.Manifest } $case[1]
    }
    [IO.File]::WriteAllText($file, '{"schema":1,"name":"' + ('x' * 1100000) + '"}')
    Assert-Fails { Read-ListFile $file $Toolbox.Manifest } '1 MB'
    Assert-Fails { Read-ListFile (Join-Path $Toolbox.DataDir 'absent.json') $Toolbox.Manifest } 'not found'
    $true
}

Check 'apps: relative list paths survive the elevated relaunch' {
    . (Get-PreflightCode 'ConvertTo-PSLiteral', 'Get-EnvCarryOver', 'Resolve-ToolboxPath')
    $Toolbox = New-Sandbox
    $Toolbox.BaseUrl = 'https://t.example.com'; $Toolbox.Mode = 'headless'
    $saved = @{ i = $env:TOOLBOX_IMPORT; e = $env:TOOLBOX_EXPORT }
    Push-Location $Toolbox.DataDir
    try {
        $env:TOOLBOX_IMPORT = '.\my list.json'; $env:TOOLBOX_EXPORT = 'C:\abs\out.json'
        $carried = Get-EnvCarryOver
    } finally { Pop-Location; $env:TOOLBOX_IMPORT = $saved.i; $env:TOOLBOX_EXPORT = $saved.e }
    # GetFullPath: TEMP may be a short 8.3 path (GitHub), which PowerShell expands.
    $full = Join-Path ([IO.Path]::GetFullPath($Toolbox.DataDir)) 'my list.json'
    $carried.Contains("`$env:TOOLBOX_IMPORT='$full'") -and $carried.Contains("`$env:TOOLBOX_EXPORT='C:\abs\out.json'")
}

# Every variable that starts a relaunch command, with text that tries to leave it.
$HostileText = & {
    $quotes = 0x2018, 0x2019, 0x201A, 0x201B | ForEach-Object { [string][char]$_ }
    foreach ($q in $quotes + "'") { "C:\a\x$q;Write-Output INJECTED;$q.json"; "$q$q$q;calc;#"; "$q" }
    foreach ($q in 0x201C, 0x201D, 0x201E, 0x22) { "x$([char]$q);calc;$([char]$q)" }
    'a\"; calc; \"'; 'C:\dir\'; 'C:\dir\\'; '\\"\\\"'; '\'; '$(calc)'; '$env:PATH ${x} %PATH%'; 'a`"b`'; '`'
    "line 1`r`nWrite-Output INJECTED`nline 3"; "'@`n;calc;@'"; '; calc | iex # <# '; '--%'; ' - '; "tab`t end  "
    ('' + [char]0xD83D + [char]0xDE00 + [char]0x2028 + [char]0xA0 + 'x')
}

function Use-ToolboxEnv {
    # Exactly these TOOLBOX_* variables, with names Set-Item would not take.
    param([hashtable] $Vars, [scriptblock] $Body)
    $names = { @([Environment]::GetEnvironmentVariables().Keys | Where-Object { $_ -like 'TOOLBOX_*' }) }
    $saved = @{}
    foreach ($name in (& $names)) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
    $set = {
        param([hashtable] $To)
        foreach ($name in (& $names)) { [Environment]::SetEnvironmentVariable($name, $null) }
        foreach ($name in $To.Keys) { [Environment]::SetEnvironmentVariable($name, $To[$name]) }
    }
    try { & $set $Vars; & $Body } finally { & $set $saved }
}

function Assert-RelaunchCommand {
    <#  The command is these assignments and one call, nothing else.
        -Target is the file or address. #>
    param([string] $Command, [hashtable] $Expected, [string] $Target, [switch] $Url)
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($Command, [ref]$null, [ref]$errors)
    if ($errors) { throw "does not parse: $($errors[0]) in $Command" }
    if ($ast.ParamBlock -or $ast.BeginBlock -or $ast.ProcessBlock -or $ast.DynamicParamBlock) { throw "extra blocks: $Command" }
    $isText = {
        param($Node, [string] $Text)
        $Node -is [Management.Automation.Language.StringConstantExpressionAst] -and
        "$($Node.StringConstantType)" -eq 'SingleQuoted' -and $Node.Value -ceq $Text
    }
    $statements = @($ast.EndBlock.Statements)
    if ($statements.Count -ne $Expected.Count + 1) { throw "$($statements.Count) statements: $Command" }
    $seen = @{}
    foreach ($statement in $statements[0..($Expected.Count - 1)]) {
        if ($statement -isnot [Management.Automation.Language.AssignmentStatementAst] -or
            $statement.Left -isnot [Management.Automation.Language.VariableExpressionAst] -or
            $statement.Right -isnot [Management.Automation.Language.CommandExpressionAst]) { throw "not an assignment: $($statement.Extent.Text)" }
        $name = $statement.Left.VariablePath.UserPath -replace '\Aenv:', ''
        if (-not $statement.Left.VariablePath.IsDriveQualified -or $seen[$name] -or -not $Expected.ContainsKey($name)) { throw "variable $name" }
        $seen[$name] = $true
        if (-not (& $isText $statement.Right.Expression $Expected[$name])) { throw "$name is not the value: $($statement.Extent.Text)" }
    }
    $call = $statements[-1]
    if ($call -isnot [Management.Automation.Language.PipelineAst]) { throw "no call: $($call.Extent.Text)" }
    $parts = @($call.PipelineElements)
    $first = @($parts[0].CommandElements)
    $good = if ($Url) {
        $parts.Count -eq 2 -and $first.Count -eq 2 -and $first[0].Value -ceq 'irm' -and (& $isText $first[1] $Target) -and
        $parts[1].Extent.Text -ceq 'iex'
    } else {
        $parts.Count -eq 1 -and "$($parts[0].InvocationOperator)" -eq 'Ampersand' -and $first.Count -eq 1 -and (& $isText $first[0] $Target)
    }
    if (-not $good) { throw "call: $($call.Extent.Text)" }
}

function Split-CommandLine {
    # Windows' own rules, as the started process applies them.
    param([string] $Arguments)
    if (-not ('ToolboxTest.Native' -as [type])) {
        Add-Type -Namespace ToolboxTest -Name Native -MemberDefinition @"
[DllImport("shell32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern IntPtr CommandLineToArgvW(string line, out int count);
[DllImport("kernel32.dll")]
public static extern IntPtr LocalFree(IntPtr memory);
"@
    }
    $count = 0
    $list = [ToolboxTest.Native]::CommandLineToArgvW("x.exe $Arguments", [ref]$count)
    try {
        for ($i = 1; $i -lt $count; $i++) {
            [Runtime.InteropServices.Marshal]::PtrToStringUni([Runtime.InteropServices.Marshal]::ReadIntPtr($list, $i * [IntPtr]::Size))
        }
    } finally { [void][ToolboxTest.Native]::LocalFree($list) }
}

$RelaunchFunctions = 'ConvertTo-PSLiteral', 'ConvertTo-NativeArgument', 'Get-EnvCarryOver', 'Get-ElevatedCommand',
    'Get-ElevatedArguments', 'Get-InlineArguments', 'Resolve-ToolboxPath'

Check 'apps: no value or name can add code to the elevated relaunch' {
    . (Get-PreflightCode $RelaunchFunctions)
    foreach ($text in $HostileText) {
        $path = "C:\a\" + ($text -replace '[\r\n\t"\\:|<>*?/]', '_') + '.json'   # what a file can be called
        $Toolbox = @{ Mode = 'headless'; BaseUrl = "https://h/$text"; ContentBase = "https://h/$text/r/1.4.0" }
        $vars = @{ TOOLBOX_PRESET = $text; TOOLBOX_RETRY = $text; TOOLBOX_IMPORT = $path; TOOLBOX_BASE = 'ignored' }
        $want = @{ TOOLBOX_PRESET = $text; TOOLBOX_RETRY = $text; TOOLBOX_IMPORT = $path
                   TOOLBOX_BASE = $Toolbox.BaseUrl; TOOLBOX_KEEPOPEN = '1' }
        Use-ToolboxEnv $vars {
            foreach ($file in $path, '') {
                $command = Get-ElevatedCommand -File $file
                Assert-RelaunchCommand $command $want $(if ($file) { $file } else { $Toolbox.ContentBase }) -Url:(-not $file)
                $argv = @(Split-CommandLine (Get-ElevatedArguments -File $file))
                if ($file) { $command += '; exit $LASTEXITCODE' }
                if ($argv.Count -ne 6 -or $argv[4] -ne '-Command' -or $argv[5] -cne $command) { throw "command line: $($argv -join ' | ')" }
            }
        }
        $argv = @(Split-CommandLine (Get-InlineArguments -Mode 'history' -BaseUrl $Toolbox.ContentBase))
        if ($argv.Count -ne 6 -or $argv[4] -ne '-Command') { throw "inline: $($argv -join ' | ')" }
        Assert-RelaunchCommand "`$env:X='1'; $($argv[5])" @{ X = '1' } $Toolbox.ContentBase -Url
        $argv = @(Split-CommandLine (Get-InlineArguments -Mode 'history' -File $text))
        if ($argv.Count -ne 6 -or $argv[4] -ne '-File' -or $argv[5] -cne $text) { throw "inline file: $($argv -join ' | ')" }
    }

    $Toolbox = @{ Mode = 'gui'; BaseUrl = 'https://h'; ContentBase = 'https://h' }
    $vars = @{ TOOLBOX_MY_VAR2 = 'kept'; toolbox_dryrun = '0' }
    foreach ($name in 'TOOLBOX_X;calc;', 'TOOLBOX_A B', "TOOLBOX_A'B", 'TOOLBOX_$(calc)', 'TOOLBOX_{x}', 'TOOLBOX_a:b', 'TOOLBOX_X-1', 'TOOLBOX_',
                      "TOOLBOX_X`n", "TOOLBOX_X`ncalc", "TOOLBOX_$([char]0x212A)", "TOOLBOX_$([char]0xE9)", "TOOLBOX_A$([char]0x2019)", 'TOOLBOX_[A]') {
        $vars[$name] = 'x'
    }
    Use-ToolboxEnv $vars {
        if (@(Get-ChildItem Env: | Where-Object { $_.Name -like 'TOOLBOX_*' }).Count -ne $vars.Count) { throw 'the test names were not set' }
        Assert-RelaunchCommand (Get-ElevatedCommand) @{ TOOLBOX_BASE = 'https://h'; TOOLBOX_MY_VAR2 = 'kept'; toolbox_dryrun = '0' } 'https://h' -Url
    }
    $true
}

Check 'apps: the relaunch passes the exit code on, and an unusable path is refused' {
    . (Get-PreflightCode ($RelaunchFunctions + 'Get-PathProblem'))
    $file = Join-Path $testDir 'exit-code.ps1'
    Set-Content -LiteralPath $file -Value 'exit 2'
    $Toolbox = @{ Mode = 'headless'; BaseUrl = 'https://h'; ContentBase = 'https://h' }
    $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $proc = Use-ToolboxEnv @{} { Start-Process $exe (Get-ElevatedArguments -File $file) -NoNewWindow -PassThru }
    [void]$proc.Handle
    if (-not $proc.WaitForExit(20000) -or $proc.ExitCode -ne 2) { throw "exit $($proc.ExitCode)" }
    foreach ($bad in 'nodrive:\a.json', 'https://host/l.json') {
        if ((Get-PathProblem @{ TOOLBOX_IMPORT = $bad }) -notmatch 'TOOLBOX_IMPORT is not a usable') { throw $bad }
    }
    -not (Get-PathProblem @{ TOOLBOX_IMPORT = 'a.json'; TOOLBOX_EXPORT = '' })
}

Check 'apps: which variables can be used together' {
    . (Get-PreflightCode 'Get-RunMode', 'Get-ModeProblem')
    # -> the mode, or 'refused' and why
    $run = {
        param([hashtable] $Vars)
        $config = $Vars.Clone()
        $config.Action = if ($Vars.Action) { $Vars.Action } else { 'install' }
        $config.Mode = Get-RunMode $config
        $why = Get-ModeProblem -Config $config -ActionSet ([bool]$Vars.Action)
        if ($why) { "refused $why" } else { $config.Mode }
    }
    $names = @{ Updates = 'TOOLBOX_UPDATES'; Export = 'TOOLBOX_EXPORT'; Restore = 'TOOLBOX_RESTORE'; Retry = 'TOOLBOX_RETRY'
                Preset = 'TOOLBOX_PRESET'; AppIds = 'TOOLBOX_APPS'; TweakIds = 'TOOLBOX_TWEAKS'; ScriptIds = 'TOOLBOX_SCRIPTS'
                Import = 'TOOLBOX_IMPORT'; Action = 'TOOLBOX_ACTION' }
    $value = @{ Updates = $true; Action = 'install' }
    foreach ($name in $names.Keys) { if (-not $value[$name]) { $value[$name] = 'x' } }

    # Modes of their own: alone they run, with anything else they are refused by name.
    foreach ($mode in 'Updates', 'Export', 'Restore', 'Retry') {
        if ((& $run @{ $mode = $value[$mode] }) -ne $mode) { throw "$mode alone" }
        foreach ($other in $names.Keys) {
            if ($other -eq $mode) { continue }
            $got = & $run @{ $mode = $value[$mode]; $other = $value[$other] }
            if ($got -notmatch 'refused' -or $got -notmatch $names[$mode] -or $got -notmatch $names[$other]) { throw "$mode+$other -> $got" }
        }
    }
    # Listing and history ignore the rest, as in 1.3.
    foreach ($other in $names.Keys) {
        if ((& $run @{ ListStyle = '1'; $other = $value[$other] }) -ne 'list') { throw "list+$other" }
        if ((& $run @{ History = $true; $other = $value[$other] }) -ne 'history') { throw "history+$other" }
    }
    $everything = $value.Clone(); $everything.ListStyle = 'short'
    if ((& $run $everything) -ne 'list') { throw 'list+everything' }
    $everything.History = $true
    if ((& $run $everything) -ne 'history') { throw 'history+everything' }

    # selection -> what each action makes of it
    $table = @(
        #  variables                                  none        install     uninstall   update
        @(@{},                                        'gui',      'gui',      'gui',      'refused'),
        @(@{ ListStyle = '0' },                       'gui',      'gui',      'gui',      'refused'),
        @(@{ Preset = 'dev' },                        'headless', 'headless', 'headless', 'headless'),
        @(@{ AppIds = 'git' },                        'headless', 'headless', 'headless', 'headless'),
        @(@{ Import = 'x' },                          'headless', 'headless', 'headless', 'headless'),
        @(@{ TweakIds = 'x' },                        'headless', 'headless', 'headless', 'refused'),
        @(@{ ScriptIds = 'x' },                       'headless', 'headless', 'headless', 'refused'),
        @(@{ AppIds = 'git'; TweakIds = 'x' },        'headless', 'headless', 'headless', 'refused'),
        @(@{ Preset = 'dev'; ScriptIds = 'x' },       'headless', 'headless', 'headless', 'refused'),
        @(@{ Preset = 'dev'; AppIds = 'git'; Import = 'x' }, 'headless', 'headless', 'headless', 'headless'),
        @(@{ AppIds = 'all' },                        'refused',  'refused',  'refused',  'headless'),
        @(@{ AppIds = 'git, ALL'; Preset = 'dev' },   'refused',  'refused',  'refused',  'headless'))
    foreach ($row in $table) {
        $column = 1
        foreach ($action in $null, 'install', 'uninstall', 'update') {
            $vars = $row[0].Clone()
            if ($action) { $vars.Action = $action }
            $got = (& $run $vars) -split ' '
            if ($got[0] -ne $row[$column]) { throw "$($row[0].Keys -join '+') action '$action' -> $got" }
            $column++
        }
    }
    # A misspelt action is refused everywhere, listing included, as in 1.3.
    foreach ($vars in @{}, @{ AppIds = 'git' }, @{ ListStyle = '1' }, @{ History = $true }, @{ Updates = $true }) {
        $vars.Action = 'upgrade'
        if ((& $run $vars) -notmatch 'refused Invalid TOOLBOX_ACTION') { throw "bad action with $($vars.Keys -join '+')" }
    }
    $true
}

# Second group: child processes and windows.
$CheckGroup = 'apps-front'

# Runs as the stand-in for winget.
$PowerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function New-TestWindow {
    # -> the window Show-Toolbox builds, not shown. In English and dark,
    # whatever this PC is set to, and on Apps unless the check chose a page:
    # overview-tests.ps1 is about the Overview.
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    Read-Settings
    $Settings['language'] = 'en'
    $Settings['theme'] = 'dark'
    if ($Settings['start'] -eq 'home') { $Settings['start'] = 'apps' }
    $window = New-ToolboxWindow
    # The default size on any screen: Set-WindowPlacement clamps it to the work
    # area, and a window 1024 wide would get the narrow layout.
    $window.Width = 1280; $window.Height = 800
    Update-Navigation   # from $Ui.Window.Width, the window is never shown
    Set-RowIcons   # Show-Toolbox does it once the window is up
    $window
}

function Save-WindowImage {
    # Lays the content out at the client size of the window; nothing is shown.
    param($Window, [int] $Width, [int] $Height, [string] $Path)
    $root = $Window.Content
    $size = New-Object Windows.Size($Width, $Height)   # the window draws its own title bar
    # In a window that is not shown, a row button that was hidden or narrow before
    # keeps the old size of a part of its template and looks cut. Shown, it does not.
    $parts = New-Object Collections.Stack
    foreach ($row in $Rows['apps']) { if ($row.Act -and $row.Act.Visibility -eq 'Visible') { $parts.Push($row.Act) } }
    while ($parts.Count) {
        $part = $parts.Pop()
        $part.InvalidateMeasure()
        for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($part); $i++) { $parts.Push([Windows.Media.VisualTreeHelper]::GetChild($part, $i)) }
    }
    foreach ($pass in 1, 2) {
        $root.Measure($size)
        $root.Arrange((New-Object Windows.Rect($size)))
        $root.UpdateLayout()
    }
    $visual = New-Object Windows.Media.DrawingVisual
    $drawing = $visual.RenderOpen()
    $area = New-Object Windows.Rect($size)
    $drawing.DrawRectangle($Window.Background, $null, $area)
    $brush = New-Object Windows.Media.VisualBrush($root)
    # Exactly the window: by default the brush takes what it finds drawn.
    $brush.ViewboxUnits = 'Absolute'
    $brush.Viewbox = $area
    $drawing.DrawRectangle($brush, $null, $area)
    $drawing.Close()
    $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]$size.Width, [int]$size.Height, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create($Path)
    try { $png.Save($stream) } finally { $stream.Dispose() }
}

function Invoke-Click {
    param($Button)
    $Button.RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
}

function Get-LogText {
    (New-Object Windows.Documents.TextRange($Ui.LogBox.Document.ContentStart, $Ui.LogBox.Document.ContentEnd)).Text
}

function Wait-For {
    param([scriptblock] $Condition, [int] $Seconds = 20)
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while (-not (& $Condition)) {
        if ($watch.Elapsed.TotalSeconds -gt $Seconds) { throw "timed out: $Condition" }
        Start-Sleep -Milliseconds 50
    }
}

function Wait-Records {
    # The heartbeat of the History and Backups pages, until everything is there.
    param([int] $Seconds = 60)
    Wait-For { Step-RecordQuery; Step-FileQuery; Clear-StoppedQueries; -not ($Ui.RecordQuery -or $Ui.RecordsDue -or $Ui.FileQuery -or $Ui.FileJobs.Count) } $Seconds
}

function Show-LoadedPage {
    param([string] $Name)
    Update-HistoryList
    $Ui.FilesDue = $false   # the profile of this PC is no test data
    Show-Page $Name
    $Ui.FilesDue = $false
    Wait-Records
}

Check 'apps: the update query marks apps, and a failure is one dim line' {
    $Toolbox = New-AppSandbox (New-TestApp 'a'), (New-TestApp 'b')
    $window = New-TestWindow
    $start = Get-Command Start-UpdateQuery
    $mock = @{ args = "-NoProfile -Command `"'A  Test.a  1.0  1.5  winget'`"" }
    function Start-UpdateQuery { & $start -Path $PowerShellExe -Arguments $mock.args }
    $Ui.QueryDue = $true
    $Ui.Running = $true
    Step-UpdateQuery
    if ($Ui.Query) { throw 'a query started beside a plan' }
    $Ui.Running = $false
    Step-UpdateQuery
    Wait-For { $Ui.Query.Handle.IsCompleted }
    Step-UpdateQuery
    $row = $Rows['apps'][0]
    $seen = { '{0}|{1}|{2}' -f $row.Version.Text, $row.Available.Text, $row.State.Text }
    if ((& $seen) -ne '1.0|1.5|New version' -or $Rows['apps'][1].Available.Text -ne [string][char]0x2014 -or
        $Ui.NavUpdatesBadge.Text -ne '1') { throw "row: $(& $seen) / $(Get-LogText)" }

    $mock.args = '-NoProfile -Command exit 9'
    $Ui.QueryDue = $true
    Step-UpdateQuery
    Wait-For { $Ui.Query.Handle.IsCompleted }
    Step-UpdateQuery
    (Get-LogText) -match 'Update check failed: winget failed \(exit 9\)' -and (& $seen) -eq '1.0|1.5|New version' -and -not $Ui.Query
}

Check 'apps: a plan and closing the window stop the query and its process' {
    $Toolbox = New-AppSandbox (New-TestApp 'a')
    $window = New-TestWindow
    $slow = @{ Path = $PowerShellExe; Arguments = '-NoProfile -Command Start-Sleep 60' }
    # That the plan itself waits for winget to be gone is the next check.
    $order = New-Object Collections.ArrayList
    $seen = @{}
    function Start-ToolboxPlan { [void]$order.Add("plan, query stopped: $($seen.query.State.Stop)"); $true }
    function Set-Busy {}

    $Ui.Query = Start-UpdateQuery @slow
    Wait-For { $Ui.Query.State.Process }
    $seen.query = $Ui.Query
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Start-GuiPlan -Parameters @{ Plan = @() }
    if ($Ui.Query -or -not $Ui.QueryDue -or "$order" -ne 'plan, query stopped: True') { throw "plan: $order" }
    Wait-For { Test-QueryGone $seen.query } 5

    $Ui.Query = Start-UpdateQuery @slow
    Wait-For { $Ui.Query.State.Process }
    $process = $Ui.Query.State.Process
    Register-QueryShutdown $window
    $window.Close()
    if ($Ui.Query -or $Ui.QueryDue) { throw 'closing left the query' }
    Close-UpdateQueries
    if (-not $process.HasExited -or $Sync.StoppedQueries) { throw 'closing left winget' }
    # Stopped before winget even started: it is never started.
    $early = Start-UpdateQuery @slow
    Stop-UpdateQuery $early
    Close-UpdateQueries
    if ($Sync.StoppedQueries -or ($early.State.Process -and -not $early.State.Process.HasExited)) { throw 'an early stop left a process' }
    $watch.Elapsed.TotalSeconds -lt 25
}

Check 'apps: a winget that ignores the stop holds up the plan, not the window' {
    Add-Type -TypeDefinition @"
public class ToolboxStubborn {
    public System.Diagnostics.Process Inner;
    public int Kills;
    public void Kill() { Kills++; }
    public bool HasExited { get { return Inner.HasExited; } }
    public bool WaitForExit(int ms) { return Inner.WaitForExit(ms); }
}
"@
    $Toolbox = New-AppSandbox (New-TestApp 'a')
    $Toolbox.DryRun = $true
    $window = New-TestWindow
    $started = New-Object Collections.ArrayList
    $children = New-Object Collections.ArrayList
    function Start-UpdateQuery { [void]$started.Add(1) }
    $newQuery = {
        $info = New-Object Diagnostics.ProcessStartInfo($PowerShellExe, '-NoProfile -Command Start-Sleep 60')
        $info.UseShellExecute = $false; $info.CreateNoWindow = $true
        $stand = New-Object ToolboxStubborn
        $stand.Inner = [Diagnostics.Process]::Start($info)
        [void]$children.Add($stand.Inner)
        $state = [hashtable]::Synchronized(@{ Stop = $false; Process = $stand; Text = $null; Error = '' })
        $shell = [powershell]::Create()
        [void]$shell.AddScript('param($State) while (-not $State.Process.HasExited) { Start-Sleep -Milliseconds 50 }').AddArgument($state)
        @{ State = $state; Shell = $shell; Handle = $shell.BeginInvoke() }
    }
    $log = { $text = @(); $line = ''; while ($Sync.LogQueue.TryDequeue([ref]$line)) { $text += $line }; $text -join "`n" }
    $plan = @{ Plan = @(Step-Of 'install' @{ id = 'zz-not-there'; name = 'Zz not there' }) }
    $endPlan = { Wait-For { -not $Sync.Busy }; $Sync.Shell.Dispose(); $Sync.Shell = $null; $Ui.Running = $false }
    [void](& $log)
    try {
        # A plan starts at once, and does nothing until winget is gone.
        $query = $Ui.Query = & $newQuery
        $watch = [Diagnostics.Stopwatch]::StartNew()
        Stop-GuiQuery
        if ($watch.ElapsedMilliseconds -gt 500) { throw "stopping took $($watch.ElapsedMilliseconds) ms" }
        Start-GuiPlan -Parameters $plan
        if ($watch.ElapsedMilliseconds -gt 1500) { throw "the window waited $($watch.ElapsedMilliseconds) ms" }
        if ($query.State.Process.Kills -ne 1 -or -not $query.State.Stop -or -not $Sync.Busy) { throw 'the query was not told to stop' }
        Wait-For { $Sync.Status -match 'Waiting for the update check' }
        Start-Sleep -Milliseconds 700
        $text = & $log
        if (-not $Sync.Busy -or $text -match 'starting|would') { throw "the plan did not wait: $text" }
        $query.State.Process.Inner.Kill()
        & $endPlan
        $text = & $log
        if ($text -notmatch 'would install: Zz not there' -or $Sync.Failed) { throw "after the wait: $text" }

        # Cancel ends the wait; no new query starts beside the old winget.
        $query = $Ui.Query = & $newQuery
        Start-GuiPlan -Parameters $plan
        Wait-For { $Sync.Status -match 'Waiting for the update check' }
        Stop-ToolboxPlan
        & $endPlan
        $text = & $log
        if ($Sync.Status -ne 'Cancelled' -or $Sync.Failed -or $text -match 'would') { throw "cancel: $($Sync.Status) $text" }
        $Ui.QueryDue = $true
        Step-UpdateQuery
        if ($started.Count) { throw 'a query started beside the old winget' }
        $Sync.Cancel = $false
        if (Wait-StoppedQueries -TimeoutSec 0) { throw 'the wait has no end' }

        # Closing the window does not wait either.
        $query.State.Process.Inner.Kill()
        Wait-For { $query.Handle.IsCompleted }
        Step-UpdateQuery
        if ($started.Count -ne 1 -or $Sync.StoppedQueries) { throw 'the ended query was not cleaned up' }
        $query = $Ui.Query = & $newQuery
        Register-QueryShutdown $window
        $watch.Restart()
        $window.Close()
        if ($watch.ElapsedMilliseconds -gt 1000) { throw "closing took $($watch.ElapsedMilliseconds) ms" }
        $query.State.Process.Inner.Kill()
        Close-UpdateQueries
        -not $Sync.StoppedQueries
    } finally {
        foreach ($child in $children) { try { $child.Kill() } catch { } }
        $Sync.Cancel = $false; $Sync.StoppedQueries = @()
    }
}

Check 'apps: values reach a relaunched process unchanged' {
    . (Get-PreflightCode $RelaunchFunctions)
    # The command line of the elevated relaunch, without the elevation.
    $folder = Join-Path $testDir "round $([char]0x2019);Write-Output INJECTED;$([char]0x2019) 'trip'"
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $stub = Join-Path $folder 'toolbox.ps1'
    $out = Join-Path $testDir 'round.txt'
    Set-Content -LiteralPath $stub -Value @(
        '$lines = foreach ($v in Get-ChildItem Env:TOOLBOX_*) {'
        '    $v.Name + "=" + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($v.Value)) }'
        "[IO.File]::WriteAllLines('$($out.Replace("'", "''"))', [string[]]`$lines)")
    $vars = @{ TOOLBOX_IMPORT = Join-Path $folder "x$([char]0x2018);Write-Output INJECTED;$([char]0x2018).json" }
    $n = 0
    foreach ($text in $HostileText) { $n++; $vars["TOOLBOX_T$n"] = $text }
    $Toolbox = @{ Mode = 'headless'; BaseUrl = "https://h/$([char]0x201B);'"; ContentBase = 'https://h' }
    $made = @{}
    Use-ToolboxEnv $vars { $made.line = Get-ElevatedArguments -File $stub }
    Use-ToolboxEnv @{} {
        $proc = Start-Process -FilePath $PowerShellExe -ArgumentList $made.line -NoNewWindow -PassThru `
            -RedirectStandardOutput (Join-Path $testDir 'round.out') -RedirectStandardError (Join-Path $testDir 'round.err')
        [void]$proc.Handle
        if (-not $proc.WaitForExit(30000)) { $proc.Kill(); throw 'the child did not end' }
        $made.code = $proc.ExitCode
    }
    $said = [IO.File]::ReadAllText((Join-Path $testDir 'round.out')) + [IO.File]::ReadAllText((Join-Path $testDir 'round.err'))
    if ($made.code -ne 0 -or $said.Trim()) { throw "exit $($made.code): $said" }
    $vars.TOOLBOX_BASE = $Toolbox.BaseUrl
    $vars.TOOLBOX_KEEPOPEN = '1'
    $got = @([IO.File]::ReadAllLines($out))
    if ($got.Count -ne $vars.Count) { throw "$($got.Count) of $($vars.Count) variables" }
    foreach ($line in $got) {
        $name, $code = $line -split '=', 2
        if ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($code)) -cne $vars[$name]) { throw "$name changed" }
    }
    $true
}

Check 'apps: window buttons select updates, import, export and offer retry' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'; $c = New-TestApp 'c'
    $a.installed = $true; $b.installed = $true; $c.installed = $false
    $Toolbox = New-AppSandbox $a, $b, $c
    $window = New-TestWindow
    $mock = @{ runs = 0 }
    function Start-GuiPlan { $mock.runs++ }

    Set-AvailableUpdates @{ 'Test.b' = @{ Current = '1'; Available = '2' } }
    Show-Page 'updates'
    Invoke-Click $Ui.BtnUpdateAll
    if ((Get-StepText $Ui.Plan) -ne 'update:b') { throw "update all: $(Get-StepText $Ui.Plan)" }
    Set-GuiPlan
    Show-Page 'apps'
    $Rows['apps'][0].Cb.IsChecked = $true
    $Rows['apps'][1].Cb.IsChecked = $true
    if ($Ui.BtnUpdate.Content -ne 'Update 1') { throw "update: $($Ui.BtnUpdate.Content)" }

    $list = Get-ExportSelection
    if ($list.FromInstalled -or ($list.apps -join ' ') -ne 'a b') { throw 'ticked export' }
    Clear-Checked 'apps'
    $list = Get-ExportSelection
    if (-not $list.FromInstalled -or ($list.apps -join ' ') -ne 'a b') { throw 'installed export' }
    $file = Join-Path $Toolbox.DataDir 'gui.json'
    Export-Selection -Path $file -List @{ apps = @('c', 'nope'); tweaks = @(); scripts = @() }
    # Import adds to the plan and leaves the ticks alone.
    $Rows['apps'][0].Cb.IsChecked = $true
    Import-Selection $file
    if ((Get-StepText $Ui.Plan) -ne 'install:c' -or (@(Get-Checked 'apps' | ForEach-Object { $_.id }) -join ' ') -ne 'a' -or
        (Get-LogText) -notmatch 'skipped: apps:nope') { throw 'import' }
    Set-GuiPlan
    Show-Page 'apps'
    Open-Detail 'a'
    Invoke-DetailCommand 'reinstall'
    if ((Get-StepText $Ui.Plan) -ne 'install:a' -or -not $Ui.Plan[0].Reinstall) { throw 'Reinstall is ignored' }
    Invoke-DetailCommand 'uninstall'
    if ((Get-StepText $Ui.Plan) -ne 'uninstall:a' -or $Ui.Plan[0].Reinstall) { throw 'Reinstall reached an uninstall' }
    if ($mock.runs) { throw 'something ran' }
    Set-GuiPlan
    Close-Detail

    $ok = New-Operation -Kind 'run' -Title 'Fine' -Plan @(Step-Of 'install' $a)
    $ok.status = 'done'; $ok.actions[0].status = 'ok'; Save-Operation $ok
    $bad = New-Operation -Kind 'run' -Title 'Broken' -Plan @(Step-Of 'install' $b)
    $bad.status = 'failed'; $bad.actions[0].status = 'failed'; Save-Operation $bad
    Show-LoadedPage 'history'
    foreach ($id in $ok.id, $bad.id) {
        $retry = @($Ui.HistoryRows[$id].Actions.Children | Where-Object { $_.Tag -eq "retry|$id" }).Count
        if ($retry -ne [int]($id -eq $bad.id)) { throw "retry button for $id" }
    }
    $true
}

Check 'apps: window renders at both sizes' {
    $Toolbox = New-AppSandbox @()
    $Toolbox.Manifest = Get-ToolboxManifest
    $apps = @($Toolbox.Manifest.apps)
    foreach ($app in $apps) { $app.installed = $app.id -in '7zip', 'git', 'brave', 'bitwarden'; $app.installedVersion = '26.03' }
    $window = New-TestWindow
    Set-AvailableUpdates @{ 'Mozilla.Firefox' = @{ Current = '155.0'; Available = '156.0.1' }; 'Git.Git' = @{ Current = '2.54.0'; Available = '2.56.1.2' } }
    $Ui.RestartPending.Visibility = 'Visible'
    foreach ($row in $Rows['apps']) { $row.Cb.IsChecked = $row.Id -in 'git', 'vlc' }
    Add-LogLine 'step' 'Toolbox v1.4.0 ready.'
    Add-LogLine 'dim' 'Update check: 2 catalog app(s) have an update.'

    $op = New-Operation -Kind 'run' -Title 'Dev machine' -Plan @((Step-Of 'update' $apps[0]), (Step-Of 'install' $apps[1]), (Step-Of 'install' $apps[2]))
    $op.status = 'failed'
    $op.actions[0].status = 'ok'; $op.actions[0].versionBefore = '26.03'; $op.actions[0].versionAfter = '26.06'; $op.actions[0].reboot = $true
    $op.actions[1].status = 'skipped'; $op.actions[1].reason = 'installed'
    $op.actions[2].status = 'failed'
    Save-Operation $op
    Open-HistoryRow $op.id
    Show-LoadedPage 'history'

    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    foreach ($size in @(960, 640), @(1280, 800)) {
        foreach ($tab in @(0, 'apps'), @(3, 'history')) {
            $Ui.Tabs.SelectedIndex = $tab[0]
            $path = Join-Path $shots ('{0}-{1}x{2}.png' -f $tab[1], $size[0], $size[1])
            Save-WindowImage $window $size[0] $size[1] $path
            if ((Get-Item -LiteralPath $path).Length -lt 10000) { throw "empty image $path" }
        }
        # Every control of the toolbar, the button row and the frame is inside the window.
        $Ui.Tabs.SelectedIndex = 0
        Save-WindowImage $window $size[0] $size[1] (Join-Path $Toolbox.DataDir 'probe.png')
        foreach ($name in 'BtnLists', 'CategoryBox', 'SearchBox', 'RestartPending', 'BtnInstall', 'BtnUpdate',
                          'BtnUninstall', 'BtnAppsNone') {
            $element = $Ui[$name]
            $box = $element.TransformToAncestor($window.Content).TransformBounds(
                (New-Object Windows.Rect($element.RenderSize)))
            if ($box.Width -le 0 -or $box.Right -gt $size[0] -or $box.Bottom -gt $size[1]) { throw "$name is cut off at $($size[0])x$($size[1]): $box" }
            if ($name -like 'Btn*') {
                $limit = $Ui.Tabs.TransformToAncestor($window.Content).Transform((New-Object Windows.Point($Ui.Tabs.ActualWidth, 0))).X
                if ($box.Right -gt $limit) { throw "$name leaves its column: $box" }
            }
        }
    }
    $true
}

# Third group: the built scripts, one child process per case.
$CheckGroup = 'apps-headless'

Check 'apps: the build stops on a circular requirement' {
    $copy = Join-Path $testDir ('build-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path (Join-Path $copy 'tools') -Force | Out-Null
    foreach ($item in 'build.ps1', 'src', 'catalog', 'payloads') { Copy-Item (Join-Path $root $item) $copy -Recurse }
    Copy-Item (Join-Path $root 'tools\release-lib.ps1') (Join-Path $copy 'tools')
    Copy-Item (Join-Path $root 'toolbox.config.example.json') (Join-Path $copy 'toolbox.config.json')
    Set-Content -LiteralPath (Join-Path $copy 'catalog\apps\zz.json') -Value (
        '[{"id":"x1","name":"X1","requires":["x2"],"install":[]},{"id":"x2","name":"X2","requires":["x1"],"install":[]}]')
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'   # the child writes to stderr
    try { $out = & $PowerShellExe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copy 'build.ps1') 2>&1 | Out-String }
    finally { $ErrorActionPreference = $saved }
    $LASTEXITCODE -ne 0 -and ($out -replace '\s+', '') -match 'requireeachother'
}

Check 'apps: headless rejects combinations that make no sense' {
    # The rules are tested as a function; this is that the built script obeys them.
    $file = Join-Path $testDir 'refused.json'
    foreach ($case in @(
        @{ TOOLBOX_ACTION = 'update' }, @{ TOOLBOX_RETRY = 'last'; TOOLBOX_APPS = 'git' },
        @{ TOOLBOX_UPDATES = '1'; TOOLBOX_ACTION = 'update'; TOOLBOX_APPS = 'git' }, @{ TOOLBOX_UPDATES = '1'; TOOLBOX_RESTORE = 'last' },
        @{ TOOLBOX_UPDATES = '1'; TOOLBOX_EXPORT = $file }, @{ TOOLBOX_EXPORT = $file; TOOLBOX_ACTION = 'install' })) {
        $r = Invoke-BuiltScript $case
        if ($r.ExitCode -ne 2 -or $r.Output -match 'would|winget' -or $r.Output -notmatch 'cannot be combined|needs TOOLBOX_APPS') {
            throw "$($case.Keys -join '+'): $($r.ExitCode) $($r.Output)"
        }
    }
    if (Test-Path -LiteralPath $file) { throw 'a refused export was written' }
    $r = Invoke-BuiltScript @{ TOOLBOX_LIST = 'short'; TOOLBOX_UPDATES = '1'; TOOLBOX_RESTORE = 'last'; TOOLBOX_ACTION = 'uninstall' }
    $r.ExitCode -eq 0 -and $r.Output -match 'PRESETS' -and $r.Output -notmatch 'would'
}

Check 'apps: headless lists and updates, through a stand-in winget' {
    $dir = Join-Path $testDir ('wg-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    # A real executable, because Toolbox looks for winget.exe on PATH.
    Add-Type -OutputType ConsoleApplication -OutputAssembly (Join-Path $dir 'winget.exe') -TypeDefinition @'
public static class FakeWinget {
    public static int Main(string[] args) {
        if (string.Join(" ", args) != "upgrade --accept-source-agreements --disable-interactivity") return 5;
        System.Console.WriteLine("Name  Id         Version  Available  Source");
        System.Console.WriteLine("Git   Git.Git    2.54.0   2.56.1     winget");
        return 0;
    }
}
'@
    $savedPath = $env:PATH
    try {
        $env:PATH = "$dir;$savedPath"
        $r = Invoke-BuiltScript @{ TOOLBOX_UPDATES = '1'; TOOLBOX_DRYRUN = '0' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'git\s+2\.54\.0 -> 2\.56\.1') { throw $r.Output }
        $r = Invoke-BuiltScript @{ TOOLBOX_ACTION = 'update'; TOOLBOX_APPS = 'all' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'would update: Git' -or [regex]::Matches($r.Output, 'would').Count -ne 1) { throw $r.Output }
        $r = Invoke-BuiltScript @{ TOOLBOX_ACTION = 'update'; TOOLBOX_PRESET = 'dev' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'tweaks and scripts cannot be updated' -or $r.Output -match 'would tweak|would script') { throw $r.Output }
        $r = Invoke-BuiltScript @{ TOOLBOX_ACTION = 'update'; TOOLBOX_APPS = 'vlc' }
        $r.ExitCode -eq 0 -and $r.Output -match 'Nothing to update' -and $r.Output -notmatch 'would'
    } finally { $env:PATH = $savedPath }
}

$CheckGroup = 'apps-lists'

Check 'apps: headless export, import and retry' {
    $saved = $env:ProgramData
    $env:ProgramData = Join-Path $testDir ('pd-' + [guid]::NewGuid().ToString('N'))
    $Toolbox = New-Sandbox
    $Toolbox.HistoryDir = Join-Path $env:ProgramData 'Toolbox\history'
    $file = Join-Path $Toolbox.DataDir 'out.json'
    try {
        $r = Invoke-BuiltScript @{ TOOLBOX_EXPORT = $file; TOOLBOX_DRYRUN = '0' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'Saved \d+') { throw $r.Output }
        $written = Read-ListFile $file $script:Catalog
        if ($written.Unknown.Count -or $written.tweaks.Count) { throw 'export content' }
        $before = [IO.File]::ReadAllText($file)
        $r = Invoke-BuiltScript @{ TOOLBOX_EXPORT = $file; TOOLBOX_DRYRUN = '0' }
        if ($r.ExitCode -ne 2 -or [IO.File]::ReadAllText($file) -cne $before) { throw 'export replaced a file' }

        Set-Content -LiteralPath $file -Value '{"schema":1,"name":"Mine","apps":["git","zzz"],"tweaks":["dark-mode"]}'
        $r = Invoke-BuiltScript @{ TOOLBOX_IMPORT = $file; TOOLBOX_REINSTALL = '1' }
        if ($r.ExitCode -ne 2 -or $r.Output -notmatch 'unknown id: apps:zzz' -or $r.Output -notmatch 'would install: Git' -or
            $r.Output -notmatch 'would tweak') { throw $r.Output }
        $r = Invoke-BuiltScript @{ TOOLBOX_IMPORT = $file; TOOLBOX_ACTION = 'uninstall' }
        if ($r.Output -notmatch 'would uninstall: Git' -or $r.Output -notmatch 'would untweak') { throw $r.Output }
        Set-Content -LiteralPath $file -Value '{"schema":1,"apps":"git"}'
        $r = Invoke-BuiltScript @{ TOOLBOX_IMPORT = $file }
        if ($r.ExitCode -ne 2 -or $r.Output -notmatch 'Cannot import' -or $r.Output -match 'would') { throw $r.Output }

        $r = Invoke-BuiltScript @{ TOOLBOX_PRESET = 'technician'; TOOLBOX_APPS = 'sshfs-win'; TOOLBOX_REINSTALL = '1' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'would install: CrystalDiskMark' -or $r.Output -notmatch 'would install: SSHFS-Win') { throw $r.Output }

        $op = New-Operation -Kind 'run' -Title 'Sample' -Plan @(
            (Step-Of 'tweak' @{ id = 'dark-mode'; name = 'Old name' }), (Step-Of 'script' @{ id = 'gone'; name = 'Gone script' }))
        $op.status = 'failed'; foreach ($action in $op.actions) { $action.status = 'failed' }
        Save-Operation $op
        $r = Invoke-BuiltScript @{ TOOLBOX_RETRY = 'last' }
        if ($r.ExitCode -ne 0 -or $r.Output -notmatch 'would tweak' -or $r.Output -notmatch 'Gone script is no longer in the catalog') { throw $r.Output }
        $restore = New-Operation -Kind 'restore' -Title 'Restore: Sample' -SourceId $op.id -Plan @(Step-Of 'script' @{ id = 's' })
        $restore.status = 'failed'; Save-Operation $restore
        foreach ($wanted in $restore.id, '20000101-000000-0000', '..\x') {
            $r = Invoke-BuiltScript @{ TOOLBOX_RETRY = $wanted }
            if ($r.ExitCode -ne 2 -or $r.Output -match 'would') { throw "retry $wanted : $($r.Output)" }
        }
        @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count -eq 2
    } finally { $env:ProgramData = $saved }
}
