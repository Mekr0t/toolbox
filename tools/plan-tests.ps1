# Loaded by smoke-test.ps1 after history-tests.ps1 and app-tests.ps1, whose
# helpers it uses. The catalogs are made up; payloads and installers are mocked,
# so no restore point is created and nothing is installed.

$CheckGroup = 'plan'

function New-PlanCatalog {
    # id -> app: a needs b needs c; d needs c as well; e stands alone.
    param([string[]] $Installed = @())
    $byId = @{
        a = New-TestApp 'a' @('b'); b = New-TestApp 'b' @('c'); c = New-TestApp 'c'
        d = New-TestApp 'd' @('c'); e = New-TestApp 'e'
    }
    foreach ($id in $byId.Keys) { $byId[$id].installed = $Installed -contains $id }
    $byId
}

function Get-PlanText {
    # kind:id, with * on the automatic steps.
    param([object[]] $Plan)
    @($Plan | ForEach-Object { '{0}:{1}{2}' -f $_.Kind, $_.Item.id, $(if ($_.Auto) { '*' }) }) -join ' '
}

function Get-ConflictText {
    param([object[]] $Conflicts)
    @($Conflicts | ForEach-Object { '{0}:{1}>{2}' -f $_.Type, $_.App.id, $_.Need.id }) -join ' '
}

function Assert-Text {
    param([string] $Got, [string] $Want)
    if ($Got -cne $Want) { throw "got '$Got', wanted '$Want'" }
}

Check 'plan: keys separate apps, tweaks and scripts' {
    $keys = foreach ($kind in 'install', 'update', 'uninstall', 'tweak', 'untweak', 'script') {
        Get-PlanKey -Step @{ Kind = $kind; Item = @{ id = 'x' } }
    }
    Assert-Text ($keys -join ' ') 'apps:x apps:x apps:x tweaks:x tweaks:x scripts:x'
    $true
}

Check 'plan: adding brings requirements, replaces actions and changes no input' {
    $c = New-PlanCatalog
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $tweak = @{ id = 'a'; name = 'Tweak a' }
    $first = @(Add-PlanSteps -Plan @() -Steps @((Step-Of 'install' $c.a), (Step-Of 'tweak' $tweak)) -Apps $apps)
    Assert-Text (Get-PlanText $first) 'install:a tweak:a install:b* install:c*'

    # Asked for later: still one step, no longer automatic.
    $second = @(Add-PlanSteps -Plan $first -Steps (Step-Of 'install' $c.b) -Apps $apps)
    Assert-Text (Get-PlanText $second) 'install:a tweak:a install:b install:c*'
    Assert-Text (Get-PlanText $first) 'install:a tweak:a install:b* install:c*'

    # A new action replaces the old one; the requirements nobody needs go.
    $third = @(Add-PlanSteps -Plan $first -Steps @((Step-Of 'uninstall' $c.a), (Step-Of 'untweak' $tweak)) -Apps $apps)
    Assert-Text (Get-PlanText $third) 'uninstall:a untweak:a'

    # Installed requirements are not added; one planned for uninstall is left.
    $have = New-PlanCatalog -Installed 'c'
    $plan = @(Add-PlanSteps -Plan @() -Steps (Step-Of 'install' $have.a) -Apps @($have.a, $have.b, $have.c))
    Assert-Text (Get-PlanText $plan) 'install:a install:b*'
    $plan = @(Add-PlanSteps -Plan @(Step-Of 'uninstall' $c.b) -Steps (Step-Of 'install' $c.a) -Apps $apps)
    Assert-Text (Get-PlanText $plan) 'uninstall:b install:a'

    # A requirement asked for in the same call, behind what needs it.
    $plan = @(Add-PlanSteps -Plan @() -Steps @((Step-Of 'install' $c.d), (Step-Of 'install' $c.c)) -Apps $apps)
    Assert-Text (Get-PlanText $plan) 'install:d install:c'

    # A one-step result is still a list once wrapped, and Reinstall survives.
    $again = @{ Kind = 'install'; Item = $c.e; Reinstall = $true }
    $plan = @(Add-PlanSteps -Plan $null -Steps $again -Apps $apps)
    $plan.Count -eq 1 -and $plan[0].Reinstall -and -not [object]::ReferenceEquals($plan[0], $again)
}

Check 'plan: users and removal, with a shared requirement' {
    $c = New-PlanCatalog
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @(Add-PlanSteps -Plan @() -Steps @((Step-Of 'install' $c.a), (Step-Of 'install' $c.d)) -Apps $apps)
    Assert-Text (Get-PlanText $plan) 'install:a install:d install:b* install:c*'
    Assert-Text (Get-PlanText @(Get-PlanUsers -Plan $plan -Id 'c')) 'install:a install:d install:b*'
    Assert-Text (Get-PlanText @(Get-PlanUsers -Plan $plan -Id 'b')) 'install:a'
    if (@(Get-PlanUsers -Plan $plan -Id 'a').Count) { throw 'a has users' }

    Assert-Text (Get-PlanText @(Remove-PlanSteps -Plan $plan -Keys 'apps:a')) 'install:d install:c*'
    Assert-Text (Get-PlanText @(Remove-PlanSteps -Plan $plan -Keys 'apps:a', 'apps:d')) ''
    # Users are not removed by themselves.
    Assert-Text (Get-PlanText @(Remove-PlanSteps -Plan $plan -Keys 'apps:c')) 'install:a install:d install:b*'
    Assert-Text (Get-PlanText @(Remove-PlanSteps -Plan $plan -Keys 'tweaks:a')) (Get-PlanText $plan)

    # An explicit requirement stays when its users go.
    $kept = @(Add-PlanSteps -Plan $plan -Steps (Step-Of 'install' $c.c) -Apps $apps)
    Assert-Text (Get-PlanText @(Remove-PlanSteps -Plan $kept -Keys 'apps:a', 'apps:d')) 'install:c'
    Assert-Text (Get-PlanText $plan) 'install:a install:d install:b* install:c*'
    $true
}

Check 'plan: run order' {
    $c = New-PlanCatalog
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @(
        (Step-Of 'script' @{ id = 'update-all' }), (Step-Of 'untweak' @{ id = 'u' }), (Step-Of 'tweak' @{ id = 't' }),
        (Step-Of 'uninstall' $c.c), (Step-Of 'update' $c.e), (Step-Of 'install' $c.a), (Step-Of 'uninstall' $c.d),
        (Step-Of 'script' @{ id = 'restore-point' }), (Step-Of 'install' $c.b), (Step-Of 'script' @{ id = 'z' }))
    $before = Get-PlanText $plan
    Assert-Text (Get-PlanText @(Get-PlanOrder -Plan $plan -Apps $apps)) (
        'script:restore-point install:b install:a update:e uninstall:d uninstall:c tweak:t untweak:u script:update-all script:z')
    Assert-Text (Get-PlanText $plan) $before
    # Through an app that is not planned.
    Assert-Text (Get-PlanText @(Get-PlanOrder -Plan @((Step-Of 'install' $c.a), (Step-Of 'install' $c.c)) -Apps $apps)) 'install:c install:a'
    Assert-Text (Get-PlanText @(Get-PlanOrder -Plan @((Step-Of 'uninstall' $c.c), (Step-Of 'uninstall' $c.a)) -Apps $apps)) 'uninstall:a uninstall:c'
    -not @(Get-PlanOrder -Plan @() -Apps $apps).Count
}

Check 'plan: conflicts and their resolutions' {
    # b is installed and needs c.
    $c = New-PlanCatalog -Installed 'b', 'c'
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @((Step-Of 'uninstall' $c.c), (Step-Of 'install' $c.d))
    $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
    Assert-Text (Get-ConflictText $found) 'needed:b>c needed:d>c'
    Assert-Text (Get-PlanText @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'keep' -Apps $apps)) 'install:d'
    # Installed only: its uninstall is added. Planned: taken out.
    Assert-Text (Get-PlanText @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'drop' -Apps $apps)) 'uninstall:c install:d uninstall:b'
    Assert-Text (Get-PlanText @(Resolve-PlanConflict -Plan $plan -Conflict $found[1] -Choice 'drop' -Apps $apps)) 'uninstall:c'
    Assert-Text (Get-PlanText $plan) 'uninstall:c install:d'
    if (@(Get-PlanConflicts -Plan @((Step-Of 'uninstall' $c.c), (Step-Of 'uninstall' $c.b)) -Apps $apps).Count) { throw 'both go' }

    # Keep puts back what was held up: a needs b needs c, b was to be removed.
    $c = New-PlanCatalog
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @(Add-PlanSteps -Plan @(Step-Of 'uninstall' $c.b) -Steps (Step-Of 'install' $c.a) -Apps $apps)
    $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
    Assert-Text (Get-ConflictText $found) 'needed:a>b'
    $fixed = @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'keep' -Apps $apps)
    Assert-Text (Get-PlanText $fixed) 'install:a install:b* install:c*'

    $plan = @((Step-Of 'install' $c.a), (Step-Of 'install' $c.d))
    $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
    Assert-Text (Get-ConflictText $found) 'missing:a>b missing:d>c'
    Assert-Text (Get-PlanText @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'add' -Apps $apps)) 'install:a install:d install:b* install:c*'
    Assert-Text (Get-PlanText @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'drop' -Apps $apps)) 'install:d'
    Assert-Text (Get-PlanText $plan) 'install:a install:d'
    Assert-Fails { Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'keep' -Apps $apps } 'does not resolve'
    $true
}

Check 'plan: a resolved conflict is gone, whatever state the app is in' {
    # a needs b needs c; the app in question is a, then b in the middle.
    foreach ($case in @(
            @{ App = 'a'; Need = 'b' }, @{ App = 'b'; Need = 'c' })) {
        foreach ($state in 'new', 'installed', 'update', 'reinstall') {
            foreach ($type in 'needed', 'missing') {
                # Without an install step there is nothing to miss a requirement.
                if ($type -eq 'missing' -and $state -in 'installed', 'update') { continue }
                $have = @(if ($state -ne 'new') { $case.App }; if ($type -eq 'needed') { $case.Need })
                $c = New-PlanCatalog -Installed $have
                $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
                $app = $c[$case.App]
                if ($state -eq 'update') { $app.update = @{ Available = '2' } }
                $plan = @(
                    if ($type -eq 'needed') { Step-Of 'uninstall' $c[$case.Need] }
                    switch ($state) {
                        'new'       { Step-Of 'install' $app }
                        'update'    { Step-Of 'update' $app }
                        'reinstall' { @{ Kind = 'install'; Item = $app; Reinstall = $true } }
                    })
                $text = '{0}:{1}>{2}' -f $type, $case.App, $case.Need
                $conflict = @(Get-PlanConflicts -Plan $plan -Apps $apps | Where-Object { (Get-ConflictText $_) -eq $text })
                if ($conflict.Count -ne 1) { throw "$text, $state`: no conflict to resolve" }
                foreach ($choice in $(if ($type -eq 'needed') { 'keep', 'drop' } else { 'add', 'drop' })) {
                    $new = @(Resolve-PlanConflict -Plan $plan -Conflict $conflict[0] -Choice $choice -Apps $apps)
                    if (@(Get-PlanConflicts -Plan $new -Apps $apps | Where-Object { (Get-ConflictText $_) -eq $text }).Count) {
                        throw "$text, $state, $choice`: still there in '$(Get-PlanText $new)'"
                    }
                    if ($choice -ne 'drop') { continue }
                    $own = @($new | Where-Object { $_.Item.id -eq $case.App })
                    # Nobody asked to remove an app that only misses something.
                    $want = if ($type -eq 'needed' -and $state -ne 'new') { "uninstall:$($case.App)" } else { '' }
                    Assert-Text (Get-PlanText $own) $want
                }
            }
        }
    }
    # The whole chain is installed: dropping goes up to its top and ends there.
    $c = New-PlanCatalog -Installed 'a', 'b', 'c'
    $c.b.update = @{ Available = '2' }
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @((Step-Of 'uninstall' $c.c), (Step-Of 'update' $c.b))
    foreach ($text in 'needed:b>c', 'needed:a>b') {
        $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
        Assert-Text (Get-ConflictText $found) $text
        $plan = @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'drop' -Apps $apps)
    }
    Assert-Text (Get-PlanText $plan) 'uninstall:c uninstall:b uninstall:a'
    -not @(Get-PlanConflicts -Plan $plan -Apps $apps).Count
}

Check 'plan: risk, way back and restart of a step' {
    $meta = {
        param($Kind, $Item, $Reinstall)
        $m = Get-PlanMeta -Step @{ Kind = $Kind; Item = $Item; Reinstall = $Reinstall }
        '{0},{1},{2}' -f $m.Risk, $m.Reversible, $m.Restart
    }
    $item = @{ id = 'x'; risk = 'high'; restart = 'signout'; reversible = 'partly' }
    Assert-Text (& $meta 'install' @{ id = 'x' }) 'low,uninstall,maybe'
    Assert-Text (& $meta 'install' @{ id = 'x' } $true) 'low,no,maybe'
    Assert-Text (& $meta 'update' @{ id = 'x' }) 'low,no,maybe'
    Assert-Text (& $meta 'uninstall' @{ id = 'x' }) 'low,limited,maybe'
    Assert-Text (& $meta 'uninstall' @{ id = 'x'; category = 'Debloat' }) 'advanced,limited,maybe'
    Assert-Text (& $meta 'tweak' $item) 'high,yes,signout'
    Assert-Text (& $meta 'untweak' $item) 'high,yes,signout'
    Assert-Text (& $meta 'script' $item) 'high,partly,signout'
    $true
}

Check 'plan: a scan drops what is already so' {
    $c = New-PlanCatalog -Installed 'a', 'c'
    $c.c.update = @{ Available = '2' }
    $c.d.installed = $false; $c.d.update = @{ Available = '2' }   # an update counts as installed
    $c.e.Remove('installed')                                        # not scanned
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @(
        (Step-Of 'install' $c.a), @{ Kind = 'install'; Item = $c.c; Reinstall = $true }, (Step-Of 'install' $c.d),
        (Step-Of 'uninstall' $c.b), (Step-Of 'install' $c.e), (Step-Of 'tweak' @{ id = 'a' }))
    $r = Sync-PlanWithPc -Plan $plan -Apps $apps
    Assert-Text (Get-PlanText $r.Plan) 'install:c install:e tweak:a'
    Assert-Text (Get-PlanText $r.Dropped) 'install:a install:d uninstall:b'
    $r = Sync-PlanWithPc -Plan @((Step-Of 'update' $c.a), (Step-Of 'update' $c.b), (Step-Of 'update' $c.c),
                                  (Step-Of 'uninstall' $c.a), (Step-Of 'update' $c.e)) -Apps $apps -Updates
    Assert-Text (Get-PlanText $r.Plan) 'update:c uninstall:a update:e'
    Assert-Text (Get-PlanText $r.Dropped) 'update:a update:b'
    if ($r.Plan.Count -ne 3 -or $plan.Count -ne 6) { throw 'the plan that was given changed' }
    # Without an answer of winget a missing marker says nothing.
    $r = Sync-PlanWithPc -Plan @(Step-Of 'update' $c.a) -Apps $apps
    if ($r.Plan.Count -ne 1 -or $r.Dropped.Count) { throw 'an update was dropped' }
    # What was only added for a dropped install goes too.
    $user = @{ id = 'user'; name = 'user'; requires = @('need') }
    $apps = @($user, @{ id = 'need'; name = 'need'; installed = $false })
    $plan = @(Add-PlanSteps -Plan @() -Steps (Step-Of 'install' $user) -Apps $apps)
    $user.installed = $true
    $r = Sync-PlanWithPc -Plan $plan -Apps $apps
    $plan.Count -eq 2 -and -not $r.Plan.Count -and $r.Dropped.Count -eq 1
}

Check 'plan: the steps of a preset' {
    $c = New-PlanCatalog -Installed 'b'
    $manifest = @{
        apps = @($c.a, $c.b, $c.c, @{ id = 'bloat'; uninstall = @(@{ type = 'appx' }) })
        tweaks = @(@{ id = 'a' }, @{ id = 'on' }, @{ id = 'part' })
        scripts = @(@{ id = 's' })
    }
    $preset = @{ apps = 'c', 'b', 'a', 'nope', 'bloat'; tweaks = 'part', 'on', 'a', 'nope'; scripts = @('s') }
    $r = Get-PresetSteps -Preset $preset -Manifest $manifest -TweakStates @{ on = 'on'; part = 'partly' }
    Assert-Text (Get-PlanText $r.Steps) 'install:c install:a tweak:part tweak:a script:s'
    $empty = Get-PresetSteps -Preset @{ apps = @('b') } -Manifest $manifest -TweakStates $null
    $r.Skipped -eq 2 -and $empty.Skipped -eq 1 -and -not $empty.Steps.Count
}

Check 'plan: installed apps of a preset can be installed again' {
    $c = New-PlanCatalog -Installed 'b'
    $manifest = @{ apps = @($c.a, $c.b, @{ id = 'bloat'; installed = $true; uninstall = @(@{ type = 'appx' }) }); tweaks = @(); scripts = @() }
    $r = Get-PresetSteps -Preset @{ apps = 'a', 'b', 'bloat' } -Manifest $manifest -Reinstall
    Assert-Text (Get-PlanText $r.Steps) 'install:a install:b'
    $r.Skipped -eq 1 -and $r.Steps[1].Reinstall -and -not $r.Steps[0].Reinstall
}

Check 'plan: with dependencies switched off a missing one is a conflict, not a step' {
    # a needs b needs c
    $c = New-PlanCatalog
    $apps = @($c.a, $c.b, $c.c, $c.d, $c.e)
    $plan = @(Add-PlanSteps -Plan @() -Steps (Step-Of 'install' $c.a) -Apps $apps -NoNeeds)
    Assert-Text (Get-PlanText $plan) 'install:a'
    $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
    Assert-Text (Get-ConflictText $found) 'missing:a>b'
    # Adding it names the next one instead of bringing it along.
    $plan = @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'add' -Apps $apps -NoNeeds)
    Assert-Text (Get-PlanText $plan) 'install:a install:b*'
    $found = @(Get-PlanConflicts -Plan $plan -Apps $apps)
    Assert-Text (Get-ConflictText $found) 'missing:b>c'
    $plan = @(Resolve-PlanConflict -Plan $plan -Conflict $found[0] -Choice 'add' -Apps $apps -NoNeeds)
    -not @(Get-PlanConflicts -Plan $plan -Apps $apps).Count
}

Check 'plan: what the check knows about this PC' {
    function Get-WingetPath { throw 'broken' }
    $r = Get-PlanEnvironment
    $r.Admin -is [bool] -and $r.Online -is [bool] -and $r.FreeBytes -gt 0 -and $r.Drive -eq $env:SystemDrive -and
    $r.ContainsKey('Winget') -and $null -eq $r.Winget
}

Check 'plan: the new settings are on by default' {
    $SettingRules.restorePoint.Default -eq $true -and $SettingRules.confirmRisk.Default -eq $true
}

# --- the restore point in the worker ----------------------------------------

function New-PointSandbox {
    $copy = New-AppSandbox (New-TestApp 'a'), (New-TestApp 'b')
    $copy.Manifest.scripts = @(@{ id = 'restore-point'; name = 'Point'; run = 'payloads/point.ps1' })
    $copy
}

# Mocks, in the scope of each check: the payload only records that it ran.
$PointMocks = {
    $ran = New-Object Collections.ArrayList
    $mock = @{ fail = $false; cancel = $false }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $_.id -eq 'b' }) }
    function Invoke-Payload {
        param($Path)
        [void]$ran.Add("point ($($Sync.Status), history $(@(Get-OperationList).Count))")
        if ($mock.cancel) { $Sync.Cancel = $true }
        if ($mock.fail) { throw "System Restore`r`nis turned off" }
        $true
    }
    function Install-CatalogApp { param($App, $Reinstall) [void]$ran.Add("$($App.id)$(if ($Reinstall) { '!' })"); $true }
}

Check 'plan: the restore point comes first and is noted in the history' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $a = $Toolbox.Manifest.apps[0]
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    $op = Read-Operation (Get-Newest).id
    Assert-Text ($ran -join '; ') 'point (Creating a restore point, history 0); a'
    if ($r.RestorePoint -ne 'created' -or -not $r.Started -or $r.Failed -or $op.restorePoint -ne $true -or $op.schema -ne 1) { throw $r.Log }

    $ran.Clear()
    $r = Invoke-Worker @(Step-Of 'install' $a)
    $r.RestorePoint -eq '' -and $r.Started -and ($ran -join ' ') -eq 'a' -and -not (Read-Operation (Get-Newest).id).restorePoint
}

Check 'plan: without its restore point nothing runs' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $a = $Toolbox.Manifest.apps[0]
    $mock.fail = $true
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    if ($ran.Count -ne 1 -or $r.Started -or $r.Failed -ne 1 -or $r.RestorePoint -ne 'failed' -or
        $r.RestorePointError -cne 'System Restore is turned off' -or $r.Status -ne 'The restore point could not be created' -or
        $r.Log -notmatch 'Nothing was changed' -or @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count) { throw "$ran / $($r.Log)" }

    $ran.Clear(); $mock.fail = $false; $mock.cancel = $true
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    if ($ran.Count -ne 1 -or $r.Started -or $r.Status -ne 'Cancelled' -or @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count) { throw "cancel: $ran / $($r.Log)" }

    $ran.Clear(); $mock.cancel = $false; $Toolbox.Manifest.scripts = @()
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    -not $ran.Count -and $r.RestorePoint -eq 'failed' -and $r.RestorePointError -match 'no restore-point script' -and
    -not @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count
}

Check 'plan: a planned restore point is created once, in front' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $a = $Toolbox.Manifest.apps[0]
    $point = $Toolbox.Manifest.scripts[0]
    $plan = @((Step-Of 'install' $a), (Step-Of 'script' $point))
    foreach ($asked in $true, $false) {
        $ran.Clear()
        $r = Invoke-Worker $plan -RestorePoint:$asked
        $op = Get-Newest
        if ($ran.Count -ne 2 -or $ran[0] -notmatch '\Apoint' -or $ran[1] -ne 'a' -or $r.Failed) { throw "asked $asked : $ran" }
        Assert-Text (@($op.actions | ForEach-Object { '{0}:{1}:{2}' -f $_.kind, $_.item.id, $_.status }) -join ' ') 'script:restore-point:ok install:a:ok'
        if ([bool]$op.restorePoint -ne $asked) { throw 'the note in the history' }
    }
    # The console keeps the order it was given.
    $ran.Clear(); $Toolbox.Mode = 'headless'
    [void](Invoke-Worker $plan)
    $ran[0] -eq 'a' -and $ran.Count -eq 2
}

Check 'plan: restore, retry and dry run create no restore point' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    $world = @{ a = $false }
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $world[$_.id] }) }
    function Uninstall-CatalogApp { param($App) [void]$ran.Add("un$($App.id)"); $world[$App.id] = $false; $true }
    function Install-CatalogApp { param($App) [void]$ran.Add($App.id); $world[$App.id] = -not $mock.fail; -not $mock.fail }
    $a = $Toolbox.Manifest.apps[0]
    $mock.fail = $true
    [void](Invoke-Worker @(Step-Of 'install' $a))
    $failed = (Get-Newest).id
    $mock.fail = $false; $ran.Clear()
    $r = Invoke-Worker -Retry $failed -RestorePoint
    if (($ran -join ' ') -ne 'a' -or $r.RestorePoint) { throw "retry: $ran" }
    $ran.Clear()
    $r = Invoke-Worker -Restore (Get-Newest).id -Apps -RestorePoint
    if (($ran -join ' ') -ne 'una' -or $r.RestorePoint) { throw "restore: $ran $($r.Log)" }
    $ran.Clear(); $Toolbox.DryRun = $true
    $r = Invoke-Worker @(Step-Of 'install' $a) -RestorePoint
    -not $ran.Count -and -not $r.RestorePoint -and $r.Log -match '\[dry run\] would create a restore point'
}

Check 'plan: Reinstall on a step installs that app only' {
    $Toolbox = New-PointSandbox
    . $PointMocks
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $true }) }
    $a, $b = $Toolbox.Manifest.apps
    $r = Invoke-Worker @((Step-Of 'install' $a), @{ Kind = 'install'; Item = $b; Reinstall = $true })
    if (($ran -join ' ') -ne 'b!' -or $r.Log -notmatch 'A is already installed, skipped' -or $Toolbox.Reinstall) { throw "$ran $($r.Log)" }
    # Gone meanwhile: a plain install does it.
    $ran.Clear()
    function Get-DetectedState { param($Apps) , @($Apps | ForEach-Object { $false }) }
    [void](Invoke-Worker @{ Kind = 'install'; Item = $b; Reinstall = $true })
    ($ran -join ' ') -eq 'b'
}

Check 'plan: the runspace gets the restore point switch and reports it' {
    # The real runspace. The catalog of the sandbox has no script, so it fails
    # before anything could run.
    $Toolbox = New-Sandbox
    $Toolbox.Manifest = @{ apps = @(); tweaks = @(); scripts = @(); presets = @() }
    $Sync.RestorePoint = 'created'; $Sync.Started = $true
    $plan = @(Step-Of 'script' @{ id = 's'; name = 'S'; run = 'payloads/_none.ps1' })
    if (-not (Start-ToolboxPlan -Plan $plan -RestorePoint $true)) { throw 'refused' }
    $watch = [Diagnostics.Stopwatch]::StartNew()
    if (-not $Sync.Handle.AsyncWaitHandle.WaitOne(60000)) { throw 'worker timed out' }
    $Sync.Shell.Dispose(); $Sync.Shell = $null
    $line = ''
    while ($Sync.LogQueue.TryDequeue([ref]$line)) { }
    $Sync.RestorePoint -eq 'failed' -and $Sync.RestorePointError -match 'no restore-point' -and
    -not $Sync.Started -and $Sync.Failed -eq 1 -and -not $Sync.Busy -and -not @(Get-ChildItem -LiteralPath $Toolbox.HistoryDir).Count
}

Check 'plan: installers may not close programs during a run, and only then' {
    $root = [Microsoft.Win32.Registry]::CurrentUser
    $base = 'Software\ToolboxTest-' + [guid]::NewGuid()
    $name = 'DisableAutomaticApplicationShutdown'
    $read = { param($Path) $key = $root.OpenSubKey($Path); if (-not $key) { return 'no key' }; try { "$($key.GetValue($name))" } finally { $key.Dispose() } }
    try {
        $root.CreateSubKey($base).Dispose()
        # No key before: made for the run, and one that a restart would remove.
        $guard = Start-InstallerGuard $root "$base\a"
        Assert-Text (& $read "$base\a") '1'
        $kept = try { $root.CreateSubKey("$base\a\sub").Dispose(); 'permanent' } catch { 'volatile' }
        Assert-Text $kept 'volatile'
        Stop-InstallerGuard $guard
        Assert-Text (& $read "$base\a") 'no key'
        # The policy of a company stays as it was, with everything beside it.
        $key = $root.CreateSubKey("$base\b"); $key.SetValue('Other', 5); $key.SetValue($name, 0, 'DWord')
        $guard = Start-InstallerGuard $root "$base\b"
        Assert-Text (& $read "$base\b") '1'
        Stop-InstallerGuard $guard
        Assert-Text "$(& $read "$base\b") $($key.GetValue('Other'))" '0 5'
        $key.SetValue($name, 1, 'DWord')
        if (Start-InstallerGuard $root "$base\b") { throw 'would take back a policy that was on' }
        $key.DeleteValue($name)
        Stop-InstallerGuard (Start-InstallerGuard $root "$base\b")
        Assert-Text "$(& $read "$base\b") $($key.GetValue('Other'))" ' 5'
        $key.Dispose()
    } finally { $root.DeleteSubKeyTree($base, $false) }

    $Toolbox = New-PointSandbox
    . $PointMocks
    $app = Step-Of 'install' $Toolbox.Manifest.apps[0]
    Assert-Text (Invoke-Worker $app).Guard 'on off'
    function Install-CatalogApp { throw 'broken' }
    Assert-Text (Invoke-Worker $app).Guard 'on off'
    $Toolbox.DryRun = $true
    Assert-Text (Invoke-Worker $app).Guard ''
    $true
}

Check 'plan: a scan that could not tell keeps a removal' {
    $c = New-PlanCatalog
    $c.a.installed = $null
    $r = Sync-PlanWithPc -Plan @((Step-Of 'uninstall' $c.a), (Step-Of 'uninstall' $c.b)) -Apps @($c.a, $c.b)
    Assert-Text (Get-PlanText $r.Plan) 'uninstall:a'
    Assert-Text (Get-PlanText $r.Dropped) 'uninstall:b'
    $true
}
