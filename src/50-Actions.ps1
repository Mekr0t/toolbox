# =============================================================================
#  Toolbox :: catalog actions (apps / tweaks / scripts)
# =============================================================================

function Invoke-InstallStep {
    param([hashtable] $Step, [bool] $Reinstall)
    $type  = ('' + (Get-ItemProp $Step 'type' 'winget')).ToLower()
    $id    = Get-ItemProp $Step 'id'   ''
    $args  = Get-ItemProp $Step 'args' ''
    # Without it both only look for an upgrade, find none and call that a success.
    if ($Reinstall -and $type -in 'winget', 'choco') { $args = "$args --force".Trim() }
    switch ($type) {
        'winget'   { return Install-ViaWinget   -Id $id -ExtraArgs $args }
        'choco'    { return Install-ViaChoco    -Id $id -ExtraArgs $args }
        'scoop'    { return Install-ViaScoop    -Id $id -ExtraArgs $args }
        'download' { return Install-ViaDownload -Url (Get-ItemProp $Step 'url' '') -ExtraArgs $args -FileName (Get-ItemProp $Step 'file' $null) }
        'script'   { return Invoke-Payload      -Path (Get-ItemProp $Step 'path' '') }
        'appx'     { Set-AttemptError 'it can only be reinstalled from the Microsoft Store'; Write-Log '  appx entries are removal-only - reinstall from the Microsoft Store' 'warn'; return $false }
        default    { Set-AttemptError 'unknown install type'; Write-Log "unknown install type '$type'" 'err'; return $false }
    }
}

function Invoke-UninstallStep {
    param([hashtable] $Step)
    $type = ('' + (Get-ItemProp $Step 'type' 'winget')).ToLower()
    $id   = Get-ItemProp $Step 'id'   ''
    $args = Get-ItemProp $Step 'args' ''
    switch ($type) {
        'winget' { return Uninstall-ViaWinget -Id $id -ExtraArgs $args }
        'choco'  { return Uninstall-ViaChoco  -Id $id -ExtraArgs $args }
        'scoop'  { return Uninstall-ViaScoop  -Id $id -ExtraArgs $args }
        'appx'   { return Uninstall-ViaAppx   -Id $id -ExtraArgs $args }
        'script' { return Invoke-Payload      -Path (Get-ItemProp $Step 'path' '') }
        default  { Set-AttemptError 'it cannot uninstall'; Write-Log "cannot uninstall via '$type'" 'warn'; return $false }
    }
}

function Invoke-Payload {
    # Runs a .ps1 hosted next to the catalog on your server.
    param([Parameter(Mandatory)][string] $Path)
    Write-Log "  running payload $Path" 'dim'
    $code = Get-RemoteText $Path
    if ($Toolbox.Offline) { Write-Log '  the server does not answer, using the saved copy' 'dim' }
    $sb   = [scriptblock]::Create($code)
    $ErrorActionPreference = 'Stop'
    & $sb | Out-Null
    $true
}

function Get-InstallSteps {
    <#  The sources of an app in the order they are tried. -Manager puts winget or
        Chocolatey before the other one; any other source keeps its place. #>
    param([hashtable] $App, [string] $Manager)
    $steps = @(Get-ItemProp $App 'install' @() | Where-Object { $_ })
    if (-not $Manager) { return $steps }
    $type = { param($Step) ([string](Get-ItemProp $Step 'type' 'winget')).ToLower() }
    $both = @($steps | Where-Object { (& $type $_) -in 'winget', 'choco' })
    $both = @($both | Where-Object { (& $type $_) -eq $Manager }) + @($both | Where-Object { (& $type $_) -ne $Manager })
    $next = 0
    foreach ($step in $steps) { if ($both -contains $step) { $both[$next++] } else { $step } }
}

function Install-CatalogApp {
    param([hashtable] $App, [bool] $Reinstall)
    $name  = Get-ItemProp $App 'name' (Get-ItemProp $App 'id' '?')
    $steps = @(Get-InstallSteps $App $RunOptions.Manager)
    if (-not $steps) { Write-Log "$name has no install steps" 'err'; return $false }
    Write-Log "Installing $name" 'step'
    foreach ($step in $steps) {
        $type = Get-ItemProp $step 'type' 'winget'
        Start-Attempt $type
        try {
            if (Invoke-InstallStep $step $Reinstall) { Write-Log "$name installed (via $type)" 'ok'; return $true }
            Write-Log "$name : $type failed, trying next source" 'warn'
        } catch {
            Set-AttemptError $_
            Write-Log "$name : $type errored - $($_.Exception.Message)" 'warn'
        }
    }
    Write-Log "$name FAILED - every source exhausted" 'err'
    $false
}

function Uninstall-CatalogApp {
    param([hashtable] $App)
    $name  = Get-ItemProp $App 'name' (Get-ItemProp $App 'id' '?')
    # Fall back to the install steps: winget/choco/scoop uninstall by the same id.
    # In the same order, or Chocolatey would go on listing what winget removed.
    $steps = @(Get-ItemProp $App 'uninstall' @(Get-InstallSteps $App $RunOptions.Manager))
    Write-Log "Removing $name" 'step'
    foreach ($step in $steps) {
        Start-Attempt (Get-ItemProp $step 'type' 'winget')
        try {
            if (Invoke-UninstallStep $step) { Write-Log "$name removed" 'ok'; return $true }
        } catch {
            Set-AttemptError $_
            Write-Log "$name : $($_.Exception.Message)" 'warn'
        }
    }
    Write-Log "$name could not be removed automatically" 'err'
    $false
}
