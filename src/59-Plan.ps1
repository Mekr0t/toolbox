# =============================================================================
#  Toolbox :: the change plan
# =============================================================================
# A plan is an array of steps @{ Kind; Item; Reinstall; Auto }. Kind and Item are
# those of the worker, Reinstall and Auto (added only as a requirement) are
# optional. Nothing here changes what it is given. Plans come back as output:
# wrap the call in @().

function Get-PlanKey {
    # An app and a tweak may share an id.
    param([hashtable] $Step)
    $group = switch ($Step.Kind) {
        { $_ -in 'tweak', 'untweak' } { 'tweaks'; break }
        'script' { 'scripts'; break }
        default { 'apps' }
    }
    '{0}:{1}' -f $group, $Step.Item.id
}

function Get-PlanAppIndex {
    param([object[]] $Apps)
    $byId = @{}
    foreach ($app in $Apps) { if ($app.id) { $byId[[string]$app.id] = $app } }
    $byId
}

function Test-PlanAppPresent {
    param([hashtable] $App)
    [bool]$App['installed'] -or [bool]$App['update']
}

function Test-InstalledUnknown {
    # Looked for, and it could not be told. Before the first scan there is no key.
    param([hashtable] $App)
    $App.ContainsKey('installed') -and $null -eq $App['installed'] -and -not $App['update']
}

function Add-PlanNeeds {
    # Appends to $List what the installs in $From need and neither the PC nor the plan has.
    param([Collections.ArrayList] $List, [object[]] $From, [object[]] $Apps)
    $byId = Get-PlanAppIndex $Apps
    $planned = @{}
    foreach ($step in $List) { $planned[(Get-PlanKey $step)] = $true }
    $queue = New-Object Collections.Queue
    foreach ($step in $From) { if ($step.Kind -eq 'install') { $queue.Enqueue($step) } }
    while ($queue.Count) {
        foreach ($need in @($queue.Dequeue().Item.requires | Where-Object { $_ })) {
            # One planned for uninstall stays: that is a conflict to show.
            if ($planned["apps:$need"] -or -not $byId[$need] -or (Test-PlanAppPresent $byId[$need])) { continue }
            $added = @{ Kind = 'install'; Item = $byId[$need]; Auto = $true }
            $planned["apps:$need"] = $true
            [void]$List.Add($added)
            $queue.Enqueue($added)
        }
    }
}

function Remove-PlanOrphans {
    # Drops the automatic installs nothing planned needs any more.
    param([object[]] $Plan)
    do {
        $count = @($Plan).Count
        $needed = @($Plan | Where-Object { $_.Kind -eq 'install' } | ForEach-Object { $_.Item.requires } | Where-Object { $_ })
        $Plan = @($Plan | Where-Object { -not $_.Auto -or $needed -contains $_.Item.id })
    } while (@($Plan).Count -lt $count)
    $Plan
}

function Add-PlanSteps {
    # One step per entry: a new action replaces the old one, in its place. With
    # -NoNeeds a missing requirement is left to Get-PlanConflicts.
    param([object[]] $Plan, [object[]] $Steps, [object[]] $Apps, [switch] $NoNeeds)
    $list = New-Object Collections.ArrayList
    $at = @{}
    foreach ($step in @($Plan | Where-Object { $_ })) { $at[(Get-PlanKey $step)] = $list.Add($step.Clone()) }
    $added = @(foreach ($step in @($Steps | Where-Object { $_ })) {
        $new = $step.Clone()
        $new.Remove('Auto')   # asked for by name
        $key = Get-PlanKey $new
        if ($at.ContainsKey($key)) { $list[$at[$key]] = $new } else { $at[$key] = $list.Add($new) }
        $new
    })
    if (-not $NoNeeds) { Add-PlanNeeds -List $list -From $added -Apps $Apps }
    Remove-PlanOrphans @($list)
}

function Get-PlanUsers {
    # The planned installs that need the app, directly or through another planned one.
    param([object[]] $Plan, [string] $Id)
    $installs = @($Plan | Where-Object { $_.Kind -eq 'install' })
    $needed = @{ $Id = $true }
    $users = @{}
    do {
        $more = $false
        foreach ($step in $installs) {
            $own = [string]$step.Item.id
            if ($own -eq $Id -or $users[$own]) { continue }
            if (@($step.Item.requires | Where-Object { $_ -and $needed[$_] }).Count) {
                $users[$own] = $needed[$own] = $more = $true
            }
        }
    } while ($more)
    $installs | Where-Object { $users[[string]$_.Item.id] }
}

function Remove-PlanSteps {
    # Users of a removed requirement stay: the window asks about them first.
    param([object[]] $Plan, [string[]] $Keys)
    Remove-PlanOrphans @($Plan | Where-Object { $_ -and $Keys -notcontains (Get-PlanKey $_) } | ForEach-Object { $_.Clone() })
}

function Add-PlanInOrder {
    <#  Appends one step, behind those that have to run before it: what it needs,
        or with -UsersFirst what needs it. #>
    param([hashtable] $Step, [object[]] $Steps, [hashtable] $Needs, [bool] $UsersFirst,
          [hashtable] $Placed, [Collections.ArrayList] $Result)
    $id = [string]$Step.Item.id
    if ($Placed[$id]) { return }
    $Placed[$id] = $true
    foreach ($other in $Steps) {
        $otherId = [string]$other.Item.id
        $before = if ($UsersFirst) { $Needs[$otherId] -contains $id } else { $Needs[$id] -contains $otherId }
        if ($before) { Add-PlanInOrder $other $Steps $Needs $UsersFirst $Placed $Result }
    }
    [void]$Result.Add($Step)
}

function Get-PlanOrder {
    param([object[]] $Plan, [object[]] $Apps)
    $all = @($Plan | Where-Object { $_ })
    $needs = @{}   # app id -> everything it needs, planned or not
    foreach ($step in $all) {
        if ($step.Kind -in 'install', 'uninstall') { $needs[[string]$step.Item.id] = @(Get-RequiredIds -Id $step.Item.id -Apps $Apps) }
    }
    $isPoint = { $_.Kind -eq 'script' -and $_.Item.id -eq 'restore-point' }
    $all | Where-Object $isPoint
    foreach ($kind in 'install', 'update', 'uninstall', 'tweak', 'untweak', 'script') {
        $steps = @($all | Where-Object { $_.Kind -eq $kind -and -not (& $isPoint) })
        if ($kind -notin 'install', 'uninstall') { $steps; continue }
        $result = New-Object Collections.ArrayList
        $placed = @{}
        foreach ($step in $steps) { Add-PlanInOrder $step $steps $needs ($kind -eq 'uninstall') $placed $result }
        $result
    }
}

function Get-PlanConflicts {
    # -> @{ Type = 'needed'|'missing'; App; Need }, App and Need being catalog apps.
    param([object[]] $Plan, [object[]] $Apps)
    $byId = Get-PlanAppIndex $Apps
    $kinds = @{}
    foreach ($step in @($Plan | Where-Object { $_ })) { $kinds[(Get-PlanKey $step)] = $step.Kind }
    foreach ($app in $Apps) {
        $kind = $kinds["apps:$($app.id)"]
        foreach ($need in @($app.requires | Where-Object { $_ } | Select-Object -Unique)) {
            if (-not $byId[$need]) { continue }
            $needKind = $kinds["apps:$need"]
            if ($needKind -eq 'uninstall') {
                if ($kind -ne 'uninstall' -and ($kind -or (Test-PlanAppPresent $app))) {
                    @{ Type = 'needed'; App = $app; Need = $byId[$need] }
                }
            } elseif ($kind -eq 'install' -and $needKind -ne 'install' -and -not (Test-PlanAppPresent $byId[$need])) {
                @{ Type = 'missing'; App = $app; Need = $byId[$need] }
            }
        }
    }
}

function Resolve-PlanConflict {
    param([object[]] $Plan, [hashtable] $Conflict, [ValidateSet('keep', 'drop', 'add')][string] $Choice, [object[]] $Apps, [switch] $NoNeeds)
    $appKey = "apps:$($Conflict.App.id)"
    $needKey = "apps:$($Conflict.Need.id)"
    if ($Choice -eq 'drop') {
        # An app on the PC needs the other one with or without a step of its own.
        if ($Conflict.Type -eq 'needed' -and (Test-PlanAppPresent $Conflict.App)) {
            Add-PlanSteps -Plan $Plan -Steps @{ Kind = 'uninstall'; Item = $Conflict.App } -Apps $Apps
        } else { Remove-PlanSteps -Plan $Plan -Keys $appKey }
        return
    }
    if ($Choice -eq 'keep' -and $Conflict.Type -eq 'needed') {
        $list = New-Object Collections.ArrayList
        foreach ($step in @(Remove-PlanSteps -Plan $Plan -Keys $needKey)) { [void]$list.Add($step) }
        if (-not $NoNeeds) { Add-PlanNeeds -List $list -From @($list) -Apps $Apps }
    } elseif ($Choice -eq 'add' -and $Conflict.Type -eq 'missing') {
        $list = New-Object Collections.ArrayList
        foreach ($step in @(Remove-PlanSteps -Plan $Plan -Keys $needKey)) { [void]$list.Add($step) }
        # Auto: it goes again when what needs it does.
        $added = @{ Kind = 'install'; Item = $Conflict.Need; Auto = $true }
        [void]$list.Add($added)
        if (-not $NoNeeds) { Add-PlanNeeds -List $list -From $added -Apps $Apps }
    } else {
        throw "'$Choice' does not resolve a '$($Conflict.Type)' conflict"
    }
    $list
}

function Get-PlanMeta {
    # -> @{ Risk; Reversible; Restart } of one step.
    param([hashtable] $Step)
    $item = $Step.Item
    $meta = switch ($Step.Kind) {
        'install'   { 'low', $(if ($Step.Reinstall) { 'no' } else { 'uninstall' }), 'maybe' }
        'update'    { 'low', 'no', 'maybe' }
        'uninstall' { $(if ((Get-ItemProp $item 'category' '') -eq 'Debloat') { 'advanced' } else { 'low' }), 'limited', 'maybe' }
        default {
            (Get-ItemProp $item 'risk' 'low'),
            $(if ($Step.Kind -eq 'script') { Get-ItemProp $item 'reversible' 'no' } else { 'yes' }),
            (Get-ItemProp $item 'restart' 'no')
        }
    }
    @{ Risk = $meta[0]; Reversible = $meta[1]; Restart = $meta[2] }
}

function Sync-PlanWithPc {
    # After a scan: what the PC already is leaves the plan. -> @{ Plan; Dropped }
    # The markers of updates come from winget: only with -Updates are they known.
    param([object[]] $Plan, [object[]] $Apps, [switch] $Updates)
    $byId = Get-PlanAppIndex $Apps
    $keep = New-Object Collections.ArrayList
    $dropped = New-Object Collections.ArrayList
    foreach ($step in @($Plan | Where-Object { $_ })) {
        $app = if ($step.Kind -in 'install', 'uninstall', 'update') { $byId[[string]$step.Item.id] }
        $done = $false
        if ($app -and $app.ContainsKey('installed')) {
            $done = switch ($step.Kind) {
                'install'   { -not $step.Reinstall -and (Test-PlanAppPresent $app) }
                'uninstall' { -not (Test-PlanAppPresent $app) -and -not (Test-InstalledUnknown $app) }
                'update'    { $Updates -and -not $app['update'] }
            }
        }
        if ($done) { [void]$dropped.Add($step.Clone()) } else { [void]$keep.Add($step.Clone()) }
    }
    # What only a dropped install needed goes with it.
    @{ Plan = @(if ($dropped.Count) { Remove-PlanOrphans @($keep) } else { $keep }); Dropped = @($dropped) }
}

function Get-PresetSteps {
    # -> @{ Steps; Skipped }, Skipped counting what is already in place. With
    # -Reinstall installed apps are not skipped but installed again.
    param([hashtable] $Preset, [hashtable] $Manifest, [hashtable] $TweakStates, [switch] $Reinstall)
    $skipped = 0
    $steps = @(foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $byId = Get-PlanAppIndex $Manifest[$kind]
        foreach ($id in @($Preset[$kind] | Where-Object { $_ } | Select-Object -Unique)) {
            $item = $byId[[string]$id]
            if (-not $item) { continue }
            if ($kind -eq 'apps') {
                # Removal-only entries have nothing to install.
                $can = [bool]@($item['install'] | Where-Object { $_ }).Count
                if (Test-PlanAppPresent $item) {
                    if ($Reinstall -and $can) { @{ Kind = 'install'; Item = $item; Reinstall = $true } } else { $skipped++ }
                } elseif ($can) { @{ Kind = 'install'; Item = $item } }
            } elseif ($kind -eq 'tweaks') {
                if ($TweakStates -and $TweakStates[[string]$id] -eq 'on') { $skipped++ }
                else { @{ Kind = 'tweak'; Item = $item } }
            } else {
                @{ Kind = 'script'; Item = $item }
            }
        }
    })
    @{ Steps = $steps; Skipped = $skipped }
}

function Get-PlanEnvironment {
    # What the plan check says about this PC. Local, read-only, no request.
    # Looking for a missing winget can take seconds; -NoWinget leaves it out.
    param([switch] $NoWinget)
    $found = @{ Admin = $null; FreeBytes = $null; Drive = $null; Online = $null; Winget = $null }
    try {
        # Previews do not load 00-Preflight, which has the same test.
        $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $found.Admin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { }
    try {
        $found.Drive = [string]$env:SystemDrive
        $found.FreeBytes = (New-Object IO.DriveInfo($found.Drive)).AvailableFreeSpace
    } catch { }
    try { $found.Online = [Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() } catch { }
    if (-not $NoWinget) { try { $found.Winget = Get-WingetPath } catch { } }
    $found
}
