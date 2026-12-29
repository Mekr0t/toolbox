# Loaded by smoke-test.ps1. No real installers, services, tasks or power plans.
function Assert-Fails {
    param([scriptblock] $Run, [string] $Pattern)
    try { & $Run | Out-Null }
    catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected failure matching $Pattern"
}

$CheckGroup = 'listing'
Check 'invalid action stops before planning' {
    $r = Invoke-BuiltScript @{ TOOLBOX_ACTION='uninstal'; TOOLBOX_APPS='git'; TOOLBOX_DRYRUN='1' }
    $r.ExitCode -eq 2 -and $r.Output -match 'Invalid TOOLBOX_ACTION' -and $r.Output -notmatch 'would install'
}

Check 'case variants share one task' {
    $r = Invoke-BuiltScript @{ TOOLBOX_APPS='git,GIT,Git'; TOOLBOX_DRYRUN='1'; TOOLBOX_REINSTALL='1' }
    $r.ExitCode -eq 0 -and [regex]::Matches($r.Output,'would install: Git').Count -eq 1
}

$CheckGroup = 'regression'
Check 'missing WinGet package tries fallback, absent uninstall is OK' {
    function Initialize-Winget { $true }
    function Get-WingetPath { 'mock' }
    function Invoke-Cli {
        param($FilePath,$Arguments,$SuccessCodes)
        @{ Success=($SuccessCodes -contains -1978335212); ExitCode=-1978335212; Output='No packages found' }
    }
    $probe = @{ used=$false }
    function Install-ViaChoco { $probe.used=$true; $true }
    $app = @{ name='mock'; install=@(@{type='winget';id='mock'},@{type='choco';id='mock'}) }
    (Install-CatalogApp $app) -and $probe.used -and (Uninstall-ViaWinget mock)
}

Check 'only a reinstall forces the package managers' {
    function Initialize-Winget { $true }
    function Initialize-Choco { $true }
    function Get-WingetPath { 'winget' }
    $asked = New-Object Collections.ArrayList
    function Invoke-Cli { param($FilePath, $Arguments, $SuccessCodes) [void]$asked.Add("$FilePath $Arguments"); @{ Success = $false; ExitCode = 1; Output = '' } }
    $app = @{ name = 'mock'; install = @(@{ type = 'winget'; id = 'mock'; args = '--scope machine' }, @{ type = 'choco'; id = 'mock' }) }
    [void](Install-CatalogApp $app)
    if ($asked.Count -ne 2 -or ($asked -join ' ') -match '--force') { throw ($asked -join ' / ') }
    $asked.Clear()
    [void](Install-CatalogApp $app $true)
    $asked.Count -eq 2 -and $asked[0] -match '--scope machine --force$' -and $asked[1] -match ' --force$'
}

Check 'Appx partial failures reach the caller' {
    function Get-AppxPackage { @{Name='Test';PackageFullName='Mock.Test'} }
    function Remove-AppxPackage { throw 'access denied' }
    function Get-AppxProvisionedPackage { }
    -not (Uninstall-ViaAppx 'Test')
}

Check 'missing WinGet and failed maintenance commands fail their scripts' {
    function Get-WingetPath { $null }
    function Invoke-Cli { @{Success=$false; ExitCode=42} }
    Assert-Fails { Invoke-CatalogScript @{run='payloads/update-all.ps1'} } 'winget unavailable'
    Assert-Fails { Invoke-CatalogScript @{run='payloads/repair-system.ps1'} } 'exit 42'
    $true
}

Check 'the network reset survives the one value Windows protects, and nothing worse' {
    $reply = @{ Code = 1; Output = ("Resetting , OK!`r`n" * 33) + "Resetting , failed.`r`nAccess is denied.`r`n" }
    function Invoke-Cli {
        param($FilePath, $Arguments, $SuccessCodes = @(0), [switch] $Quiet)
        $code = if ($Arguments -eq 'int ip reset') { $reply.Code } else { 0 }
        @{ Success = $SuccessCodes -contains $code; ExitCode = $code; Output = $reply.Output }
    }
    $script = @{ run = 'payloads/flush-network.ps1' }
    if (-not (Invoke-CatalogScript $script)) { throw 'the usual case' }
    $reply.Output = "The requested operation requires elevation.`r`n"
    Assert-Fails { Invoke-CatalogScript $script } 'exit 1'
    $reply.Code = 5
    Assert-Fails { Invoke-CatalogScript $script } 'exit 5'
    $true
}

Check 'worker counts a failed payload and continues' {
    $plan = @(
        @{ Kind='script'; Item=@{name='Missing';run='payloads/_absent.ps1'} }
        @{ Kind='untweak'; Item=@{id='_never_applied'} }
    )
    function Start-InstallerGuard { }   # the real one writes to HKLM
    if (-not (Start-ToolboxPlan $plan)) { throw 'worker refused' }
    if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
    $Sync.Shell.Dispose()
    $Sync.Shell = $null
    $Sync.Failed -eq 1 -and $Sync.Done -eq 2 -and -not $Sync.Busy
}

Check 'cancel reports processed count rather than success' {
    $Sync = @{ Cancel=$false; Busy=$true; Done=0; Progress=0 }
    $Plan = @(@{Kind='script';Item=@{}},@{Kind='script';Item=@{}})
    $lines = [Collections.ArrayList]::new()
    function Write-Log { [void]$lines.Add($args[0]) }
    function Invoke-CatalogScript { $Sync.Cancel=$true; $true }
    function Start-InstallerGuard { }   # the real one writes to HKLM
    & $WorkerBody
    $Sync.Status -like 'Cancelled*' -and $Sync.Progress -eq 50 -and -not ($lines -match 'succeeded')
}

Check 'backup precedes first write, survives failed undo and preserves first value' {
    $test = @{id=[string][guid]::NewGuid();registry=@(@{path='mock';name='Value';value=2})}
    $file = Get-TweakBackupPath $test.id
    $state = @{value=1}
    function Get-RegSnapshot { @{kind='registry';name='Value';path='mock';value=$state.value;existed=$true} }
    function Set-RegValue {
        if (-not (Test-Path -LiteralPath $file)) { throw 'write before backup' }
        $state.value=2
    }
    function Restore-RegSnapshot { throw 'restore denied' }
    try {
        Set-CatalogTweak $test | Out-Null
        Set-CatalogTweak $test | Out-Null
        Assert-Fails { Undo-CatalogTweak $test } 'restore denied'
        (Test-Path -LiteralPath $file) -and (Get-TweakBackup $test.id)[0].value -eq 1
    } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}

Check 'backup failure prevents any mutation' {
    $state = @{written=$false}
    function Get-RegSnapshot { @{kind='registry'} }
    function Save-TweakBackup { throw 'no space' }
    function Set-RegValue { $state.written=$true }
    Assert-Fails { Set-CatalogTweak @{id='_nospace';registry=@(@{path='mock'})} } 'no space'
    -not $state.written
}

Check 'task states and running service round-trip' {
    $tweak = @{id=[string][guid]::NewGuid(); tasks=@('\Mock\On','\Mock\Off'); services=@(@{name='Mock'})}
    $states = @{ On='Ready'; Off='Disabled'; Running=$true; Startup='Automatic' }
    function Get-ScheduledTask { param($TaskName,$TaskPath) @{ State=$states[$TaskName] } }
    function Disable-ScheduledTask { param($TaskName,$TaskPath) $states[$TaskName]='Disabled' }
    function Enable-ScheduledTask { param($TaskName,$TaskPath) $states[$TaskName]='Ready' }
    function Get-Service { @{ StartType='Automatic'; Status='Running' } }
    function Set-Service { param($Name,$StartupType) $states.Startup=$StartupType }
    function Stop-Service { $states.Running=$false }
    function Start-Service { $states.Running=$true }
    try {
        Set-CatalogTweak $tweak | Out-Null
        if ($states.On -ne 'Disabled' -or $states.Running) { throw 'apply failed' }
        Undo-CatalogTweak $tweak | Out-Null
        $states.On -eq 'Ready' -and $states.Off -eq 'Disabled' -and $states.Running -and $states.Startup -eq 'Automatic'
    } finally { Remove-Item -LiteralPath (Get-TweakBackupPath $tweak.id) -Force -ErrorAction SilentlyContinue }
}

Check 'context menu restores default value and preserves unrelated data' {
    $key = 'HKCU:\Software\ToolboxTest-' + [guid]::NewGuid()
    $test = @{id=[string][guid]::NewGuid();registry=@(@{path=$key;name='';type='String';value='';removeEmptyKey=$true})}
    try {
        Set-RegValue $key 'Other' 'String' 'keep'
        Set-CatalogTweak $test | Out-Null
        if (-not (Get-RegSnapshot $key '').existed) { throw 'default not set' }
        Undo-CatalogTweak $test | Out-Null
        if ((Get-RegSnapshot $key '').existed) { throw 'default not removed' }
        Set-RegValue $key '' 'String' 'original'
        Set-CatalogTweak $test | Out-Null
        Undo-CatalogTweak $test | Out-Null
        (Get-RegSnapshot $key '').value -eq 'original' -and (Get-RegSnapshot $key 'Other').value -eq 'keep'
    } finally {
        Remove-Item -LiteralPath $key -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Get-TweakBackupPath $test.id) -Force -ErrorAction SilentlyContinue
    }
}

Check 'restore point frequency restored even when checkpoint fails' {
    $state = @{value=90}
    function Enable-ComputerRestore {}
    function Get-RegSnapshot { @{value=$state.value} }
    function Set-RegValue { $state.value=0 }
    function Checkpoint-Computer { throw 'checkpoint failed' }
    function Restore-RegSnapshot { $state.value=$args[0].value }
    Assert-Fails { Invoke-Payload 'payloads/create-restore-point.ps1' } 'checkpoint failed'
    $state.value -eq 90
}

Check 'power plan is reused and prior GUID restored' {
    $Toolbox = $Toolbox.Clone()
    $Toolbox.BackupDir = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid()))).FullName
    $old = [string][guid]::NewGuid()
    $mockPower = @{active=$old;list=$old;copies=0}
    function Invoke-CheckedCli {
        $parts = $args[1].Split(' ')
        switch ($parts[0]) {
            '/list' { @{Output=$mockPower.list} }
            '/getactivescheme' { @{Output=$mockPower.active} }
            '/duplicatescheme' { $mockPower.copies++; $mockPower.list += ' ' + $parts[2] }
            '/setactive' { $mockPower.active=$parts[1] }
            '/delete' { $mockPower.list=$old }
            default { throw 'unexpected command' }
        }
    }
    $tweak = @($Toolbox.Manifest.tweaks | Where-Object { $_.id -eq 'ultimate-power-plan' })[0]
    Set-CatalogTweak $tweak | Out-Null
    Set-CatalogTweak $tweak | Out-Null
    Undo-CatalogTweak $tweak | Out-Null
    Remove-Item -LiteralPath $Toolbox.BackupDir
    $mockPower.copies -eq 1 -and $mockPower.active -eq $old -and $mockPower.list -eq $old
}

Check 'scheduled copy rejects modified launcher inputs' {
    $Toolbox = $Toolbox.Clone()
    $Toolbox.Version = $Toolbox.Manifest.version
    $folder = Join-Path $Toolbox.DataDir ([guid]::NewGuid().ToString())
    try {
        Save-ReapplySnapshot -Folder $folder -Preset 'fresh-install'
        $launcher = Join-Path $folder 'payloads/reapply-local.ps1'
        # Replace the entry point with a harmless probe, never run the installer.
        Set-Content -LiteralPath (Join-Path $folder 'toolbox.ps1') -Value "throw 'probe reached'"
        Assert-Fails { & $launcher -Preset fresh-install } 'snapshot changed'
        Test-Path -LiteralPath (Join-Path $folder 'payloads/restart-explorer.ps1')
    } finally {
        if ((Split-Path -Parent $folder) -eq $Toolbox.DataDir -and (Test-Path -LiteralPath $folder)) {
            Remove-Item -LiteralPath $folder -Recurse -Force
        }
    }
}

Check 'cleanup targets only old loose files in Temp' {
    $probe = @{ removed=@(); scanned=@() }
    function Get-Item { @{Attributes=0} }
    function Test-Path { $true }
    function Get-ChildItem {
        param($LiteralPath,[switch]$File,[switch]$Force,[switch]$Recurse)
        if ($Recurse -or -not $File) { throw 'unsafe scan' }
        $probe.scanned += $LiteralPath
        @{FullName='recent';LastWriteTime=(Get-Date);Attributes=0}
        @{FullName='link';LastWriteTime=(Get-Date).AddDays(-10);Attributes=1024}
        @{FullName='old';LastWriteTime=(Get-Date).AddDays(-10);Attributes=0;Length=100}
    }
    function Remove-Item { param($LiteralPath) $probe.removed += $LiteralPath }
    Invoke-Payload 'payloads/clean-temp.ps1' | Out-Null
    ($probe.removed -join ',') -eq 'old,old' -and -not ($probe.scanned -notmatch '\\Temp$')
}

Check 'failed undo payload keeps backup for retry' {
    $id = [guid]::NewGuid().ToString()
    $file = Get-TweakBackupPath $id
    function Restore-RegSnapshot {}
    function Invoke-Payload { throw 'refresh failed' }
    try {
        Save-TweakBackup $id @(@{kind='registry';name='Mock'})
        Assert-Fails { Undo-CatalogTweak @{id=$id;undo='mock'} } 'refresh failed'
        Test-Path -LiteralPath $file
    } finally { Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue }
}

Check 'legacy task backup never enables an unknown original state' {
    $id = [guid]::NewGuid().ToString()
    function Enable-ScheduledTask { throw 'unexpected enable' }
    function Disable-ScheduledTask { throw 'unexpected disable' }
    Save-TweakBackup $id @(@{kind='task';name='\Mock\Unknown'})
    Undo-CatalogTweak @{id=$id}
}
