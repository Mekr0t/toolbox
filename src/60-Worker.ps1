# =============================================================================
#  Toolbox :: background worker
# =============================================================================
# All installing happens in a separate STA runspace so the window keeps
# repainting. The worker touches no WPF object -- it writes to $Sync only.

$WorkerFunctions = @(
    'Write-Log', 'Set-Status', 'Test-Cmd', 'Get-RemoteText', 'Invoke-Cli', 'Invoke-CheckedCli',
    'ConvertTo-Hashtable', 'Get-ItemProp', 'Remove-Bom', 'Get-TextHash', 'Assert-ContentHash',
    'Get-WingetPath', 'Initialize-Winget', 'Install-ViaWinget', 'Uninstall-ViaWinget',
    'Initialize-Choco', 'Install-ViaChoco', 'Uninstall-ViaChoco',
    'Get-ScoopShim', 'Initialize-Scoop', 'Install-ViaScoop', 'Uninstall-ViaScoop',
    'Save-ReapplySnapshot', 'Install-ViaDownload', 'Uninstall-ViaAppx', 'Invoke-InstallStep', 'Invoke-UninstallStep', 'Invoke-Payload',
    'Install-CatalogApp', 'Uninstall-CatalogApp',
    'Get-TweakBackupPath', 'Get-TweakBackup', 'Save-TweakBackup', 'Set-RegValue', 'Get-RegSnapshot', 'Restore-RegSnapshot',
    'Set-CatalogTweak', 'Undo-CatalogTweak', 'Invoke-CatalogScript',
    'ConvertTo-RegData', 'Get-RegComparable', 'Get-ServiceDelayed', 'Get-ServiceState', 'Set-ServiceState',
    'Get-TaskParams', 'Get-TaskState', 'Get-PowerPlanState', 'Set-PowerPlanState', 'Get-LegacyPowerPlanFile',
    'Get-LegacyPowerPlanState', 'Get-HibernationState', 'Get-CaptureState', 'Get-EntryState', 'Restore-Entry',
    'Get-InstalledIndex', 'Get-AppxIndex', 'Test-AppInstalled', 'Get-DetectedState',
    'Write-AtomicFile', 'Test-OperationId', 'Get-OperationPath', 'Save-Operation', 'Read-Operation',
    'Get-OperationList', 'Get-CurrentSid', 'Get-JournalItem', 'Get-PlanTitle', 'New-Operation',
    'Get-ToolboxMutexName', 'New-ToolboxMutex', 'Enter-ToolboxMutex', 'Set-InterruptedOperations', 'Read-BackupText',
    'Start-JournalEntries', 'Complete-JournalEntries', 'Test-StateEqual', 'Get-EntryLabel', 'Test-PayloadPath',
    'Test-ItemPayloads', 'Test-StoreOnlyApp', 'Test-ActionRestorable', 'Get-RestorePlan', 'Restore-BackupText',
    'Invoke-RevertAction', 'Set-RestoredFlags'
)

function Get-WorkerPrelude {
    ($WorkerFunctions | ForEach-Object {
        "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}"
    }) -join "`n"
}

$WorkerBody = {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $Journal = $null
    $mutex = $null
    $held = $false
    $operation = $null
    try {
        if (-not $Toolbox.DryRun) {
            try {
                $mutex = New-ToolboxMutex
                $held = Enter-ToolboxMutex $mutex
            } catch {
                # Held by another account: it cannot even be opened.
                Write-Log "  lock: $($_.Exception.Message)" 'dim'
            }
            if (-not $held) {
                $Sync.Failed = 1
                $Sync.Status = 'Another Toolbox operation is running'
                $Sync.Error = $Sync.Status
                Write-Log 'Another Toolbox operation is running on this machine. Nothing was changed.' 'err'
                return
            }
            Set-InterruptedOperations
        }

        $source = $null
        $kind = 'run'
        $title = $PlanTitle
        if ($RestoreRequest) {
            # Read under the mutex, so the plan cannot be stale.
            $source = Read-Operation $RestoreRequest.Id
            $restorePlan = Get-RestorePlan $source ([bool]$RestoreRequest.Apps)
            foreach ($note in $restorePlan.Notes) { Write-Log $note.Text $note.Level }
            $Plan = @($restorePlan.Steps)
            $kind = 'restore'
            $title = "Restore: $($source.title)"
        }

        $total = @($Plan).Count
        $Sync.Total = $total
        if ($source -and -not $total) {
            $Sync.Progress = 100
            if (-not $RestoreRequest.Apps -and (Get-RestorePlan $source $true).Steps.Count) {
                $Sync.Status = 'Only apps are left to restore'
                Write-Log "Only apps are left to restore, and they were not included. TOOLBOX_RESTORE_APPS='1' includes them." 'warn'
                return
            }
            $Sync.Status = 'Nothing left to restore'
            Write-Log 'Nothing left to restore.' 'ok'
            return
        }
        if (-not $title) { $title = Get-PlanTitle $Plan }
        if (-not $Toolbox.DryRun) {
            $operation = New-Operation -Kind $kind -Title $title -SourceId $(if ($source) { $source.id }) -Plan $Plan
        }

        $appSteps = @(for ($i = 0; $i -lt $total; $i++) {
            if (@($Plan)[$i].Kind -in 'install', 'uninstall') { $i }
        })
        $detectPending = $false
        $detect = {
            param([string] $Field)
            try {
                $states = Get-DetectedState @($appSteps | ForEach-Object { @($Plan)[$_].Item })
                for ($n = 0; $n -lt $appSteps.Count; $n++) { $operation.actions[$appSteps[$n]].$Field = $states[$n] }
            } catch {
                Write-Log "Installed-app detection failed: $($_.Exception.Message)" 'warn'
            }
        }

        $index = 0
        $failed = 0
        Write-Log "--- starting $total task(s) ---" 'step'

        foreach ($action in $Plan) {
            if ($Sync.Cancel) { Write-Log 'Cancelled by user.' 'warn'; break }
            $index++
            $Sync.Done     = $index
            $Sync.Progress = [int]((($index - 1) / [Math]::Max($total, 1)) * 100)
            $label = if ($action.Item -is [hashtable]) { $action.Item['name'] } else { '' }
            $Sync.Status = "[$index/$total] $label"

            if ($Toolbox.DryRun) {
                $verb = if ($action.Kind -eq 'revert') { 'restore' } else { $action.Kind }
                Write-Log ('[dry run] would {0}: {1}' -f $verb, $label) 'warn'
                continue
            }

            $record = if ($operation) { $operation.actions[$index - 1] }
            $Journal = if ($operation) { @{ Op = $operation; Action = $record; Changed = 0; BackupId = $null } }
            $success = $false
            try {
                if ($record) {
                    if ($appSteps.Count -and $appSteps[0] -eq ($index - 1)) {
                        & $detect 'installedBefore'
                        $detectPending = $true
                    }
                    $record.status = 'running'
                    try { Save-Operation $operation }
                    catch { throw "history cannot be written, so nothing was changed: $($_.Exception.Message)" }
                }

                $skip = $false
                if ($source -and $action.Kind -ne 'revert') {
                    Test-ItemPayloads $action.Item
                    $skip = ($action.Kind -eq 'uninstall' -and $record.installedBefore -eq $false) -or
                            ($action.Kind -eq 'install' -and $record.installedBefore -eq $true)
                }
                if ($skip) {
                    Write-Log "$label is already as it was before, skipped" 'dim'
                    $success = $true
                    $record.status = 'skipped'
                } else {
                    $ok = switch ($action.Kind) {
                        'install'   { Install-CatalogApp    $action.Item }
                        'uninstall' { Uninstall-CatalogApp  $action.Item }
                        'tweak'     { Set-CatalogTweak      $action.Item }
                        'untweak'   { Undo-CatalogTweak     $action.Item }
                        'script'    { Invoke-CatalogScript  $action.Item }
                        'revert'    { Invoke-RevertAction $source $source.actions[$action.Index] }
                        default     { Write-Log "unknown action '$($action.Kind)'" 'err'; $false }
                    }
                    $success = [bool]$ok
                    if (-not $ok) { $failed++; $Sync.Failed = $failed }
                    if ($record) { $record.status = if ($ok) { 'ok' } else { 'failed' } }
                }
            } catch {
                $failed++
                $Sync.Failed = $failed
                if ($record) { $record.status = 'failed'; $record.error = [string]$_.Exception.Message }
                Write-Log "$label : $($_.Exception.Message)" 'err'
            }

            if (-not $record) { continue }
            if ($detectPending -and $appSteps[-1] -eq ($index - 1)) {
                & $detect 'installedAfter'
                $detectPending = $false
            }
            try {
                if ($source -and ($success -or $Journal.Changed)) {
                    Set-RestoredFlags -Source $source -Index $action.Index -Complete $success
                } elseif ($source) {
                    Save-Operation $source
                }
                Save-Operation $operation
            } catch {
                Write-Log "could not update the history: $($_.Exception.Message)" 'warn'
            }
        }

        if ($detectPending) { & $detect 'installedAfter' }

        if ($index -lt $total) {
            if ($operation) { $operation.status = 'cancelled' }
            $Sync.Progress = [int](100 * $index / $total)
            $Sync.Status = "Cancelled ($index of $total processed)"
            Write-Log "--- $($Sync.Status), $failed failed ---" 'warn'
            return
        }
        if ($operation) { $operation.status = if ($failed) { 'failed' } else { 'done' } }
        $Sync.Progress = 100
        $Sync.Status   = if ($failed) { "Done ($failed failed)" } else { 'Done' }
        $Sync.Failed   = $failed
        if ($failed -gt 0) { Write-Log "--- finished, $failed of $total failed ---" 'warn' }
        else               { Write-Log "--- finished, all $total succeeded ---" 'ok' }
    } catch {
        $Sync.Failed++
        $Sync.Status = 'Worker failed'
        if ($operation) { $operation.status = 'failed' }
        Write-Log "Worker failed: $_" 'err'
    } finally {
        if ($operation) {
            foreach ($record in $operation.actions) {
                if ($record.status -eq 'pending') { $record.status = 'skipped' }
            }
            $operation.finished = [DateTime]::UtcNow.ToString('o')
            try { Save-Operation $operation }
            catch { Write-Log "could not save the history: $($_.Exception.Message)" 'warn' }
        }
        if ($held) { $mutex.ReleaseMutex() }
        if ($mutex) { $mutex.Dispose() }
        $Sync.Busy = $false
    }
}

function Start-ToolboxPlan {
    <#  -Plan runs catalog actions. -Restore @{ Id; Apps } restores a recorded
        operation instead; the worker builds that plan itself. #>
    param([object[]] $Plan, [string] $Title, [hashtable] $Restore)
    if (-not $Restore -and (-not $Plan -or $Plan.Count -eq 0)) { Write-Log 'Nothing selected.' 'warn'; return $false }
    if ($Sync.Busy) { Write-Log 'Already running.' 'warn'; return $false }

    $Sync.Busy = $true; $Sync.Cancel = $false; $Sync.Progress = 0
    $Sync.Total = @($Plan).Count; $Sync.Done = 0; $Sync.Failed = 0; $Sync.Error = ''

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync',     $Sync)
    $rs.SessionStateProxy.SetVariable('Toolbox',  $Toolbox)
    $rs.SessionStateProxy.SetVariable('Plan',     $Plan)
    $rs.SessionStateProxy.SetVariable('PlanTitle', $Title)
    $rs.SessionStateProxy.SetVariable('RestoreRequest', $Restore)
    $rs.SessionStateProxy.SetVariable('WingetOk', $WingetOk)

    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript((Get-WorkerPrelude) + "`n" + $WorkerBody.ToString())

    $Sync.Shell  = $ps
    $Sync.Handle = $ps.BeginInvoke()
    $true
}

function Stop-ToolboxPlan {
    $Sync.Cancel = $true
    Write-Log 'Cancel requested - finishing the current task first...' 'warn'
}
