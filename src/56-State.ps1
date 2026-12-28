# =============================================================================
#  Toolbox :: is a tweak on right now?
# =============================================================================
# Compares what a tweak would set with what Windows has. It reads only, so it
# also works without elevation. Tweaks that are nothing but a payload say what
# to look for in "detect": { "hibernation": false } or { "powerplan": [guids] }.

function Test-RegistryEntry {
    param([hashtable] $Entry)
    $name = [string](Get-ItemProp $Entry 'name' '')
    $type = [string](Get-ItemProp $Entry 'type' 'DWord')
    $now = Get-RegSnapshot $Entry.path $name
    $now.existed -and $now.type -eq $type -and
        (Get-RegComparable $type $now.value) -ceq (Get-RegComparable $type $Entry.value)
}

function Get-TweakState {
    <#  -> 'on', 'off', 'partly', or $null when it cannot be told. A service or
        task that this Windows does not have counts neither way. #>
    param([hashtable] $Tweak)
    try {
        $found = @(
            foreach ($entry in @(Get-ItemProp $Tweak 'registry' @())) { if ($entry) { [bool](Test-RegistryEntry $entry) } }
            foreach ($entry in @(Get-ItemProp $Tweak 'services' @())) {
                $now = if ($entry) { Get-ServiceState $entry.name }
                if ($now) { $now.startup -eq $entry.startup }
            }
            foreach ($name in @(Get-ItemProp $Tweak 'tasks' @())) {
                $now = if ($name) { Get-TaskState $name }
                if ($now) { -not $now.enabled }
            }
            $detect = Get-ItemProp $Tweak 'detect' @{}
            if ($detect.ContainsKey('hibernation')) { (Get-HibernationState).enabled -eq $detect.hibernation }
            if ($detect.ContainsKey('powerplan')) { @($detect.powerplan) -contains (Get-PowerPlanState).active }
        )
    } catch { return $null }
    if (-not $found.Count) { return $null }
    $on = @($found | Where-Object { $_ }).Count
    if ($on -eq $found.Count) { 'on' } elseif ($on) { 'partly' } else { 'off' }
}
