# =============================================================================
#  Toolbox :: background worker
# =============================================================================
# All installing happens in a separate STA runspace so the window keeps
# repainting. The worker touches no WPF object -- it writes to $Sync only.

$WorkerFunctions = @(
    'Write-Log', 'Set-Status', 'Test-Cmd', 'Get-RemoteText', 'Invoke-Cli', 'Invoke-CheckedCli',
    'ConvertTo-Hashtable', 'Get-ItemProp', 'Remove-Bom', 'Get-TextHash', 'Assert-ContentHash',
    'Get-WingetPath', 'Initialize-Winget', 'Install-ViaWinget', 'Uninstall-ViaWinget',
    'Register-RestartCode', 'Start-InstallerGuard', 'Stop-InstallerGuard', 'Update-ViaWinget', 'Update-CatalogApp', 'Get-AppWingetId',
    'Get-RequiredIds', 'Expand-Requirements', 'Test-ActionRetryable', 'Get-RetryActions', 'Get-RetryPlan', 'Get-OperationStatus',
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
    'Get-EntryVerdict', 'Get-BackupVerdict', 'Test-OtherUserAction', 'Assert-RevertRecord',
    'Invoke-RevertAction', 'Set-RestoredFlags', 'Test-QueryGone', 'Wait-StoppedQueries'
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
    $guard = $null
    $operation = $null
    try {
        if (-not (Wait-StoppedQueries)) {
            if ($Sync.Cancel) {
                $Sync.Status = 'Cancelled'
                Write-Log 'Cancelled by user. Nothing was changed.' 'warn'
                return
            }
            $Sync.Failed = 1
            $Sync.Status = 'The update check did not stop'
            $Sync.Error = $Sync.Status
            Write-Log 'The winget of the update check is still running. Nothing was changed. Try again in a moment.' 'err'
            return
        }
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
        $sourceId = $null
        $kind = 'run'
        $title = $PlanTitle
        foreach ($request in $RetryRequest, $RestoreRequest) {
            if (-not $request -or [IO.File]::Exists((Get-OperationPath $request.Id))) { continue }
            $Sync.Failed = 1
            $Sync.Status = 'This history entry was deleted'
            $Sync.Error = $Sync.Status
            Write-Log "$($request.Id) is no longer in the history. Nothing was changed." 'err'
            return
        }
        if ($RetryRequest) {
            $retried = Read-Operation $RetryRequest.Id
            $Plan = @(Get-RetryPlan -Operation $retried -Catalog $Toolbox.Manifest)
            $sourceId = $retried.id
            $title = "Retry: $($retried.title)"
        }
        if ($RestoreRequest) {
            # Read under the mutex, so the plan cannot be stale.
            $source = Read-Operation $RestoreRequest.Id
            # Only the key counts: a selection that came out empty is not "everything".
            $part = @{}
            if ($RestoreRequest.ContainsKey('Only')) { $part.Only = @($RestoreRequest.Only) }
            $restorePlan = Get-RestorePlan $source ([bool]$RestoreRequest.Apps) @part
            foreach ($note in $restorePlan.Notes) { Write-Log $note.Text $note.Level }
            $Plan = @($restorePlan.Steps)
            $kind = 'restore'
            $sourceId = $source.id
            $title = "Restore: $($source.title)"
        }

        $total = @($Plan).Count
        $Sync.Total = $total
        if ($source -and -not $total) {
            $Sync.Progress = 100
            if (-not $part.Count -and -not $RestoreRequest.Apps -and (Get-RestorePlan $source $true).Steps.Count) {
                $Sync.Status = 'Only apps are left to restore'
                Write-Log "Only apps are left to restore, and they were not included. TOOLBOX_RESTORE_APPS='1' includes them." 'warn'
                return
            }
            $Sync.Status = 'Nothing left to restore'
            Write-Log 'Nothing left to restore.' 'ok'
            return
        }
        if ($RetryRequest -and -not $total) {
            $Sync.Progress = 100
            $Sync.Status = 'Nothing to retry'
            Write-Log 'Nothing to retry.' 'ok'
            return
        }
        # One detection pass before anything changes, for everything the run may
        # ask about: its apps, what they need and what needs them.
        $appKinds = 'install', 'uninstall', 'update'
        $catalog = @(if ($Toolbox.Manifest) { $Toolbox.Manifest.apps })
        $found = @{}     # app id -> $true / $false / $null (cannot be told)
        $versions = @{}
        $lookup = [ordered]@{}
        foreach ($step in @($Plan)) {
            if ($step.Kind -notin $appKinds -or -not $step.Item.id) { continue }
            $lookup[[string]$step.Item.id] = $step.Item
            if ($source) { continue }
            $related = @()
            if ($step.Kind -eq 'install') { $related = @(Get-RequiredIds -Id $step.Item.id -Apps $catalog) }
            if ($step.Kind -eq 'uninstall') {
                $related = @($catalog | Where-Object { @($_.requires) -contains $step.Item.id } | ForEach-Object { $_.id })
            }
            foreach ($app in $catalog) {
                if ($related -contains $app.id -and -not $lookup.Contains([string]$app.id)) { $lookup[[string]$app.id] = $app }
            }
        }
        $detect = {
            param([object[]] $Apps, [hashtable] $State, [hashtable] $Version)
            if (-not $Apps.Count) { return }
            try {
                $states = Get-DetectedState -Apps $Apps -Versions $Version
                for ($n = 0; $n -lt $Apps.Count; $n++) { $State[[string]$Apps[$n].id] = $states[$n] }
            } catch {
                Write-Log "Installed-app detection failed: $($_.Exception.Message)" 'warn'
            }
        }
        & $detect @($lookup.Values) $found $versions

        if (-not $source) {
            $expanded = Expand-Requirements -Plan $Plan -Apps $catalog `
                -Installed @($found.Keys | Where-Object { $found[$_] -eq $true })
            foreach ($note in $expanded.Notes) { Write-Log $note 'info' }
            $Plan = @($expanded.Plan)
            $total = $Plan.Count
            $Sync.Total = $total
        }

        # The script of the plan goes first. The console keeps its own order.
        $isPoint = { $_.Kind -eq 'script' -and $_.Item.id -eq 'restore-point' }
        if ($Toolbox.Mode -notin 'headless', 'retry') {
            $Plan = @(@($Plan | Where-Object $isPoint) + @($Plan | Where-Object { -not (& $isPoint) }))
        }

        $pointMade = $false
        if ($RestorePoint -and -not $source -and -not $RetryRequest) {
            if ($Toolbox.DryRun) {
                Write-Log '[dry run] would create a restore point' 'warn'
            } else {
                if (-not $Sync.Cancel) {
                    $Sync.Status = 'Creating a restore point'
                    try {
                        $script = @(if ($Toolbox.Manifest) { $Toolbox.Manifest.scripts }) |
                            Where-Object { $_.id -eq 'restore-point' } | Select-Object -First 1
                        if (-not $script) { throw 'the catalog has no restore-point script' }
                        [void](Invoke-CatalogScript $script)
                        $pointMade = $true
                        $Sync.RestorePoint = 'created'
                    } catch {
                        # No history entry: nothing was changed, and the window asks what now.
                        $Sync.RestorePoint = 'failed'
                        $Sync.RestorePointError = ([string]$_.Exception.Message -replace '\s*[\r\n]+\s*', ' ').Trim()
                        $Sync.Failed = 1
                        $Sync.Status = 'The restore point could not be created'
                        Write-Log "The restore point could not be created: $($Sync.RestorePointError). Nothing was changed." 'err'
                        return
                    }
                }
                if ($Sync.Cancel) {
                    $Sync.Status = 'Cancelled'
                    Write-Log 'Cancelled by user. Nothing was changed.' 'warn'
                    return
                }
            }
        }

        if (-not $title) { $title = Get-PlanTitle $Plan }
        if (-not $Toolbox.DryRun) {
            $operation = New-Operation -Kind $kind -Title $title -SourceId $sourceId -Plan $Plan
            if ($pointMade) { $operation.restorePoint = $true }
            for ($i = 0; $i -lt $total; $i++) {
                if (@($Plan)[$i].Kind -notin $appKinds) { continue }
                $id = [string]@($Plan)[$i].Item.id
                $operation.actions[$i].installedBefore = $found[$id]
                if (@($Plan)[$i].Kind -eq 'update') { $operation.actions[$i].versionBefore = [string]$versions[$id] }
            }
        }

        $appSteps = @(for ($i = 0; $i -lt $total; $i++) {
            if (@($Plan)[$i].Kind -in $appKinds) { $i }
        })
        $detectPending = [bool]($operation -and $appSteps.Count)
        $detectAfter = {
            $after = @{}
            $afterVersions = @{}
            $apps = @($appSteps | ForEach-Object { @($Plan)[$_].Item })
            & $detect $apps $after $afterVersions
            foreach ($i in $appSteps) {
                $id = [string]@($Plan)[$i].Item.id
                $operation.actions[$i].installedAfter = $after[$id]
                if (@($Plan)[$i].Kind -eq 'update') { $operation.actions[$i].versionAfter = [string]$afterVersions[$id] }
            }
        }

        $done = @{}        # app ids this run installed
        $gone = @{}        # app ids this run removed
        $broken = @{}      # app ids this run failed to install -> name
        $restart = New-Object Collections.ArrayList
        $index = 0
        $failed = 0
        Write-Log "--- starting $total task(s) ---" 'step'
        # Scripts too: one of them updates every app.
        if (-not $Toolbox.DryRun -and @($Plan | Where-Object { $_.Kind -in $appKinds -or $_.Kind -eq 'script' }).Count) {
            $guard = Start-InstallerGuard
        }

        foreach ($action in $Plan) {
            if ($Sync.Cancel) { Write-Log 'Cancelled by user.' 'warn'; break }
            $index++
            $Sync.Started  = $true
            $Sync.Done     = $index
            $Sync.Progress = [int]((($index - 1) / [Math]::Max($total, 1)) * 100)
            $label = if ($action.Item -is [hashtable]) { $action.Item['name'] } else { '' }
            $Sync.Status = "[$index/$total] $label"

            $appId = if ($action.Kind -in $appKinds) { [string]$action.Item.id }
            $present = $null
            if ($action.Kind -eq 'install' -and -not $source -and $appId -and
                ($done[$appId] -or (-not $Toolbox.Reinstall -and -not $action.Reinstall -and $found[$appId] -eq $true))) {
                $version = [string]$versions[$appId]
                $present = "$label is already installed$(if ($version) { " ($version)" }), skipped"
            }

            if ($Toolbox.DryRun) {
                $verb = if ($action.Kind -eq 'revert') { 'restore' } else { $action.Kind }
                if ($present) { Write-Log "[dry run] $present" 'warn' }
                elseif ($action.Missing) { Write-Log "[dry run] $label is no longer in the catalog" 'warn' }
                else { Write-Log ('[dry run] would {0}: {1}' -f $verb, $label) 'warn' }
                continue
            }

            $record = if ($operation) { $operation.actions[$index - 1] }
            $Journal = if ($operation) { @{ Op = $operation; Action = $record; Changed = 0; BackupId = $null } }
            $success = $false
            $Sync.Reboot = $false
            try {
                if ($record) {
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
                    $record.reason = 'unchanged'
                } elseif ($pointMade -and $action.Kind -eq 'script' -and $action.Item.id -eq 'restore-point') {
                    Write-Log "$label : already created" 'ok'
                    $success = $true
                    if ($record) { $record.status = 'ok' }
                } elseif ($present) {
                    Write-Log $present 'ok'
                    $success = $true
                    if ($record) { $record.status = 'skipped'; $record.reason = 'installed' }
                } else {
                    if ($action.Missing) { throw 'it is no longer in the catalog' }
                    if ($action.Kind -eq 'install' -and -not $source) {
                        $need = @($action.Item.requires | Where-Object { $_ -and $broken.ContainsKey($_) })
                        if ($need) { throw "needs $($broken[$need[0]]), which failed" }
                    }
                    if ($action.Kind -eq 'uninstall' -and $appId) {
                        $users = @($catalog | Where-Object {
                            @($_.requires) -contains $appId -and $found[[string]$_.id] -eq $true -and -not $gone[[string]$_.id] })
                        foreach ($user in $users) { Write-Log "$($user.name) is installed and needs $label" 'warn' }
                    }
                    $ok = switch ($action.Kind) {
                        # Still here, so a reinstall was asked for.
                        'install'   { Install-CatalogApp    $action.Item (-not $source -and $appId -and $found[$appId] -eq $true) }
                        'uninstall' { Uninstall-CatalogApp  $action.Item }
                        'update'    { Update-CatalogApp     $action.Item }
                        'tweak'     { Set-CatalogTweak      $action.Item }
                        'untweak'   { Undo-CatalogTweak     $action.Item }
                        'script'    { Invoke-CatalogScript  $action.Item }
                        'revert'    { Invoke-RevertAction $source $source.actions[$action.Index] }
                        default     { Write-Log "unknown action '$($action.Kind)'" 'err'; $false }
                    }
                    $success = [bool]$ok
                    if (-not $ok) { $failed++; $Sync.Failed = $failed }
                    if ($appId -and $action.Kind -eq 'install') {
                        if ($ok) { $done[$appId] = $true } else { $broken[$appId] = $label }
                    }
                    if ($appId -and $action.Kind -eq 'uninstall' -and $ok) { $gone[$appId] = $true }
                    if ($record) { $record.status = if ($ok) { 'ok' } else { 'failed' } }
                }
            } catch {
                $failed++
                $Sync.Failed = $failed
                if ($record) { $record.status = 'failed'; $record.error = [string]$_.Exception.Message }
                if ($appId -and $action.Kind -eq 'install') { $broken[$appId] = $label }
                Write-Log "$label : $($_.Exception.Message)" 'err'
            }
            if ($Sync.Reboot) {
                if ($restart -notcontains $label) { [void]$restart.Add($label) }
                if ($record) { $record.reboot = $true }
            }

            if (-not $record) { continue }
            if ($detectPending -and $appSteps[-1] -eq ($index - 1)) {
                & $detectAfter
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

        if ($detectPending) { & $detectAfter }
        if ($restart.Count) {
            $Sync.Restart = @($restart)
            Write-Log "Restart needed to finish: $($restart -join ', ')" 'warn'
        }
        $note = if ($restart.Count) { " - restart needed: $($restart -join ', ')" }

        if ($index -lt $total) {
            if ($operation) { $operation.status = 'cancelled' }
            $Sync.Progress = [int](100 * $index / $total)
            $Sync.Status = "Cancelled ($index of $total processed)$note"
            Write-Log "--- Cancelled ($index of $total processed), $failed failed ---" 'warn'
            return
        }
        if ($operation) { $operation.status = if ($failed) { 'failed' } else { 'done' } }
        $Sync.Progress = 100
        $Sync.Status   = $(if ($failed) { "Done ($failed failed)" } else { 'Done' }) + $note
        $Sync.Failed   = $failed
        if ($failed -gt 0) { Write-Log "--- finished, $failed of $total failed ---" 'warn' }
        else               { Write-Log "--- finished, all $total succeeded ---" 'ok' }
    } catch {
        $Sync.Failed++
        $Sync.Status = 'Worker failed'
        if ($operation) { $operation.status = 'failed' }
        Write-Log "Worker failed: $_" 'err'
    } finally {
        Stop-InstallerGuard $guard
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
    <#  -Plan runs catalog actions. -Restore @{ Id; Apps; Only } restores a
        recorded operation instead, or with Only (action indexes) just those of
        its actions, and -Retry @{ Id } repeats what failed in one; the worker
        builds those plans itself. -RestorePoint creates one before a -Plan
        changes anything. #>
    param([object[]] $Plan, [string] $Title, [hashtable] $Restore, [hashtable] $Retry, [bool] $RestorePoint)
    if (-not $Restore -and -not $Retry -and (-not $Plan -or $Plan.Count -eq 0)) { Write-Log 'Nothing selected.' 'warn'; return $false }
    if ($Sync.Busy) { Write-Log 'Already running.' 'warn'; return $false }

    $Sync.Busy = $true; $Sync.Cancel = $false; $Sync.Progress = 0
    $Sync.Total = @($Plan).Count; $Sync.Done = 0; $Sync.Failed = 0; $Sync.Error = ''
    $Sync.Reboot = $false; $Sync.Restart = @()
    $Sync.Started = $false; $Sync.RestorePoint = ''; $Sync.RestorePointError = ''

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.ThreadOptions  = 'ReuseThread'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('Sync',     $Sync)
    $rs.SessionStateProxy.SetVariable('Toolbox',  $Toolbox)
    $rs.SessionStateProxy.SetVariable('Plan',     $Plan)
    $rs.SessionStateProxy.SetVariable('PlanTitle', $Title)
    $rs.SessionStateProxy.SetVariable('RestoreRequest', $Restore)
    $rs.SessionStateProxy.SetVariable('RetryRequest', $Retry)
    $rs.SessionStateProxy.SetVariable('RestorePoint', $RestorePoint)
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
