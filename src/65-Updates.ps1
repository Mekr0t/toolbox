# =============================================================================
#  Toolbox :: background update query (window only)
# =============================================================================
# 'winget upgrade' takes several seconds, so it runs in a runspace of its own.
# It is stopped before a plan starts and when the window closes. Stopping never
# waits, because the caller is the UI thread: the worker of a plan waits for the
# old winget instead, and the window's timer disposes what has ended.

function Start-UpdateQuery {
    # -Path and -Arguments exist so tests can stand in for winget.
    param([string] $Path, [string] $Arguments)
    $state = [hashtable]::Synchronized(@{ Stop = $false; Process = $null; Text = $null; Error = '' })
    $prelude = ('Get-WingetPath', 'Invoke-UpgradeList' | ForEach-Object {
        "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}"
    }) -join "`n"
    $body = @'
try { $State.Text = Invoke-UpgradeList -State $State -Path $Path -Arguments $Arguments }
catch { $State.Error = [string]$_.Exception.GetBaseException().Message }
'@
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$State, `$Path, `$Arguments)`n`$ErrorActionPreference = 'Stop'`n$prelude`n$body").
        AddArgument($state).AddArgument($Path).AddArgument($Arguments)
    @{ State = $state; Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Stop-UpdateQuery {
    # Not Shell.Stop: between starting winget and recording its process that
    # would orphan it. The query sees Stop within 100 ms and ends winget itself.
    param([hashtable] $Query)
    if (-not $Query) { return }
    $Query.State.Stop = $true
    $process = $Query.State.Process
    if ($process) { try { $process.Kill() } catch { } }   # already gone
    $Sync.StoppedQueries = @($Sync.StoppedQueries) + $Query
}

function Test-QueryGone {
    # True once the query has no winget and can no longer start one.
    param([hashtable] $Query)
    $ended = $Query.Handle.IsCompleted   # read first: after it Process is final
    $process = $Query.State.Process
    if ($process) { return [bool]$process.HasExited }
    $ended
}

function Clear-StoppedQueries {
    $Sync.StoppedQueries = @(foreach ($query in $Sync.StoppedQueries) {
        if ($query.Handle.IsCompleted -and (Test-QueryGone $query)) { $query.Shell.Dispose() } else { $query }
    })
}

function Wait-StoppedQueries {
    # For the worker. -> $false when cancelled, or when winget does not go away.
    param([int] $TimeoutSec = 30)
    $queries = @($Sync.StoppedQueries | Where-Object { $_ })
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while (@($queries | Where-Object { -not (Test-QueryGone $_) }).Count) {
        if ($Sync.Cancel -or $watch.Elapsed.TotalSeconds -gt $TimeoutSec) { return $false }
        $Sync.Status = 'Waiting for the update check to stop'
        Start-Sleep -Milliseconds 100
    }
    $true
}

function Close-UpdateQueries {
    # After the window is gone, so a query that was just starting winget can
    # still end it before this process exits.
    foreach ($query in $Sync.StoppedQueries) { [void]$query.Handle.AsyncWaitHandle.WaitOne(3000) }
    Clear-StoppedQueries
}
