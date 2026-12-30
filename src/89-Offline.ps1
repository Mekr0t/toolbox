# =============================================================================
#  Toolbox :: without a connection - banner, missing catalog, saving the copy
# =============================================================================
# $Ui.Online is what Windows says about the network ($null: not asked yet),
# $Toolbox.WebError why the server did not answer last time, $Toolbox.Offline
# that saved files are in use (32-Offline.ps1) and $Toolbox.NoCatalog why there
# is no catalog at all. Everything the window says comes from Get-ConnectionState.

$GuiElements += 'OfflineBox', 'OfflineIcon', 'OfflineText', 'BtnOfflineRetry', 'PageHead', 'NoCatalogBox', 'NoCatalogText',
    'BtnCatalogRetry', 'BtnCatalogLog'

$ConnectionSeconds = 5
# These need no catalog.
$PlainPages = 'history', 'backups', 'settings', 'run'

# --- what the connection is like ---------------------------------------------

function Test-NetworkThere {
    # Local, no request. A virtual adapter of a VM host counts as a network too.
    try { [Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() } catch { }
}

function Test-Online { $Ui.Online -ne $false }

function Get-ConnectionState {
    # -> 'ok', 'offline' (no network), 'server' (no answer) or 'mismatch'.
    if (-not (Test-Online)) { return 'offline' }
    $problem = if ($Ui.CheckResult) { [string]$Ui.CheckResult.Error }
    if (Test-CatalogMismatch $problem) { return 'mismatch' }
    if ($problem -or $Toolbox.WebError -or $Toolbox.NoCatalog) { return 'server' }
    'ok'
}

function Set-NetworkState {
    # The network came or went. Queries wait while it is away.
    param($Online)
    if ($null -eq $Online -or $Online -eq $Ui.Online) { return }
    $first = $null -eq $Ui.Online
    $Ui.Online = [bool]$Online
    if ($Online) {
        $Ui.VersionFailed = $null
        if ($Ui.UpdateFailed) { $Ui.UpdateFailed = $false; $Ui.QueryDue = $true }
        # The server is asked now. Names may not resolve yet, so more than once.
        if (-not $first) { $Ui.CheckTries = 3; Start-CatalogCheck }
    } else {
        $Ui.CheckTries = 0
        Stop-VersionQuery
        if ($Ui.Query) { Stop-UpdateQuery $Ui.Query; $Ui.Query = $null; $Ui.QueryDue = $true }
    }
    if ($Ui.PlanEnv -and $Ui.PlanEnv.Online -ne $Online) {
        $Ui.PlanEnv.Online = [bool]$Online
        $Ui.SourceResult = $null
        if ($Ui.Page -eq 'plan') { Update-PlanCheck }
        Update-PlanBar
    }
    # The rows say why updates are not known.
    Update-AppList
}

function Step-Connection {
    # Called by the heartbeat. Looks at the network every few seconds; the state
    # is compared every time, because a run may learn that the server is gone.
    $now = [DateTime]::UtcNow
    if (-not $Ui.NetAt -or ($now - $Ui.NetAt).TotalSeconds -ge $ConnectionSeconds) {
        $Ui.NetAt = $now
        Set-NetworkState (Test-NetworkThere)
        if ($Ui.CheckTries -and -not $Ui.Check -and (Get-ConnectionState) -eq 'server') { $Ui.CheckTries--; Start-CatalogCheck }
    }
    if ((Get-ConnectionState) -eq $Ui.Connection) { return }
    Update-CatalogStatus
    if ($Ui.OfflineBox.Visibility -eq 'Visible') { Send-LiveText $Ui.OfflineText }
}

function Request-Connection {
    # "Try again"
    $Ui.NetAt = $null
    Step-Connection
    Start-CatalogCheck
}

function Complete-CatalogCheck {
    # The server was asked. -Found.Error is '' when it sent the right catalog.
    param([hashtable] $Found)
    $problem = [string]$Found.Error
    $Ui.CheckResult = @{ Error = '' }
    if ($problem) {
        # No answer: the next file comes from the copy without waiting for the server.
        if ($Toolbox.BaseUrl -match '^https?://' -and -not (Test-CatalogMismatch $problem)) { $Toolbox.WebError = $problem }
        else { $Ui.CheckResult.Error = $problem }
        if (Test-Online) { Add-LogLine $(if (Test-CatalogMismatch $problem) { 'err' } else { 'dim' }) "Catalog check: $problem" }
    } else {
        $Ui.CheckTries = 0
        if (-not $Ui.CopyDone) { $Ui.CopyDue = $true }
        if ($Toolbox.NoCatalog -and $Found.Catalog) { Open-Catalog $Found.Catalog }
    }
    Update-CatalogStatus
}

# --- without a catalog -------------------------------------------------------

function Set-NoCatalog {
    # The window opens with an empty catalog; nothing has to ask whether there is one.
    param($ErrorRecord)
    $Toolbox.NoCatalog = [string]$ErrorRecord.Exception.GetBaseException().Message
    $Toolbox.Manifest = @{ apps = @(); tweaks = @(); scripts = @(); presets = @() }
    Write-Host "The catalog could not be loaded: $($Toolbox.NoCatalog)" -ForegroundColor Yellow
}

function Open-Catalog {
    # It is there after all: the lists, the language and the start page follow.
    param([hashtable] $Catalog)
    $waiting = $Ui.NoCatalogBox.Visibility -eq 'Visible'
    $Toolbox.Manifest = $Catalog
    $Toolbox.NoCatalog = $null
    $Ui.Icons = @{}
    Build-CatalogPanels
    $Ui.CategoryBox.Items.Clear()   # filled again from the new apps
    Set-WindowLanguage $Settings['language']
    if ($waiting) { Show-Page $Settings['start'] }
    $Ui.NeedsIcons = $Ui.NeedsScan = $Ui.QueryDue = $Ui.TweaksDue = $true
    Add-LogLine 'ok' "The catalog was loaded from $($Toolbox.BaseUrl)"
}

# --- banner and page ---------------------------------------------------------

function Get-BannerTexts {
    # -> what is wrong, what it means
    param([string] $State)
    $server = Get-CatalogHost
    $lead = switch ($State) {
        'offline'  { Get-Text 'You are offline.' }
        'mismatch' { Get-Text 'The catalog on the server does not match this Toolbox build.' }
        default    { Get-Text '{0} does not respond.' $server }
    }
    $date = if ($Toolbox.Offline) { Get-DayText $Toolbox.Offline.Date }
    $rest = if ($Toolbox.NoCatalog) { Get-Text 'The catalog could not be loaded. History and Backups work without it.' }
            elseif ($State -eq 'mismatch') { Get-Text 'It was not used. If it repeats, the server is damaged or was tampered with.' }
            elseif ($State -eq 'offline') {
                if ($date) { Get-Text 'The catalog is a saved copy from {0}. Tweaks work, installs wait for a connection.' $date }
                else { Get-Text 'Tweaks work, installs wait for a connection.' }
            } elseif ($date) { Get-Text 'The catalog is a saved copy from {0}, you can go on working with it.' $date }
            else { Get-Text 'The catalog is loaded already, you can go on working with it.' }
    $lead
    $rest
}

function Get-NoCatalogText {
    param([string] $State)
    $server = Get-CatalogHost
    switch ($State) {
        'offline'  { Get-Text 'You are offline and this PC has no saved copy. History and Backups work without the catalog.' }
        'mismatch' { Get-Text 'The catalog from {0} does not match this Toolbox build, so it was not used. Start Toolbox again. If it repeats, the server is damaged or was tampered with.' $server }
        default    { Get-Text '{0} does not respond and this PC has no saved copy. History and Backups work without the catalog.' $server }
    }
}

function Update-OfflineViews {
    # The banner, the page instead of the lists, and the sidebar.
    if (-not $Ui.OfflineBox) { return }
    $state = Get-ConnectionState
    $missing = [bool]$Toolbox.NoCatalog
    $empty = $missing -and (Get-CurrentPage) -notin $PlainPages
    $Ui.NoCatalogBox.Visibility = if ($empty) { 'Visible' } else { 'Collapsed' }
    foreach ($name in 'Tabs', 'PageHead') { $Ui[$name].Visibility = if ($empty) { 'Collapsed' } else { 'Visible' } }
    if ($empty) { $Ui.SearchArea.Visibility = 'Collapsed'; $Ui.NoCatalogText.Text = Get-NoCatalogText $state }
    Update-BarShown
    foreach ($page in $NavPages) {
        $button = $Ui[(Get-NavName $page)]
        $button.IsEnabled = -not $missing -or $page -in $PlainPages -or $page -eq 'home'   # where the empty page is
        $button.Opacity = if ($button.IsEnabled) { 1 } else { 0.45 }
    }
    foreach ($name in 'BtnOfflineRetry', 'BtnCatalogRetry') { $Ui[$name].IsEnabled = -not $Ui.Check }

    $banner = -not $empty -and $state -ne 'ok'
    $Ui.OfflineBox.Visibility = if ($banner) { 'Visible' } else { 'Collapsed' }
    if (-not $banner) { return }
    Set-Glyph $Ui.OfflineIcon $(if ($state -eq 'offline') { 'wifi-off' } elseif ($state -eq 'mismatch') { 'warning' } else { 'cloud-off' }) 'Amber'
    $lead, $rest = Get-BannerTexts $state
    $bold = New-Object Windows.Documents.Run($lead)
    $bold.FontWeight = 'SemiBold'
    $Ui.OfflineText.Inlines.Clear()
    $Ui.OfflineText.Inlines.Add($bold)
    $Ui.OfflineText.Inlines.Add((New-Object Windows.Documents.Run(" $rest")))
    [Windows.Automation.AutomationProperties]::SetName($Ui.OfflineText, "$lead $rest")
}

# --- saving the copy ---------------------------------------------------------

$OfflineCopyFunctions = 'Get-OfflinePath', 'Get-OfflineText', 'Protect-OfflineFolder', 'Save-OfflineCopy', 'Read-WebBytes', 'Get-RemoteText', 'Remove-Bom',
    'Get-TextHash', 'Assert-ContentHash', 'Write-AtomicFile', 'New-ToolboxAcl', 'Test-ToolboxAcl', 'Test-FolderProtected',
    'Set-FolderAcl', 'Reset-FileAcl', 'Assert-NotReparsePoint', 'Get-ToolboxMutexName', 'Enter-ToolboxMutex'

function Test-CopyWanted {
    # Only a built script from a web server; a folder base is a copy already. A
    # dry run writes nothing, and has not locked the data folder.
    [bool]($Toolbox.SelfHash -and $Toolbox.ContentBase -match '^https?://' -and -not $Toolbox.DryRun)
}

function Start-OfflineCopy {
    $prelude = ($OfflineCopyFunctions | ForEach-Object { "function $_ {`n$((Get-Command $_ -CommandType Function).Definition)`n}" }) -join "`n"
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Toolbox)`n`$ErrorActionPreference = 'Stop'`n`$ProgressPreference = 'SilentlyContinue'`n$prelude`nSave-OfflineCopy").
        AddArgument($Toolbox)
    $Ui.Copy = @{ Shell = $shell; Handle = $shell.BeginInvoke() }
}

function Step-OfflineCopy {
    # Called by the heartbeat. Never waits. A failure is no error for the user:
    # the next good connection check, or the next start, tries again.
    if ($Ui.Copy) {
        if (-not $Ui.Copy.Handle.IsCompleted) { return }
        try {
            $wrote = @($Ui.Copy.Shell.EndInvoke($Ui.Copy.Handle)) | Select-Object -Last 1
            $Ui.CopyDone = $true
            if ($wrote) { Add-LogLine 'dim' "Saved a copy of Toolbox $($Toolbox.Version) for use without internet." }
        } catch { Add-LogLine 'dim' "No copy for use without internet was saved: $($_.Exception.GetBaseException().Message)" }
        $Ui.Copy.Shell.Dispose()
        $Ui.Copy = $null
        return
    }
    if (-not $Ui.CopyDue -or (Get-ConnectionState) -ne 'ok') { return }
    $Ui.CopyDue = $false
    if (Test-CopyWanted) { Start-OfflineCopy }
}

function Stop-OfflineCopy {
    if (-not $Ui.Copy) { return }
    [void]$Ui.Copy.Shell.BeginStop($null, $null)
    $Ui.Copy = $null
}

function Register-OfflineEvents {
    foreach ($name in 'BtnOfflineRetry', 'BtnCatalogRetry') { $Ui[$name].Add_Click({ Request-Connection }) }
    $Ui.BtnCatalogLog.Add_Click({ Set-LogPanel ($Ui.LogPanel.Visibility -ne 'Visible') })
}
