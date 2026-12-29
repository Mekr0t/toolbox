# =============================================================================
#  Toolbox :: is a tweak on right now?
# =============================================================================
# Compares what a tweak would set with what Windows has. It reads only, so it
# also works without elevation. Tweaks that are nothing but a payload say what
# to look for in "detect": { "hibernation": false } or { "powerplan": [guids] }.

function Test-RegistryEntry {
    param([hashtable] $Entry, [hashtable] $Now)
    $name = [string](Get-ItemProp $Entry 'name' '')
    $type = [string](Get-ItemProp $Entry 'type' 'DWord')
    if (-not $Now) { $Now = Get-RegSnapshot $Entry.path $name }
    $now.existed -and $now.type -eq $type -and
        (Get-RegComparable $type $now.value) -ceq (Get-RegComparable $type $Entry.value)
}

function Get-TweakState {
    <#  -> 'on', 'off', 'partly', or $null when it cannot be told. A service or
        task that this Windows does not have counts neither way.
        -Known holds recorded entry states to judge instead of the PC. #>
    param([hashtable] $Tweak, [object[]] $Known)
    $recorded = {
        param($Kind, $Name, $Path)
        $Known | Where-Object { $_ -and $_.kind -eq $Kind -and $_.name -eq $Name -and $_.path -eq $Path } | Select-Object -First 1
    }
    $look = {
        param($Kind, $Name)
        if ($null -eq $Known) {
            switch ($Kind) {
                'service'     { Get-ServiceState $Name }
                'task'        { Get-TaskState $Name }
                'hibernation' { Get-HibernationState }
                'powerplan'   { Get-PowerPlanState }
            }
            return
        }
        $state = & $recorded $Kind $Name
        # Absent then and now counts neither way. Anything else was not recorded.
        if (-not $state -and ($Kind -notin 'service', 'task' -or (Get-PreviewEntryState @{ kind = $Kind; name = $Name }))) {
            throw "no record of $Kind $Name"
        }
        $state
    }
    try {
        $found = @(
            foreach ($entry in @(Get-ItemProp $Tweak 'registry' @())) {
                if (-not $entry) { continue }
                $now = if ($null -ne $Known) {
                    & $recorded 'registry' ([string](Get-ItemProp $entry 'name' '')) $entry.path
                }
                if ($null -ne $Known -and -not $now) { throw "no record of $($entry.path)" }
                [bool](Test-RegistryEntry $entry $now)
            }
            foreach ($entry in @(Get-ItemProp $Tweak 'services' @())) {
                $now = if ($entry) { & $look 'service' $entry.name }
                if ($now) { $now.startup -eq $entry.startup }
            }
            foreach ($name in @(Get-ItemProp $Tweak 'tasks' @())) {
                $now = if ($name) { & $look 'task' $name }
                if ($now) { -not $now.enabled }
            }
            $detect = Get-ItemProp $Tweak 'detect' @{}
            if ($detect.ContainsKey('hibernation')) { (& $look 'hibernation').enabled -eq $detect.hibernation }
            if ($detect.ContainsKey('powerplan')) { @($detect.powerplan) -contains (& $look 'powerplan').active }
        )
    } catch { return $null }
    if (-not $found.Count) { return $null }
    $on = @($found | Where-Object { $_ }).Count
    if ($on -eq $found.Count) { 'on' } elseif ($on) { 'partly' } else { 'off' }
}
