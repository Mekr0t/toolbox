# =============================================================================
#  Toolbox :: updates and requirements between apps
# =============================================================================

function Get-AppWingetId {
    # Only the winget step of an app can tell about updates.
    param([hashtable] $App)
    foreach ($step in @(Get-ItemProp $App 'install' @())) {
        if ($step -and (Get-ItemProp $step 'type' 'winget') -eq 'winget') { return [string](Get-ItemProp $step 'id' '') }
    }
    ''
}

function ConvertFrom-WingetUpgrade {
    <#  'winget upgrade' output + winget ids -> @{ id = @{ Id; Current; Available } }.
        Headers, column widths and footers are localized, so only rows that hold
        a known id followed by two versions (and maybe a source) count. #>
    param([string] $Text, [string[]] $Ids)
    $found = @{}
    if (-not $Text) { return $found }
    # A lone CR is how progress output overwrites a line.
    $lines = $Text -split "`r`n|`n|`r"
    foreach ($id in $Ids) {
        if (-not $id) { continue }
        $pattern = '(?i)(?:^|\s)' + [regex]::Escape($id) +
            '\s+(?<current>(?:[<>]\s*)?(?:\S*\d\S*|Unknown))\s+(?<available>\S*\d\S*)(?:\s+[A-Za-z][\w.-]*)?\s*$'
        foreach ($line in $lines) {
            if ($line -match $pattern) {
                $found[$id] = @{ Id = $id; Current = $Matches.current; Available = $Matches.available }
                break
            }
        }
    }
    $found
}

function Invoke-UpgradeList {
    <#  Runs the read-only 'winget upgrade' and returns its output, or $null when
        $State.Stop was set meanwhile. Never installs winget. #>
    param([hashtable] $State, [string] $Path, [string] $Arguments, [int] $TimeoutSec = 120)
    if (-not $Path) { $Path = Get-WingetPath }
    if (-not $Path) { throw 'winget is not available' }
    if (-not $Arguments) { $Arguments = 'upgrade --accept-source-agreements --disable-interactivity' }

    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $Path
    $info.Arguments = $Arguments
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [Text.Encoding]::UTF8

    if ($State.Stop) { return $null }
    $process = [Diagnostics.Process]::Start($info)
    try {
        $State.Process = $process
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while (-not $process.WaitForExit(100)) {
            if ($State.Stop) { return $null }
            if ($watch.Elapsed.TotalSeconds -gt $TimeoutSec) { throw "winget did not answer within $TimeoutSec s" }
        }
        if ($State.Stop) { return $null }
        if (-not $output.Wait(5000)) { throw 'winget output could not be read' }
        # "no applicable update" and "no package found" are just an empty list.
        if ($process.ExitCode -notin 0, -1978335189, -1978335212) { throw "winget failed (exit $($process.ExitCode))" }
        [string]$output.Result
    } finally {
        try { if (-not $process.HasExited) { $process.Kill() } } catch { }
        # Kill returns before the process is gone, and a plan waits for that.
        [void]$process.WaitForExit(5000)
    }
}

function Update-CatalogApp {
    param([hashtable] $App)
    $name = Get-ItemProp $App 'name' (Get-ItemProp $App 'id' '?')
    $id = Get-AppWingetId $App
    Start-Attempt 'winget'
    if (-not $id) { Set-AttemptError 'it has no winget source'; Write-Log "$name has no winget source, so it cannot be updated" 'err'; return $false }
    Write-Log "Updating $name" 'step'
    # No fallback: a second package manager would install a second copy.
    if (Update-ViaWinget -Id $id) { return $true }
    Write-Log "$name could not be updated" 'err'
    $false
}

# --- requirements ------------------------------------------------------------

function Assert-Requirements {
    <#  Throws on an unknown id, a self reference or a cycle in "requires".
        Used by build.ps1. #>
    param([object[]] $Apps)
    $requires = @{}
    foreach ($app in $Apps) { $requires[[string]$app.id] = @($app.requires | Where-Object { $_ }) }
    foreach ($id in @($requires.Keys)) {
        foreach ($need in $requires[$id]) {
            if ($need -isnot [string] -or -not $requires.ContainsKey($need)) { throw "app '$id' requires unknown app '$need'" }
            if ($need -eq $id) { throw "app '$id' requires itself" }
        }
    }
    $done = @{}
    $visit = {
        param([string] $Id, [string[]] $Trail)
        if ($done[$Id]) { return }
        if ($Trail -contains $Id) { throw "apps require each other: $((@($Trail) + $Id) -join ' -> ')" }
        foreach ($need in $requires[$Id]) { & $visit $need (@($Trail) + $Id) }
        $done[$Id] = $true
    }
    foreach ($id in @($requires.Keys | Sort-Object)) { & $visit $id @() }
}

function Get-RequiredIds {
    <#  Everything an app needs, directly or through another app. #>
    param([string] $Id, [object[]] $Apps)
    $byId = @{}
    foreach ($app in $Apps) { $byId[[string]$app.id] = $app }
    $seen = @{}
    $queue = New-Object Collections.Queue
    $queue.Enqueue($Id)
    while ($queue.Count) {
        foreach ($need in @($byId[[string]$queue.Dequeue()].requires | Where-Object { $_ })) {
            if (-not $seen[$need]) { $seen[$need] = $true; $need; $queue.Enqueue($need) }
        }
    }
}

function Expand-Requirements {
    <#  Puts what an app needs in front of it: the missing requirements are
        added, ones already in the plan are moved up, everything else keeps its
        order. With -NoAdd nothing is added. -> @{ Plan; Notes } #>
    param([object[]] $Plan, [object[]] $Apps, [string[]] $Installed, [switch] $NoAdd)
    $byId = @{}
    foreach ($app in $Apps) { if ($app.id) { $byId[[string]$app.id] = $app } }
    $wanted = @{}
    foreach ($step in $Plan) { if ($step.Kind -eq 'install' -and $step.Item.id) { $wanted[[string]$step.Item.id] = $step } }

    $result = New-Object Collections.ArrayList
    $notes = New-Object Collections.ArrayList
    $placed = @{}
    $place = {
        param($Step)
        $id = [string]$Step.Item.id
        if ($placed[$id]) { return }
        $placed[$id] = $true   # before recursing, so a cycle cannot loop
        foreach ($need in @($Step.Item.requires | Where-Object { $_ })) {
            if ($wanted[$need]) { & $place $wanted[$need] }
            elseif (-not $NoAdd -and -not $placed[$need] -and $byId[$need] -and $Installed -notcontains $need) {
                [void]$notes.Add(('{0} needs {1}, which is not installed: added' -f $Step.Item.name, $byId[$need].name))
                & $place @{ Kind = 'install'; Item = $byId[$need] }
            }
        }
        [void]$result.Add($Step)
    }
    foreach ($step in $Plan) {
        if ($step.Kind -eq 'install' -and $step.Item.id) { & $place $step }
        else { [void]$result.Add($step) }
    }
    @{ Plan = @($result); Notes = @($notes) }
}
