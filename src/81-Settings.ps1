# =============================================================================
#  Toolbox :: settings of installs, history and the log
# =============================================================================
# What of the settings page reaches further than the window: options for the
# worker, the change plan, and the deleting of old history. The page itself and
# the other settings are in 81-Frame.ps1. The console uses none of these.

$GuiElements += 'SetManager', 'SetNeeds', 'SetSkip', 'SetRetries', 'SetKeep', 'SetDiagnostic', 'BtnOpenBackups'

# Switch -> setting.
$RunSwitches = [ordered]@{ SetNeeds = 'addNeeds'; SetSkip = 'skipInstalled'; SetDiagnostic = 'diagnostic' }

function Get-RunOptions {
    # For Start-ToolboxPlan.
    @{ Manager = $Settings['manager']; AddNeeds = $Settings['addNeeds']; Retries = $Settings['retries']; Wait = 10; Detail = $Settings['diagnostic'] }
}

function Test-ReinstallLists { $Settings['skipInstalled'] -eq $false }

function Sync-RunSettings {
    Select-ComboTag $Ui.SetManager $Settings['manager']
    Select-ComboTag $Ui.SetRetries $Settings['retries']
    Select-ComboTag $Ui.SetKeep $Settings['keepHistory']
    foreach ($name in $RunSwitches.Keys) { $Ui[$name].IsChecked = $Settings[$RunSwitches[$name]] }
}

function Set-RunSwitch {
    param([string] $Name)
    $on = [bool]$Ui[$Name].IsChecked
    [void](Set-Setting $RunSwitches[$Name] $on)
    if ($Name -eq 'SetNeeds' -and $on -and $Ui.Plan -and -not $Ui.Running) {
        # What the plan lacks joins it now. What it has stays, it is there to be seen.
        $list = [Collections.ArrayList]@($Ui.Plan)
        Add-PlanNeeds -List $list -From @($list) -Apps $Toolbox.Manifest.apps
        if ($list.Count -gt $Ui.Plan.Count) { Set-GuiPlan -Plan @($list) }
    }
    Update-Detail
}

# --- how long the history is kept --------------------------------------------

function Get-KeepText {
    param([string] $Keep)
    switch ($Keep) { '365' { Get-Text '1 year' } '90' { Get-Text '90 days' } default { Get-Text 'Forever' } }
}

function Set-KeepChoice {
    # Longer is saved at once. Shorter deletes something, so it is asked about
    # first, and until then the box shows what is still true.
    $new = [string]$Ui.SetKeep.SelectedItem.Tag
    $days = { param($Keep) if ($Keep -eq 'all') { [int]::MaxValue } else { [int]$Keep } }
    if ((& $days $new) -ge (& $days $Settings['keepHistory'])) { [void](Set-Setting 'keepHistory' $new); return }
    Sync-SettingControls
    $Ui.PlanAsk = @{ Kind = 'keep'; Keep = $new; From = $Ui.SetKeep }
    Update-PlanAsk
    $Ui.AskBox.UpdateLayout()
    [void]$Ui.BtnAskKeep.Focus()
}

function Set-KeepAsk {
    param([hashtable] $Ask)
    $Ui.PlanAskText.Text = Get-Text 'Records older than {0} will be deleted for good, now and later on. They can then no longer be undone or retried from here. Those with tweaks that can still be restored always stay.' (Get-KeepText $Ask.Keep)
    $Ui.BtnAskKeep.Content = Get-Text 'Cancel'
    $Ui.BtnAskDrop.Content = Get-Text 'Delete old records'
}

function Complete-KeepAsk {
    # The question was answered with yes.
    param([hashtable] $Ask)
    $Ui.PlanAsk = $null
    Update-PlanAsk
    [void](Set-Setting 'keepHistory' $Ask.Keep)
    Sync-SettingControls
    $Ui.KeepDue = $true
    [void]$Ui.SetKeep.Focus()
}

function Start-HistoryKeep {
    $state = [hashtable]::Synchronized(@{ Stop = $false; Process = $null; Kind = 'keep' })
    $prelude = ($KeepQueryFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Toolbox, `$Days, `$State)`n`$ErrorActionPreference = 'Stop'`n$prelude`nRemove-OldHistory `$Days `$State").
        AddArgument($Toolbox).AddArgument([int]$Settings['keepHistory']).AddArgument($state)
    $Ui.KeepQuery = @{ State = $state; Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Stop-HistoryKeep {
    # A run waits until it has let go of the lock, as it does for the other queries.
    if (-not $Ui.KeepQuery) { return }
    Stop-UpdateQuery $Ui.KeepQuery
    $Ui.KeepQuery = $null
    $Ui.KeepDue = $true
}

function Step-HistoryKeep {
    # Called by the heartbeat: once after the start and after every run. Never waits.
    if ($Ui.KeepQuery) {
        if (-not $Ui.KeepQuery.Handle.IsCompleted) { return }
        $found = try { @($Ui.KeepQuery.Shell.EndInvoke($Ui.KeepQuery.Handle)) | Select-Object -Last 1 }
                 catch { @{ Removed = 0; Error = [string]$_.Exception.GetBaseException().Message } }
        $Ui.KeepQuery.Shell.Dispose()
        $Ui.KeepQuery = $null
        if ($found.Removed) {
            Add-LogLine 'info' "History: $($found.Removed) record(s) older than $($Settings['keepHistory']) days deleted."
            $Ui.RecordsDue = $true   # an open page lists them no more
        }
        # The next start or run tries again.
        if ($found.Error) { Add-LogLine 'dim' "History: old records were not deleted: $($found.Error)" }
        return
    }
    if (-not $Ui.KeepDue -or $Ui.Running -or $Ui.RecordQuery -or $Sync.StoppedQueries) { return }
    $Ui.KeepDue = $false
    if ($Settings['keepHistory'] -ne 'all' -and -not $Toolbox.DryRun) { Start-HistoryKeep }
}

# --- events ------------------------------------------------------------------

function Register-RunSettingEvents {
    $Ui.SetManager.Add_SelectionChanged({
        if ($Ui.Applying -or -not $Ui.SetManager.SelectedItem) { return }
        [void](Set-Setting 'manager' ([string]$Ui.SetManager.SelectedItem.Tag))
        Update-Detail   # it lists the sources in this order
    })
    $Ui.SetRetries.Add_SelectionChanged({
        if (-not $Ui.Applying -and $Ui.SetRetries.SelectedItem) { [void](Set-Setting 'retries' ([int]$Ui.SetRetries.SelectedItem.Tag)) }
    })
    $Ui.SetKeep.Add_SelectionChanged({ if (-not $Ui.Applying -and $Ui.SetKeep.SelectedItem) { Set-KeepChoice } })
    foreach ($name in $RunSwitches.Keys) {
        $Ui[$name].Add_Checked({   param($box) if (-not $Ui.Applying) { Set-RunSwitch $box.Name } })
        $Ui[$name].Add_Unchecked({ param($box) if (-not $Ui.Applying) { Set-RunSwitch $box.Name } })
    }
    $Ui.BtnOpenBackups.Add_Click({ Show-Page 'backups' })
}
