# Loaded by smoke-test.ps1 after history-tests.ps1 and plan-tests.ps1, whose
# helpers it uses. Registry work stays in disposable HKCU keys and "the profile"
# is a temp folder. Restore points, installers and programs that would open are
# mocked; one small file goes to the real Recycle Bin.

$CheckGroup = 'backups'

function Get-StateText {
    param([object[]] $Preview)
    @($Preview | ForEach-Object { $_.State }) -join ' '
}

function New-FakeProfile {
    $dir = Join-Path $testDir ('p-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $dir
}

function Set-TestFile {
    param([string] $Path, [string] $Text)
    [void][IO.Directory]::CreateDirectory((Split-Path $Path))
    [IO.File]::WriteAllText($Path, $Text)
}

function New-WingetJson {
    param([object[]] $Ids)
    ConvertTo-Json -Depth 6 -InputObject @{ Sources = @(@{ Packages = @($Ids | ForEach-Object { @{ PackageIdentifier = $_ } }); SourceDetails = @{ Name = 'winget' } }) }
}

function New-Record {
    # An app or script action as a finished run leaves it.
    param([string] $Kind, [string] $Id, $Before, $After, [string] $Status = 'ok', [string] $Type = 'winget')
    @{ kind = $Kind; item = @{ id = $Id; name = "Name $Id"; install = @(@{ type = $Type; id = $Id }) }; status = $Status
       entries = @(); installedBefore = $Before; installedAfter = $After; restored = $false }
}

Check 'backups: a part of a run is restored, in two goes, and a part of that restore again' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        foreach ($name in 'A', 'B', 'C') { Set-RegValue $key $name 'DWord' 1 }
        Invoke-Worker @('A', 'B', 'C' | ForEach-Object { Step-Of 'tweak' (New-RegTweak "t$_" $key @{ $_ = 2 }) }) | Out-Null
        $x = (Get-Newest).id
        $values = { @('A', 'B', 'C' | ForEach-Object { (Get-RegSnapshot $key $_).value }) -join '' }
        $flags = { param($Id) @((Read-Operation $Id).actions | ForEach-Object { [int][bool]$_.restored }) -join '' }

        $r = Invoke-Worker -Restore $x -Only 1
        if ($r.Failed -or (& $values) -ne '212' -or (& $flags $x) -ne '010') { throw "first part: $(& $values) $($r.Log)" }
        if ((Get-StateText @(Get-RestorePreview (Read-Operation $x))) -ne 'restorable restored restorable') { throw 'preview after the first part' }
        $r = Invoke-Worker -Restore $x -Only 0, 1, 2
        if ($r.Failed -or (& $values) -ne '111' -or (& $flags $x) -ne '111' -or $r.Log -notmatch 'tB : already restored, ignored') { throw "second part: $($r.Log)" }

        # The second restore did C first, so its action 0 is C and 1 is A.
        $y = (Get-Newest).id
        $r = Invoke-Worker -Restore $y -Only 1
        if ($r.Failed -or (& $values) -ne '211' -or (& $flags $x) -ne '011' -or (& $flags $y) -ne '01') { throw "restore of a restore: $(& $values) $(& $flags $x)" }
        # Restore again: only A is left to do in the original.
        $r = Invoke-Worker -Restore $x
        $r.Failed -eq 0 -and (& $values) -eq '111' -and (& $flags $x) -eq '111'
    } finally { Remove-TestKey $key }
}

Check 'backups: hostile indexes are ignored and logged, and an empty selection restores nothing' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'V' 'DWord' 1
        function Invoke-CatalogScript { $true }
        Invoke-Worker @((Step-Of 'tweak' (New-RegTweak 't' $key @{ V = 2 })), (Step-Of 'script' @{ id = 's'; name = 'S' })) | Out-Null
        $x = (Get-Newest).id
        foreach ($bad in @(@(), $null, @($null), -1, 2, '0', 0.0, 0.4, $true, 99999999999, 'x; calc', @{ a = 1 }, ('z' * 5000), "a`nb$([char]0x202E)", 1)) {
            $r = Invoke-Worker -Restore $x -Only $bad
            if ((Get-RegSnapshot $key 'V').value -ne 2 -or $r.Failed -or $r.Status -ne 'Nothing left to restore') { throw "'$bad' did something: $($r.Log)" }
            if (@($bad).Count -and $r.Log -notmatch 'ignored|cannot be restored') { throw "'$bad' was not reported: $($r.Log)" }
            if ($r.Log.Length -gt 400 -or $r.Log.Contains([string][char]0x202E)) { throw 'the raw value reached the log' }
        }
        $r = Invoke-Worker -Restore $x -Only @(7, 'no', 0, 0)
        $r.Failed -eq 0 -and (Get-RegSnapshot $key 'V').value -eq 1 -and @((Get-Newest).actions).Count -eq 1
    } finally { Remove-TestKey $key }
}

Check 'backups: an app is restored when it is named, and only then' {
    $Toolbox = New-Sandbox
    $world = @{ a = $false; b = $false }
    $calls = New-Object Collections.ArrayList
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Install-CatalogApp { param($App) $world[$App.id] = $true; $true }
    function Uninstall-CatalogApp { param($App) [void]$calls.Add($App.id); $world[$App.id] = $false; $true }
    Invoke-Worker @('a', 'b' | ForEach-Object { Step-Of 'install' @{ id = $_; name = $_; install = @(@{ type = 'winget'; id = $_ }) } }) | Out-Null
    $x = (Get-Newest).id
    $r = Invoke-Worker -Restore $x -Only 1
    if ($r.Failed -or ($calls -join ' ') -ne 'b') { throw "$calls : $($r.Log)" }
    $none = Invoke-Worker -Restore $x -Only @()
    $none.Status -eq 'Nothing left to restore' -and $calls.Count -eq 1
}

Check 'backups: the preview names every state of a tweak and changes nothing' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        foreach ($name in 'free', 'done', 'late', 'back', 'both1', 'both2') { Set-RegValue $key $name 'DWord' 1 }
        Set-RegValue $key 'had' 'DWord' 2
        $ids = 'free', 'done', 'late', 'back', 'had'
        Invoke-Worker @(@($ids | ForEach-Object { Step-Of 'tweak' (New-RegTweak $_ $key @{ $_ = 2 }) }) +
            (Step-Of 'tweak' (New-RegTweak 'both' $key @{ both1 = 2; both2 = 2 }))) | Out-Null
        $x = (Get-Newest).id
        if ((Invoke-Worker -Restore $x -Only 1).Failed) { throw 'restore failed' }
        Set-RegValue $key 'late' 'DWord' 9
        Set-RegValue $key 'back' 'DWord' 1
        Set-RegValue $key 'both1' 'DWord' 9

        $file = [IO.File]::ReadAllText((Get-OperationPath $x))
        $op = Read-Operation $x
        $skipped = New-Record 'tweak' 'never' $null $null 'skipped'
        $op.actions = @($op.actions) + $skipped
        function Set-RegValue { throw 'the preview wrote' }
        function Save-Operation { throw 'the preview saved' }
        $view = @(Get-RestorePreview $op)
        Assert-Text (Get-StateText $view) 'restorable restored changed same nothing restorable nothing'
        Assert-Text (@($view | ForEach-Object { "$($_.Index)$($_.Item.id):$($_.Before)>$($_.After)" }) -join ' ') `
            '0free:off>on 1done:off>off 2late:off>off 3back:off>off 4had:on>on 5both:off>partly 6never:unknown>unknown'
        if ($view[0].Partly -or -not $view[5].Partly) { throw 'Partly' }

        # The preview and the restore agree, being the same rules.
        $sum = Get-HistorySummary $op $view
        if ("$($sum.Tweaks) $($sum.UndoTweaks) $($sum.ChangedTweaks) $($sum.RestoredTweaks)" -ne '7 2 1 1') { throw 'summary' }

        # Another account: its values cannot be read, whatever ours are.
        function Get-CurrentSid { 'S-1-5-21-other' }
        $view = @(Get-RestorePreview $op)
        Assert-Text (Get-StateText $view) 'otheruser restored otheruser otheruser otheruser otheruser nothing'
        if ($view[0].Before -ne 'off' -or $view[0].After -ne 'unknown') { throw 'state of another account' }
        function Get-CurrentSid { $op.userSid }

        function Get-RegSnapshot { throw 'denied' }
        $view = @(Get-RestorePreview $op)
        if ($view[0].State -ne 'unknown' -or $view[0].After -ne 'unknown') { throw 'unreadable' }
        [IO.File]::ReadAllText((Get-OperationPath $x)) -ceq $file
    } finally { Remove-TestKey $key }
}

Check 'backups: what the preview calls restorable is what a restore then does' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        foreach ($name in 'a', 'b', 'c') { Set-RegValue $key $name 'DWord' 1 }
        Invoke-Worker @('a', 'b', 'c' | ForEach-Object { Step-Of 'tweak' (New-RegTweak $_ $key @{ $_ = 2 }) }) | Out-Null
        $x = (Get-Newest).id
        Set-RegValue $key 'b' 'DWord' 9
        $can = @(Get-RestorePreview (Read-Operation $x) | Where-Object { $_.State -eq 'restorable' } | ForEach-Object { $_.Index })
        $r = Invoke-Worker -Restore $x -Only $can
        if ($r.Failed -or ($can -join '') -ne '02') { throw "$can $($r.Log)" }
        (@('a', 'b', 'c' | ForEach-Object { (Get-RegSnapshot $key $_).value }) -join '') -eq '191' -and
        (Get-StateText @(Get-RestorePreview (Read-Operation $x))) -eq 'restored changed restored' -and
        (Get-StateText @(Get-RestorePreview (Get-Newest))) -eq 'restorable restorable'
    } finally { Remove-TestKey $key }
}

Check 'backups: odd tweak records are answered, not thrown at' {
    $Toolbox = New-Sandbox
    $gone = @{ kind = 'service'; name = 'ToolboxNoSuchService'; startup = 'Manual'; delayed = $false }
    $off = @{ kind = 'service'; name = 'ToolboxNoSuchService'; startup = 'Disabled'; delayed = $false }
    $item = @{ id = 'svc'; name = 'Svc'; services = @(@{ name = 'ToolboxNoSuchService'; startup = 'Disabled' }) }
    $make = { param($Item, $Entries, $Extra) $a = @{ kind = 'tweak'; item = $Item; status = 'ok'; entries = $Entries; restored = $false }; foreach ($k in $Extra.Keys) { $a[$k] = $Extra[$k] }; $a }
    $op = @{ id = '20260101-000000-aaaa'; kind = 'run'; status = 'done'; userSid = Get-CurrentSid; actions = @(
        (& $make $item @(@{ before = $gone; after = $off }) @{}),
        (& $make @{ id = '..\x' } @(@{ before = $gone; after = $off }) @{}),
        (& $make $item @(@{ before = @{ kind = 'mystery' }; after = $null }) @{}),
        (& $make $item @('text') @{}),
        (& $make @{ id = 'p' } @() @{ undoPayload = 'payloads/x.ps1' }),
        (& $make $item @() @{ backupRecorded = $true }),
        @{ kind = 'odd'; item = $null; status = 'ok' }) }
    $view = @(Get-RestorePreview $op)
    Assert-Text (Get-StateText $view) 'unknown unknown unknown unknown restorable nothing never'
    if ($view[0].Before -ne 'off' -or @($view | Where-Object { $null -eq $_.Index }).Count) { throw 'fields' }
    @(Get-RestorePreview @{ id = 'x'; unreadable = $true }).Count -eq 0 -and @(Get-RestorePreview $null).Count -eq 0 -and
    (Get-HistorySummary $null @()).Tweaks -eq 0
}

Check 'backups: the recorded state of a tweak follows the rules of the live one' {
    $service = @{ id = 's'; services = @(@{ name = 'One'; startup = 'Disabled' }, @{ name = 'Two'; startup = 'Disabled' }) }
    function Get-ServiceState { param($Name) if ($Name -eq 'Two' -and $two.here) { @{ startup = 'Manual' } } }
    $two = @{ here = $false }
    $one = @{ kind = 'service'; name = 'One'; startup = 'Disabled' }
    if ((Get-TweakState $service -Known @($one)) -ne 'on') { throw 'a service that never existed' }
    $two.here = $true
    if ($null -ne (Get-TweakState $service -Known @($one))) { throw 'a service without a record was guessed' }
    $reg = @{ id = 'r'; registry = @(@{ path = 'HKCU:\x'; name = 'V'; value = 1 }, @{ path = 'HKCU:\x'; name = 'W'; value = 1 }) }
    $v = @{ kind = 'registry'; path = 'HKCU:\x'; name = 'V'; existed = $true; type = 'DWord'; value = 1 }
    $w = @{ kind = 'registry'; path = 'HKCU:\x'; name = 'W'; existed = $false; type = 'DWord'; value = $null }
    if ($null -ne (Get-TweakState $reg -Known @($v))) { throw 'a value without a record was guessed' }
    (Get-TweakState $reg -Known @($v, $w)) -eq 'partly' -and
    (Get-TweakState @{ detect = @{ hibernation = $false } } -Known @(@{ kind = 'hibernation'; enabled = $false })) -eq 'on' -and
    (Get-TweakState @{ detect = @{ powerplan = @('g') } } -Known @(@{ kind = 'powerplan'; active = 'x' })) -eq 'off' -and
    $null -eq (Get-TweakState @{ detect = @{ hibernation = $false } } -Known @($one))
}

Check 'backups: a preview of every catalog tweak is quick and starts no process' {
    $Toolbox = New-Sandbox
    function Invoke-Cli { throw 'started a process' }
    $before = Get-PreviewEntryState @{ kind = 'powerplan' }
    $actions = @(foreach ($tweak in $Toolbox.Manifest.tweaks) {
        $states = @(foreach ($r in $tweak.registry) { Get-RegSnapshot $r.path $r.name }) +
                  @(foreach ($s in $tweak.services) { Get-ServiceState $s.name }) + @(foreach ($t in $tweak.tasks) { Get-TaskState $t }) +
                  @(foreach ($c in $tweak.capture) { if ($c -eq 'powerplan') { $before } else { Get-CaptureState $c } })
        @{ kind = 'tweak'; item = Get-JournalItem $tweak; status = 'ok'; restored = $false; undoPayload = $tweak.undo
           entries = @($states | Where-Object { $_ } | ForEach-Object { @{ before = $_; after = $null } }) }
    })
    $op = @{ id = '20260101-000000-aaaa'; kind = 'run'; status = 'done'; userSid = Get-CurrentSid; actions = $actions }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $view = @(Get-RestorePreview $op)
    $ms = $watch.ElapsedMilliseconds
    Write-Host "        ($($view.Count) tweaks in $ms ms)" -ForegroundColor DarkGray
    $odd = @($view | Where-Object { $_.State -ne 'same' -or $_.Before -ne $_.After } | ForEach-Object { "$($_.Item.id)=$($_.State):$($_.Before)>$($_.After)" })
    if ($odd) { throw ($odd -join ', ') }
    $view.Count -eq @($Toolbox.Manifest.tweaks).Count -and $ms -lt 5000
}

Check 'backups: apps are offered only when the run did it and the PC still shows it' {
    $app = { param($Id, $Installed, $Type = 'winget') @{ id = $Id; name = $Id; installed = $Installed; install = @(@{ type = $Type; id = "W.$Id" }) } }
    $apps = @((& $app 'added' $true), (& $app 'had' $true), (& $app 'left' $false), (& $app 'unsure' $true),
              (& $app 'gone' $false), (& $app 'back' $true), (& $app 'store' $false 'appx'), (& $app 'became' $false 'appx'), @{ id = 'unscanned' })
    $op = @{ id = '20260101-000000-aaaa'; kind = 'run'; status = 'failed'; userSid = 's'; actions = @(
        (New-Record 'install' 'added' $false $true), (New-Record 'install' 'had' $true $true), (New-Record 'install' 'left' $false $true),
        (New-Record 'install' 'unsure' $null $true), (New-Record 'install' 'old' $false $true), (New-Record 'install' 'unscanned' $false $true),
        (New-Record 'uninstall' 'gone' $true $false), (New-Record 'uninstall' 'back' $true $false), (New-Record 'uninstall' 'store' $true $false 'ok' 'appx'),
        (New-Record 'uninstall' 'became' $true $false), (New-Record 'uninstall' 'oldgone' $true $false), (New-Record 'uninstall' 'not' $false $false),
        (New-Record 'update' 'had' $true $true), (New-Record 'script' 'x' $null $null 'failed'), (New-Record 'install' 'bad' $false $false 'failed'),
        (New-Record 'install' 'late' $null $null 'skipped')) }
    $view = @(Get-RestorePreview $op -Apps $apps)
    Assert-Text (Get-StateText $view) ('restorable nothing same unknown unknown unknown ' +
        'restorable same never never unknown nothing never never nothing nothing')
    $sum = Get-HistorySummary $op $view
    Assert-Text "$($sum.Apps) $($sum.Updates) $($sum.Scripts) $($sum.Failed) $($sum.Retry) $($sum.RemoveApps) $($sum.ReinstallApps)" '15 1 1 2 3 added gone'
    $found = Get-AppReversalSteps $op $view $apps
    Assert-Text (@($found.Steps | ForEach-Object { "$($_.Kind):$($_.Item.id):$($_.Item.install[0].id)" }) -join ' ') 'uninstall:added:W.added install:gone:W.gone'
    Assert-Text (@($found.Missing | ForEach-Object { "$($_.Id)=$($_.Name)" }) -join ' ') 'old=Name old oldgone=Name oldgone'
    # Without a scan nothing is claimed.
    (Get-StateText @(Get-RestorePreview $op)) -notmatch 'restorable|same' -and @(Add-PlanSteps -Steps $found.Steps -Apps $apps).Count -eq 2
}

Check 'backups: the list of recorded tweak states' {
    $Toolbox = New-Sandbox
    $make = {
        param($Title, $Minutes, $Actions, $Kind = 'run')
        $op = New-Operation -Kind $Kind -Title $Title -Plan @()
        $op.status = 'done'; $op.started = [DateTime]::UtcNow.AddMinutes($Minutes).ToString('o'); $op.actions = $Actions
        Save-Operation $op
    }
    $done = @{ kind = 'tweak'; item = @{ id = 'a' }; status = 'ok'; entries = @(@{ before = @{}; after = $null }); restored = $true }
    $open = $done.Clone(); $open.restored = $false
    $idle = $done.Clone(); $idle.restored = $false; $idle.entries = @()
    & $make 'None' -4 @($idle)
    & $make 'Apps' -3 @(New-Record 'install' 'x' $false $true)
    & $make 'Restored' -2 @($done, $idle)
    & $make 'Open' -1 @($done, $open, (New-Record 'script' 's' $null $null))
    [IO.File]::WriteAllText((Join-Path $Toolbox.HistoryDir '20200102-030405-aaaa.json'), '{ junk')
    $list = @(Get-TweakBackupList)
    Assert-Text (@($list | ForEach-Object { "$($_.Title)/$($_.State)/$($_.Tweaks)" }) -join ' ') 'Open/restorable/2 Restored/restored/2 None/none/1 /unreadable/0'
    $list[0].Started -is [DateTime] -and ([DateTime]::Now - $list[0].Started).TotalMinutes -lt 3 -and
    $list[3].Started -eq [DateTime]'2020-01-02 03:04:05' -and $list[0].Id -and $list[0].Kind -eq 'run'
}

Check 'backups: a deleted history entry leaves the rest of the chain working' {
    $Toolbox = New-Sandbox
    $key = New-TestKey
    try {
        Set-RegValue $key 'V' 'DWord' 1
        Invoke-Worker @(Step-Of 'tweak' (New-RegTweak 't' $key @{ V = 2 })) | Out-Null
        $x = (Get-Newest).id
        Invoke-Worker -Restore $x | Out-Null
        $y = (Get-Newest).id
        Invoke-Worker -Restore $y | Out-Null
        $z = (Get-Newest).id
        if (-not (Test-Path -LiteralPath (Get-TweakBackupPath 't'))) { throw 'no original' }
        # The middle one goes: the last still restores, the first is still right.
        $gone = Remove-HistoryEntry $y
        if (-not $gone.Ok -or (Test-Path -LiteralPath (Get-OperationPath $y))) { throw $gone.Error }
        if (-not (Test-Path -LiteralPath (Get-TweakBackupPath 't'))) { throw 'the original went too' }
        $r = Invoke-Worker -Restore $z
        if ($r.Failed -or (Get-RegSnapshot $key 'V').value -ne 1) { throw $r.Log }
        if ((Get-StateText @(Get-RestorePreview (Read-Operation $x))) -ne 'same') { throw 'state of the first' }
        $r = Invoke-Worker -Restore $y
        $t = Invoke-Worker -Retry $y
        foreach ($run in $r, $t) {
            if ($run.Failed -ne 1 -or $run.Status -ne 'This history entry was deleted' -or $run.Log -notmatch 'no longer in the history') { throw $run.Log }
        }
        # A retry of a deleted run has everything it needs itself.
        (Remove-HistoryEntry $y).Ok -and (Remove-HistoryEntry $x).Ok -and @(Get-OperationList).Count -eq 2
    } finally { Remove-TestKey $key }
}

Check 'backups: only a history entry can be deleted, and not during a run' {
    $Toolbox = New-Sandbox
    $op = New-Operation -Kind 'run' -Title 't' -Plan @()
    Save-Operation $op
    $file = Get-OperationPath $op.id
    foreach ($id in '', '..\settings', "$($op.id).json", '*', "$($op.id)`n") {
        if ((Remove-HistoryEntry $id).Ok) { throw "accepted '$id'" }
    }
    # The lock of a run is held by its own thread.
    $shell = [powershell]::Create()
    $gate = [hashtable]::Synchronized(@{ Go = $false; Held = $false })
    [void]$shell.AddScript('param($Name, $Gate) $m = New-Object Threading.Mutex($false, $Name); [void]$m.WaitOne(); $Gate.Held = $true
        while (-not $Gate.Go) { Start-Sleep -Milliseconds 20 }; $m.ReleaseMutex(); $m.Dispose()').AddArgument((Get-ToolboxMutexName)).AddArgument($gate)
    $handle = $shell.BeginInvoke()
    try {
        while (-not $gate.Held) { Start-Sleep -Milliseconds 20 }
        $busy = Remove-HistoryEntry $op.id
    } finally { $gate.Go = $true; [void]$handle.AsyncWaitHandle.WaitOne(5000); $shell.Dispose() }
    if ($busy.Ok -or $busy.Error -ne 'Another Toolbox operation is running' -or -not (Test-Path -LiteralPath $file)) { throw 'deleted during a run' }
    $Toolbox.DryRun = $true
    if ((Remove-HistoryEntry $op.id).Ok) { throw 'deleted in a dry run' }
    $Toolbox.DryRun = $false

    # A history folder that is a link somewhere else.
    $real = $Toolbox.HistoryDir
    $Toolbox.HistoryDir = Join-Path $Toolbox.DataDir 'link'
    New-Item -ItemType Junction -Path $Toolbox.HistoryDir -Value $real | Out-Null
    try { $linked = Remove-HistoryEntry $op.id } finally { [IO.Directory]::Delete($Toolbox.HistoryDir); $Toolbox.HistoryDir = $real }
    if ($linked.Ok -or -not (Test-Path -LiteralPath $file)) { throw 'deleted through a link' }
    (Remove-HistoryEntry $op.id).Ok -and -not (Test-Path -LiteralPath $file)
}

function New-OldRecord {
    # A run of -Days ago. -State of its tweak: restorable, restored, none; or app, script.
    param([int] $Days, [string] $State, [string] $Kind = 'run', [string] $SourceId)
    $op = New-Operation -Kind $Kind -Title $State -SourceId $SourceId -Plan @()
    $when = [DateTime]::Now.AddDays(-$Days)
    $op.id = $when.ToString('yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 4)
    $op.started = $when.ToUniversalTime().ToString('o')
    $op.status = 'done'
    $entry = @{ before = @{ kind = 'registry'; path = 'HKCU:\Software\None'; name = 'V'; existed = $false; value = $null; type = 'DWord' }; after = $null }
    $op.actions = @(switch ($State) {
        'app'    { @{ kind = 'install'; status = 'ok'; item = @{ id = 'a'; name = 'A' }; restored = $false; installedBefore = $false; installedAfter = $true } }
        'script' { @{ kind = 'script'; status = 'failed'; item = @{ id = 's'; name = 'S' }; restored = $false } }
        default  { @{ kind = $(if ($Kind -eq 'restore') { 'revert' } else { 'tweak' }); status = 'ok'; item = @{ id = 't'; name = 'T' }; restored = $State -eq 'restored'
                      entries = @(if ($State -ne 'none') { $entry }); sourceIndex = 0 } }
    })
    Save-Operation $op
    $op.id
}

Check 'backups: old history goes, but not what can still be restored' {
    $Toolbox = New-Sandbox
    $left = { (@(Get-OperationList) | ForEach-Object { [string]$_.id } | Sort-Object) -join ' ' }
    $go = @(foreach ($state in 'restored', 'none', 'app', 'script') { New-OldRecord 100 $state })
    # A restore that is undone already points to a run that goes too.
    $go += New-OldRecord 99 'restored' 'restore' $go[0]
    $keep = @((New-OldRecord 100 'restorable'), (New-OldRecord 400 'restorable' 'restore' $go[0]), (New-OldRecord 89 'none'), (New-OldRecord 0 'app'))
    # Unreadable, and foreign files: never touched.
    $broken = [DateTime]::Now.AddDays(-500).ToString('yyyyMMdd-HHmmss') + '-abcd'
    [IO.File]::WriteAllText((Get-OperationPath $broken), 'not json')
    $keep += $broken
    $foreign = Join-Path $Toolbox.HistoryDir 'notes.json'
    [IO.File]::WriteAllText($foreign, '{}')

    $Toolbox.DryRun = $true
    if ((Remove-OldHistory 90).Removed) { throw 'removed in a dry run' }
    $Toolbox.DryRun = $false
    if ((Remove-OldHistory 365).Removed -or (Remove-OldHistory 90 @{ Stop = $true }).Removed) { throw 'too much' }

    # Behind a link nothing is deleted.
    $real = $Toolbox.HistoryDir
    $Toolbox.HistoryDir = Join-Path $Toolbox.DataDir 'link'
    New-Item -ItemType Junction -Path $Toolbox.HistoryDir -Value $real | Out-Null
    try { $linked = Remove-OldHistory 90 } finally { [IO.Directory]::Delete($Toolbox.HistoryDir); $Toolbox.HistoryDir = $real }
    if ($linked.Removed -or $linked.Error -ne 'The history is behind a link') { throw "link: $($linked.Error)" }

    # Nor while a run holds the lock.
    $gate = [hashtable]::Synchronized(@{ Go = $false; Held = $false })
    $shell = [powershell]::Create()
    [void]$shell.AddScript('param($Name, $Gate) $m = New-Object Threading.Mutex($false, $Name); [void]$m.WaitOne(); $Gate.Held = $true
        while (-not $Gate.Go) { Start-Sleep -Milliseconds 20 }; $m.ReleaseMutex(); $m.Dispose()').AddArgument((Get-ToolboxMutexName)).AddArgument($gate)
    $handle = $shell.BeginInvoke()
    try {
        Wait-For { $gate.Held }
        $busy = Remove-OldHistory 90
    } finally { $gate.Go = $true; [void]$handle.AsyncWaitHandle.WaitOne(5000); $shell.Dispose() }
    if ($busy.Removed -or $busy.Error -ne 'Another Toolbox operation is running') { throw "lock: $($busy.Error)" }
    if (@(Get-OperationList).Count -ne $go.Count + $keep.Count) { throw 'something is gone already' }

    $done = Remove-OldHistory 90
    if ($done.Removed -ne $go.Count -or $done.Error) { throw "$($done.Removed) $($done.Error)" }
    Assert-Text (& $left) (($keep | Sort-Object) -join ' ')
    # A record that became restorable since it was looked at stays.
    $late = Remove-HistoryEntry $keep[0] -OlderThan ([DateTime]::Now)
    -not $late.Ok -and -not $late.Error -and [IO.File]::Exists($foreign) -and -not (Remove-OldHistory 90).Removed
}

Check 'backups: restore points, and why there are none' {
    $mock = @{ points = @(); error = $null }
    function Get-ComputerRestorePoint { [CmdletBinding()] param() if ($mock.error) { throw $mock.error }; $mock.points }
    $key = New-TestKey
    try {
        Set-RegValue $key 'RPSessionInterval' 'DWord' 1
        $none = Get-RestorePointList -Key $key -PolicyKey "$key\none"
        if ($none.Error -or $none.Items.Count) { throw 'on, but empty' }
        $mock.points = @(
            [pscustomobject]@{ SequenceNumber = 4; Description = "Win$([char]0x202E)dows`nUpdate"; CreationTime = '20261103101112.000000-000' },
            [pscustomobject]@{ SequenceNumber = 9; Description = 'Toolbox 2026-11-17 09:12'; CreationTime = 'junk' })
        $two = Get-RestorePointList -Key $key -PolicyKey "$key\none"
        $first, $second = $two.Items
        if ($two.Error -or $first.Sequence -ne 9 -or -not $first.Toolbox -or $null -ne $first.Created) { throw 'first' }
        if ($second.Toolbox -or $second.Name -cne 'Win dows Update' -or
            $second.Created -ne [DateTime]::new(2026, 11, 3, 10, 11, 12, [DateTimeKind]::Utc).ToLocalTime()) { throw "second: $($second.Name) $($second.Created)" }
        $mock.points = @()
        Set-RegValue $key 'RPSessionInterval' 'DWord' 0
        if ((Get-RestorePointList -Key $key -PolicyKey "$key\none").Error -ne 'off') { throw 'off' }
        Set-RegValue $key 'RPSessionInterval' 'DWord' 1
        Set-RegValue $key 'DisableSR' 'DWord' 1
        if ((Get-RestorePointList -Key $key -PolicyKey $key).Error -ne 'off') { throw 'off by policy' }
        $mock.error = New-Object UnauthorizedAccessException
        if ((Get-RestorePointList -Key $key -PolicyKey $key).Error -ne 'denied') { throw 'denied' }
        $mock.error = 'VSS is broken'
        (Get-RestorePointList -Key $key -PolicyKey "$key\none").Error -eq 'VSS is broken'
    } finally { Remove-TestKey $key }
}

Check 'backups: only what the export scripts write is listed, and no link is followed' {
    $dir = New-FakeProfile
    $outside = New-FakeProfile
    Set-TestFile "$outside\secret\big.bin" ('x' * 5000)
    Set-TestFile "$dir\Drivers-ROMAN-PC-2026-11-17\oem1.inf_x\a.inf" ('x' * 100)
    Set-TestFile "$dir\Drivers-ROMAN-PC-2026-11-17\oem2.inf_x\sub\b.sys" ('x' * 50)
    New-Item -ItemType Junction -Path "$dir\Drivers-ROMAN-PC-2026-11-17\link" -Value $outside | Out-Null
    Set-TestFile "$dir\winget-X-2026-11-18.json" (New-WingetJson 'Git.Git', 'git.git', 'My.App', 'Two Words', 7, "Bad`nId")
    # None of these is one of ours.
    foreach ($name in 'winget-X-2026-13-40.json', 'winget-X-2026-11-18.json.txt', 'Drivers--2026-11-17', 'winget-2026-11-17.json', 'xwinget-X-2026-11-18.json',
                      'winget-A B-2026-11-18.json', "winget-A$([char]0x202E)B-2026-11-18.json", 'Drivers-X-2026-11-17', "winget-$('a' * 64)-2026-11-18.json") { Set-TestFile "$dir\$name" '{}' }
    foreach ($name in 'winget-D-2026-11-18.json', 'drivers-low-2026-11-17', 'sub\Drivers-X-2026-11-17') { New-Item -ItemType Directory -Path "$dir\$name" -Force | Out-Null }
    New-Item -ItemType Junction -Path "$dir\Drivers-EVIL-2026-11-19" -Value $outside | Out-Null
    try {
        $apps = @(@{ id = 'git'; install = @(@{ type = 'winget'; id = 'Git.Git' }) }, @{ id = 'none'; install = @() })
        $list = @(Get-SavedFileList -Folder $dir -Apps $apps)
        Assert-Text (@($list | ForEach-Object { "$($_.Kind)/$($_.Name)/$($_.Computer)/$($_.State)/$($_.Packages)/$($_.Known)" }) -join ' ') `
            'apps/winget-X-2026-11-18.json/X/ok/2/1 drivers/Drivers-ROMAN-PC-2026-11-17/ROMAN-PC/ok/2/0'
        if ($list[1].Bytes -ne 150 -or $list[1].Created -ne [DateTime]'2026-11-17' -or ($list[0].Ids -join ' ') -ne 'Git.Git My.App') { throw 'details' }
        if ((Measure-SavedFolder $list[1].Path -MaxEntries 2).Bytes -is [long]) { throw 'an incomplete size was given' }
        # A profile that is itself a link, a share or nothing.
        $link = Join-Path $testDir ('l-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Junction -Path $link -Value $dir | Out-Null
        try { $through = @(Get-SavedFileList -Folder $link).Count } finally { [IO.Directory]::Delete($link) }
        $through -eq 0 -and @(Get-SavedFileList -Folder '\\localhost\c$\Users').Count -eq 0 -and
        @(Get-SavedFileList -Folder "$dir\missing").Count -eq 0 -and @(Get-SavedFileList -Folder '').Count -eq 0
    } finally {
        [IO.Directory]::Delete("$dir\Drivers-EVIL-2026-11-19"); [IO.Directory]::Delete("$dir\Drivers-ROMAN-PC-2026-11-17\link")
    }
}

Check 'backups: a damaged, foreign or huge list is unreadable' {
    $dir = New-FakeProfile
    $cases = @('{ junk', '', '[]', '"text"', 'null', '{"Sources":"x"}', '{}', ('[' * 50000), ('{"Sources":[],"x":"' + ('y' * 2MB) + '"}'))
    for ($i = 0; $i -lt $cases.Count; $i++) { Set-TestFile "$dir\winget-BAD$i-2026-01-01.json" $cases[$i] }
    Set-TestFile "$dir\winget-EMPTY-2026-01-02.json" '{"Sources":[]}'
    Set-TestFile "$dir\winget-ODD-2026-01-03.json" '{"Sources":[null,1,{"Packages":null},{"Packages":[null,{"PackageIdentifier":["a"]},{"PackageIdentifier":"A.B"}]}]}'
    $list = @(Get-SavedFileList -Folder $dir)
    $bad = @($list | Where-Object { $_.Computer -like 'BAD*' -and $_.State -eq 'unreadable' -and -not $_.Packages })
    if ($bad.Count -ne $cases.Count) { throw "readable: $(@($list | Where-Object { $_.State -eq 'ok' } | ForEach-Object { $_.Name }) -join ' ')" }
    $list[0].State -eq 'ok' -and ($list[0].Ids -join '') -eq 'A.B' -and $list[1].State -eq 'ok' -and $list[1].Packages -eq 0
}

Check 'backups: a saved list becomes install steps from the catalog' {
    $apps = @(@{ id = 'git'; name = 'Git'; installed = $false; install = @(@{ type = 'winget'; id = 'Git.Git' }) },
              @{ id = 'vlc'; name = 'VLC'; installed = $true; install = @(@{ type = 'winget'; id = 'VideoLAN.VLC' }) })
    $found = Get-AppListSteps -File @{ Ids = @('git.git', 'VideoLAN.VLC', 'Some.Thing') } -Apps $apps
    $none = Get-AppListSteps -File @{ Ids = @() } -Apps $apps
    $again = Get-AppListSteps -File @{ Ids = @('git.git', 'VideoLAN.VLC', 'Some.Thing') } -Apps $apps -Reinstall
    if ($again.Installed -or @($again.Steps | Where-Object { $_.Reinstall }).Count -ne $found.Installed) { throw 'installed ones are not added again' }
    $found.Steps.Count -eq 1 -and $found.Steps[0].Kind -eq 'install' -and [object]::ReferenceEquals($found.Steps[0].Item, $apps[0]) -and
    $found.Installed -eq 1 -and ($found.Unknown -join ' ') -eq 'Some.Thing' -and -not $none.Steps.Count -and -not $none.Unknown.Count
}

function Invoke-WatchedRemove {
    <#  Remove-SavedFile in a runspace while this thread looks for a window. A
        dialog is closed and fails the check, and nothing waits for a person. #>
    param([string] $Path, [string] $Folder)
    $prelude = ($BackupQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $shell = [powershell]::Create(); $shell.Runspace = $rs
    [void]$shell.AddScript("param(`$Toolbox, `$Path, `$Folder)`n$prelude`nRemove-SavedFile -Path `$Path -Folder `$Folder").
        AddArgument(@{ DryRun = $false }).AddArgument($Path).AddArgument($Folder)
    $self = [Diagnostics.Process]::GetCurrentProcess()
    $own = $self.MainWindowHandle
    $handle = $shell.BeginInvoke()
    $window = ''
    $end = [DateTime]::UtcNow.AddSeconds(30)
    while (-not $handle.IsCompleted -and [DateTime]::UtcNow -lt $end) {
        $self.Refresh()
        if ($self.MainWindowHandle -ne [IntPtr]::Zero -and $self.MainWindowHandle -ne $own) { $window = "'$($self.MainWindowTitle)'"; [void]$self.CloseMainWindow() }
        Start-Sleep -Milliseconds 5
    }
    if (-not $handle.IsCompleted) { throw "it did not return, window: $window" }
    try { $result = @($shell.EndInvoke($handle))[0] } finally { $shell.Dispose(); $rs.Dispose() }
    if ($window) { throw "it opened the window $window" }
    $result
}

Check 'backups: what the Recycle Bin would not take is not deleted' {
    $dir = New-FakeProfile
    $file = "$dir\winget-TBTEST-2026-01-01.json"
    Set-TestFile $file '{}'
    $key = New-TestKey
    try {
        $drive = $file.Substring(0, 3)
        $name = [Text.StringBuilder]::new(64)
        [void](Get-ShellApi)::GetVolumeNameForVolumeMountPointW($drive, $name, 64)
        $volume = "$key\Volume\" + $name.ToString().Substring(10).Trim('?', '\')
        $ask = { param($Bytes) [string](Get-RecycleProblem $file $Bytes -Key $key -PolicyKeys "$key\Policy") }
        # No settings saved yet.
        if ((& $ask 1000) -or (& $ask ([IO.DriveInfo]::new($drive).TotalSize / 50)) -notmatch 'too big') { throw 'default' }
        Set-RegValue $volume 'MaxCapacity' 'DWord' 10
        if ((& $ask 9MB) -or (& $ask 10MB) -notmatch 'too big' -or (& $ask $null) -notmatch 'not certain') { throw 'capacity' }
        Set-RegValue $volume 'NukeOnDelete' 'DWord' 1
        if ((& $ask 1) -notmatch 'switched off') { throw 'switched off' }
        Set-RegValue $volume 'NukeOnDelete' 'DWord' 0
        Set-RegValue "$key\Policy" 'RecycleBinSize' 'DWord' 0
        if ((& $ask 1) -notmatch 'too big') { throw 'size by policy' }
        Set-RegValue "$key\Policy" 'NoRecycleFiles' 'DWord' 1
        if ((& $ask 1) -notmatch 'switched off') { throw 'off by policy' }
    } finally { Remove-TestKey $key }
    function Get-RecycleProblem { 'no room' }
    function Invoke-RecycleDelete { throw 'deleted anyway' }
    if ((Remove-SavedFile $file $dir).Error -ne 'no room') { throw 'not asked' }
    # Windows says it is done, or that it stopped: the file decides.
    function Get-RecycleProblem { }
    foreach ($answer in @{ Code = 0; Aborted = $false }, @{ Code = 0; Aborted = $true }, @{ Code = 5; Aborted = $false }) {
        function Invoke-RecycleDelete { $answer }
        if ((Remove-SavedFile $file $dir).Ok) { throw 'believed Windows' }
    }
    [IO.File]::Exists($file)
}

Check 'backups: only a saved file is deleted, only to the Recycle Bin, and without a window' {
    $dir = New-FakeProfile
    $outside = New-FakeProfile
    Set-TestFile "$outside\Drivers-X-2026-01-01\keep.txt" 'keep'
    Set-TestFile "$dir\notes.txt" 'keep'
    Set-TestFile "$dir\sub\winget-X-2026-01-01.json" 'keep'
    $file = "$dir\winget-TBTEST-2026-01-01.json"
    Set-TestFile $file '{}'
    New-Item -ItemType Junction -Path "$dir\Drivers-EVIL-2026-01-01" -Value $outside | Out-Null
    foreach ($path in "$dir\notes.txt", "$dir\sub\winget-X-2026-01-01.json", "$outside\Drivers-X-2026-01-01", "$dir\sub\..\winget-TBTEST-2026-01-01.json",
                      "$dir\Drivers-EVIL-2026-01-01", "$dir\Drivers-EVIL-2026-01-01\Drivers-X-2026-01-01", $dir, '', 'winget-TBTEST-2026-01-01.json',
                      "\\?\$file", "$file`:stream", "$dir\winget-*-2026-01-01.json", "$dir\winget-GONE-2026-01-01.json") {
        $r = Remove-SavedFile -Path $path -Folder $dir
        if ($r.Ok -or -not $r.Error) { throw "accepted '$path'" }
    }
    $Toolbox = $Toolbox.Clone(); $Toolbox.DryRun = $true
    if ((Remove-SavedFile $file $dir).Ok) { throw 'deleted in a dry run' }
    $Toolbox.DryRun = $false
    [IO.Directory]::Delete("$dir\Drivers-EVIL-2026-01-01")

    # In use: a reason, no dialog and nothing lost.
    $stream = [IO.File]::Open($file, 'Open', 'Read', 'None')
    try { $locked = Invoke-WatchedRemove $file $dir } finally { $stream.Dispose() }
    if ($locked.Ok -or $locked.Error -ne 'Another program is using it' -or -not [IO.File]::Exists($file)) { throw "locked file: $($locked.Error)" }

    $drivers = "$dir\Drivers-X-2026-01-01"
    Set-TestFile "$drivers\p\a.inf" 'a'; Set-TestFile "$drivers\q\b.inf" 'b'
    $stream = [IO.File]::Open("$drivers\q\b.inf", 'Open', 'Read', 'None')
    try { $locked = Invoke-WatchedRemove $drivers $dir } finally { $stream.Dispose() }
    if ($locked.Ok -or -not $locked.Error -or -not [IO.File]::Exists("$drivers\p\a.inf") -or -not [IO.File]::Exists("$drivers\q\b.inf")) { throw "locked folder: $($locked.Error)" }

    $r = Invoke-WatchedRemove $file $dir
    if (-not $r.Ok -or [IO.File]::Exists($file)) { throw $r.Error }
    # Take the test file out of the bin again.
    # TEMP may be an 8.3 path (RUNNER~1) while the bin gives the long one, so only the
    # last folder name is compared; New-FakeProfile gives it a fresh GUID.
    $bin = @((New-Object -ComObject Shell.Application).NameSpace(10).Items() | Where-Object { $from = $_.ExtendedProperty('System.Recycle.DeletedFrom'); [bool]$from -and (Split-Path -Leaf $from) -eq (Split-Path -Leaf $dir) })
    foreach ($entry in $bin) {
        $entry.Path -match '^(.*\\)\$R([^\\]+)\z' | Out-Null
        [IO.File]::Delete($entry.Path); [IO.File]::Delete("$($Matches[1])`$I$($Matches[2])")
    }
    if (-not $bin.Count) { throw 'it is not in the Recycle Bin' }
    (Test-Path "$dir\notes.txt") -and (Test-Path "$dir\sub\winget-X-2026-01-01.json") -and (Test-Path "$outside\Drivers-X-2026-01-01\keep.txt")
}

Check 'backups: only Windows itself and checked folders are opened' {
    $calls = New-Object Collections.ArrayList
    function Start-Process { [CmdletBinding()] param($FilePath, $ArgumentList) [void]$calls.Add("$FilePath|$ArgumentList") }
    $dir = New-FakeProfile
    New-Item -ItemType Directory -Path "$dir\Drivers-A,B-2026-01-01" | Out-Null
    Set-TestFile "$dir\winget-X-2026-01-01.json" '{}'
    $ok = (Open-SystemRestore).Ok, (Open-SavedFolder "$dir\Drivers-A,B-2026-01-01" $dir).Ok, (Open-SavedFolder "$dir\winget-X-2026-01-01.json" $dir).Ok
    $no = (Open-SavedFolder $dir $dir).Ok, (Open-SavedFolder 'C:\Windows\System32\calc.exe' $dir).Ok, (Open-SavedFolder '"x' $dir).Ok
    Assert-Text ($calls -join "`n") (@("$env:SystemRoot\System32\rstrui.exe|", "$env:SystemRoot\explorer.exe|`"$dir\Drivers-A,B-2026-01-01`"",
        "$env:SystemRoot\explorer.exe|/select,`"$dir\winget-X-2026-01-01.json`"") -join "`n")
    $ok -notcontains $false -and $no -notcontains $true
}

Check 'backups: the previews of the page run in a runspace of their own' {
    # What a list lacks would only show on the path that needs it.
    foreach ($names in $BackupQueryFunctions, $PreviewQueryFunctions, $TweakQueryFunctions, $WorkerFunctions) {
        foreach ($name in $names) {
            foreach ($call in (Get-Command $name -CommandType Function).ScriptBlock.Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
                $other = $call.GetCommandName()
                # Only for recorded states, which the Tweaks page does not ask about.
                if ($other -eq 'Get-PreviewEntryState' -and [object]::ReferenceEquals($names, $TweakQueryFunctions)) { continue }
                if ($other -and $names -notcontains $other -and (Test-Path "function:$other") -and (Get-Command $other).ScriptBlock.File -like "$root\src\*") {
                    throw "$name needs $other"
                }
            }
        }
    }
    $Toolbox = New-Sandbox
    $key = New-TestKey
    $shell = [powershell]::Create()
    try {
        Set-RegValue $key 'V' 'DWord' 1
        Invoke-Worker @(Step-Of 'tweak' (New-RegTweak 't' $key @{ V = 2 })) | Out-Null
        $prelude = ($PreviewQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
        [void]$shell.AddScript("param(`$Toolbox, `$Apps)`n`$ErrorActionPreference = 'Stop'`n$prelude`nforeach (`$op in Get-OperationList) { `$view = @(Get-RestorePreview `$op -Apps `$Apps); @{ View = `$view; Sum = Get-HistorySummary `$op `$view } }").
            AddArgument($Toolbox).AddArgument($Toolbox.Manifest.apps)
        $found = @($shell.Invoke())
        $found.Count -eq 1 -and $found[0].View[0].State -eq 'restorable' -and $found[0].View[0].After -eq 'on' -and $found[0].Sum.UndoTweaks -eq 1
    } finally { $shell.Dispose(); Remove-TestKey $key }
}

Check 'backups: the slow lists run in a runspace of their own' {
    $dir = New-FakeProfile
    Set-TestFile "$dir\winget-X-2026-01-01.json" (New-WingetJson 'Git.Git')
    Set-TestFile "$dir\Drivers-X-2026-01-01\p\a.inf" 'abc'
    $prelude = ($BackupQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    # In place of the real one, so that no check depends on this PC.
    $prelude += "`nfunction Get-ComputerRestorePoint { [CmdletBinding()] param() throw (New-Object UnauthorizedAccessException) }"
    $shell = [powershell]::Create()
    try {
        [void]$shell.AddScript("param(`$Folder, `$Apps)`n`$ErrorActionPreference = 'Stop'`n$prelude`n@{ Points = Get-RestorePointList; Files = @(Get-SavedFileList -Folder `$Folder -Apps `$Apps) }").
            AddArgument($dir).AddArgument($Toolbox.Manifest.apps)
        $found = @($shell.Invoke())[0]
    } finally { $shell.Dispose() }
    $found.Points.Error -eq 'denied' -and $found.Files.Count -eq 2 -and @($found.Files | Where-Object { $_.State -ne 'ok' }).Count -eq 0 -and
    ($found.Files | Where-Object { $_.Kind -eq 'apps' }).Known -eq 1 -and ($found.Files | Where-Object { $_.Kind -eq 'drivers' }).Bytes -eq 3
}
