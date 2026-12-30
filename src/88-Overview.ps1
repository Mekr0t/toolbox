# =============================================================================
#  Toolbox :: Overview page - numbers, what needs attention, this PC, last runs
# =============================================================================
# It asks for nothing that another page reads: apps, updates, tweak states,
# records, restore points and saved files come from the queries of those pages.
# Only the hardware is its own ($Ui.Pc: Drives, Processor, Graphics, Memory; a
# name that is missing was not read yet, an empty value could not be read).
#
# Whatever may change what it says sets $Ui.HomeDue; the heartbeat then calls
# Update-Overview once. Each part is a list of rows, and its elements are made
# again only when a row is different, so the keyboard stays where it is.

$GuiElements += 'NavHome', 'NavHomeText', 'BtnHomeRefresh', 'HomeScroll', 'HomePanel', 'HomeSetupBox', 'HomeCards', 'HomeLoadBox',
    'HomeLoads', 'HomeNumbersBox', 'HomeNumbers', 'HomeQuick', 'HomeGrid', 'HomeAttentionBox', 'HomeAttention', 'HomePcBox', 'HomePc',
    'HomeRecentBox', 'HomeRecent', 'BtnHomeHistory'

$FreshApps = 5        # a PC without history and with fewer catalog apps than this is a fresh one
$PointDays = 30       # a restore point older than this is worth a word
$LowSpace = 10GB      # on the system drive
$PcSeconds = 20       # the hardware is given up after this

# --- this PC -----------------------------------------------------------------

function Get-WindowsName {
    # "Windows 11 Pro 25H2"
    param([string] $Key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion')
    $about = Get-ItemProperty -LiteralPath $Key -ErrorAction SilentlyContinue
    $build = 0
    [void][int]::TryParse([string]$about.CurrentBuildNumber, [ref]$build)
    $name = [string]$about.ProductName
    if ($build -ge 22000) { $name = $name -replace '^Windows 10\b', 'Windows 11' }   # Windows 11 still says 10 there
    $version = if ($about.DisplayVersion) { $about.DisplayVersion } else { $about.ReleaseId }
    "$name $version".Trim()
}

function Get-PcDrives {
    @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady -and $_.TotalSize } | ForEach-Object {
        @{ Name = $_.Name.TrimEnd('\'); Size = $_.TotalSize; Free = $_.TotalFreeSpace }
    })
}

function Get-PcProcessor {
    $name = (Get-ItemProperty -LiteralPath 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0').ProcessorNameString
    ($name -replace '\((R|TM)\)', '' -replace '\s+', ' ').Trim()
}

function Get-PcGraphics {
    # The names only. What sits on no real bus is a virtual adapter.
    $ask = 'SELECT Name FROM Win32_VideoController'
    $real = @(Get-CimInstance -Query "$ask WHERE NOT PNPDeviceID LIKE 'ROOT\\%' AND NOT PNPDeviceID LIKE 'SWD\\%'" -OperationTimeoutSec 5 |
        ForEach-Object { $_.Name } | Where-Object { $_ -and $_ -notmatch 'virtual|remote|mirror|\bbasic\b' })
    if (-not $real) { $real = @(Get-CimInstance -Query $ask -OperationTimeoutSec 5 | ForEach-Object { $_.Name } | Where-Object { $_ }) }
    $real -join "`n"
}

function Get-PcMemory {
    # -> bytes. The modules first: Windows leaves out what the graphics took.
    $sum = (Get-CimInstance -Query 'SELECT Capacity FROM Win32_PhysicalMemory' -OperationTimeoutSec 5 | Measure-Object Capacity -Sum).Sum
    if (-not $sum) { $sum = (Get-CimInstance -Query 'SELECT TotalPhysicalMemory FROM Win32_ComputerSystem' -OperationTimeoutSec 5).TotalPhysicalMemory }
    $sum
}

$PcParts = 'Drives', 'Processor', 'Graphics', 'Memory'   # the quick ones first

function Start-PcQuery {
    $Ui.PcDue = $false
    $body = ($PcParts | ForEach-Object {
        "function Get-Pc$_ {`n$((Get-Command "Get-Pc$_" -CommandType Function).Definition)`n}`n`$Found['$_'] = try { Get-Pc$_ } catch { `$null }"
    }) -join "`n"
    $found = [hashtable]::Synchronized(@{})
    $shell = [powershell]::Create()
    [void]$shell.AddScript("param(`$Found)`n`$ErrorActionPreference = 'Stop'`n`$ProgressPreference = 'SilentlyContinue'`n$body").AddArgument($found)
    $Ui.PcQuery = @{ Shell = $shell; Handle = $shell.BeginInvoke(); Found = $found; Seen = 0; Until = [DateTime]::UtcNow.AddSeconds($PcSeconds) }
}

function Stop-PcQuery {
    if (-not $Ui.PcQuery) { return }
    [void]$Ui.PcQuery.Shell.BeginStop($null, $null)
    $Ui.PcQuery = $null
    $Ui.PcDue = $true
}

function Step-PcQuery {
    # Called by the heartbeat. Never waits; each value is shown as it comes.
    $query = $Ui.PcQuery
    if (-not $query) {
        if ($Ui.PcDue -and (Test-OverviewOpen) -and -not $Ui.Running) { Start-PcQuery }
        return
    }
    $ended = $query.Handle.IsCompleted   # read first: after it the values are final
    $late = -not $ended -and [DateTime]::UtcNow -ge $query.Until
    if (-not $ended -and -not $late -and $query.Found.Count -eq $query.Seen) { return }
    $query.Seen = $query.Found.Count
    foreach ($name in $PcParts) {
        if ($query.Found.ContainsKey($name)) { $Ui.Pc[$name] = $query.Found[$name] }
        elseif (($ended -or $late) -and -not $Ui.Pc.ContainsKey($name)) { $Ui.Pc[$name] = $null }
    }
    if ($ended) { $query.Shell.Dispose() } elseif ($late) { [void]$query.Shell.BeginStop($null, $null) }
    if ($ended -or $late) { $Ui.PcQuery = $null }
    $Ui.HomeDue = $true
}

# --- what is known -----------------------------------------------------------

function Test-OverviewOpen { $Ui.Page -eq 'home' -and -not $Toolbox.NoCatalog }

function Get-OverviewFacts {
    <#  The numbers, $null while one is not known, and how far each part of the
        reading is: 'done', 'wait' or 'failed'. Beside a run nothing is read, so
        what was known before it counts. #>
    $facts = @{ Installed = $null; Updates = $null; Tweaks = $null; Backups = $null; Fresh = $false; StoreUnread = $false
                Records = @(Get-ShownRecords); State = @{ apps = 'wait'; tweaks = 'wait'; updates = 'wait'; records = 'wait' } }
    $state = $facts.State
    $apps = @($Toolbox.Manifest.apps | Where-Object { $_ })
    if (-not @($apps | Where-Object { -not $_.ContainsKey('installed') }).Count) {
        $state.apps = 'done'
        $unknown = @($apps | Where-Object { Test-InstalledUnknown $_ })
        $facts.StoreUnread = [bool]$unknown.Count
        if (-not @($unknown | Where-Object { -not (Test-Debloat $_) }).Count) {
            $facts.Installed = @($apps | Where-Object { $_['installed'] -and -not (Test-Debloat $_) }).Count
        }
    }

    $tweaks = @($Toolbox.Manifest.tweaks | Where-Object { $_ } | ForEach-Object { Get-TweakStateName ([string]$_['id']) })
    if ($tweaks -notcontains 'checking' -and ($Ui.Running -or -not ($Ui.TweaksDue -or $Ui.TweakQuery))) {
        # Not one that could be told: the reading itself went wrong.
        if ($tweaks -and -not @($tweaks | Where-Object { $_ -ne 'unknown' }).Count) { $state.tweaks = 'failed' }
        else { $state.tweaks = 'done'; $facts.Tweaks = @($tweaks | Where-Object { $_ -eq 'on' }).Count }
    }

    if ($Ui.Running -or -not ($Ui.QueryDue -or $Ui.Query)) {
        if ($Ui.UpdateFailed) { $state.updates = 'failed' }
        elseif ($Ui.UpdatesKnown) { $state.updates = 'done'; $facts.Updates = @(Get-UpdatableApps).Count }
    }

    if ($null -ne $Ui.RecordTotal -and -not (Test-RecordsLoading)) { $state.records = 'done' }
    if ($state.records -eq 'done' -and $Ui.Points -and $null -ne $Ui.Files) {
        # What the Backups page lists. Nothing listed because Windows refused is not zero.
        $count = @($facts.Records | Where-Object { $_.Backup }).Count + @($Ui.Points.Items).Count + @($Ui.Files).Count
        if ($Ui.Points.Error -in '', 'off' -and -not $Ui.FilesError) { $facts.Backups = $count }
    }
    $facts.PointsFailed = [bool]($Ui.Points -and $Ui.Points.Error -notin '', 'off')
    $facts.Fresh = $state.records -eq 'done' -and -not $Ui.RecordTotal -and $null -ne $facts.Installed -and $facts.Installed -lt $FreshApps -and
        @($Toolbox.Manifest.presets | Where-Object { $_ }).Count -gt 0
    $facts
}

function Get-OverviewAttention {
    # Only what is true, the most important first.
    param([hashtable] $Facts)
    if ($Facts.Updates) {
        @{ Tag = 'page|updates'; Icon = 'arrow-sync'; Colour = 'Amber'
           Title = Get-PluralText $Facts.Updates 'app has a new version' 'apps have a new version'
           Text = Get-ShortList @(Get-UpdatableApps | ForEach-Object { Get-EntryName $_ }) 4 }
    }
    if ($Ui.RestartPending.Visibility -eq 'Visible') {
        @{ Tag = 'restart'; Icon = 'warning'; Colour = 'Amber'
           Title = Get-Text 'Windows is waiting for a restart'; Text = Get-Text 'Toolbox does not restart the PC by itself'
           Tip = $(if (-not $Ui.Run.Restart) { Get-Text 'Opens Windows Update' }) }
    }

    $last = $Facts.Records[0]
    $state = if ($last) { Get-RecordState $last }
    if ($state -in 'failed', 'interrupted') {
        $sum = $last.Sum
        @{ Tag = "record|$($last.Id)"; Icon = $RecordLook[$state][0]; Colour = $RecordLook[$state][1]
           Title = $(if ($state -eq 'interrupted') { Get-Text 'The last run was interrupted' }
                     elseif ($sum.Failed -lt $sum.Apps + $sum.Tweaks + $sum.Scripts) { Get-Text 'The last run failed in part' }
                     else { Get-Text 'The last run failed' })
           Text = '{0}, {1}' -f (Get-RecordTitle $last), (Get-FriendlyTime $last.Started) }
    }

    $points = $Ui.Points
    $newest = @($points.Items | Where-Object { $_ -and $_.Created })[0]
    if ($points.Error -eq 'off') {
        @{ Tag = 'page|backups'; Icon = 'warning'; Colour = 'Amber'; Title = Get-Text 'System protection is off'
           Text = $(if (Test-PointPolicy) { Get-Text 'A policy of this PC keeps System Restore off' } else { Get-Text 'Creating a restore point turns it on' }) }
    } elseif ($points -and -not $points.Error -and -not $points.Items) {
        @{ Tag = 'page|backups'; Icon = 'info'; Colour = 'Acc'; Title = Get-Text 'No restore point'
           Text = $(if ($Settings['restorePoint']) { Get-Text 'The plan creates one before the first changes' } else { Get-Text 'You can add one to the plan' }) }
    } elseif ($newest) {
        $days = ([DateTime]::Today - $newest.Created.Date).Days
        if ($days -gt $PointDays) {
            @{ Tag = 'page|backups'; Icon = 'info'; Colour = 'Acc'; Title = Get-Text 'Restore point is {0} days old' $days
               Text = Get-Text 'The latest is from {0}' (Get-DayText $newest.Created) }
        }
    }

    $drive = @($Ui.Pc.Drives | Where-Object { $_ -and $_.Name -eq $env:SystemDrive })[0]
    if ($drive -and $drive.Free -lt $LowSpace) {
        @{ Tag = 'space'; Icon = 'warning'; Colour = 'Amber'; Title = Get-Text 'Little free space on drive {0}' $drive.Name
           Text = Get-Text '{0} free' (Get-SizeText $drive.Free) }
    }

    $extra = @($Toolbox.Manifest.apps | Where-Object { $_ -and $_['installed'] -and (Test-Debloat $_) })
    if ($extra) {
        @{ Tag = 'chip|ChipPreinstalled'; Icon = 'info'; Colour = 'Acc'; Title = Get-PluralText $extra.Count 'preinstalled app' 'preinstalled apps'
           Text = Get-ShortList @($extra | ForEach-Object { Get-EntryName $_ }) 4 }
    }
}

# --- parts of the page -------------------------------------------------------

function Set-HomePart {
    # The elements of one part, made by -Make from each row. See the top of the file.
    param([string] $Name, [object[]] $Rows, [scriptblock] $Make)
    $Rows = @($Rows | Where-Object { $_ })
    $look = @(foreach ($row in $Rows) { @($row.Keys | Sort-Object | ForEach-Object { "$_=$($row[$_])" }) -join '|' }) -join "`n"
    if ($Ui.HomeLooks[$Name] -ceq $look) { return }
    $Ui.HomeLooks[$Name] = $look
    $panel = $Ui[$Name]
    $focused = if ($panel.IsKeyboardFocusWithin) { [string][Windows.Input.Keyboard]::FocusedElement.Tag }
    $panel.Children.Clear()
    foreach ($row in $Rows) { [void]$panel.Children.Add((& $Make $row)) }
    if (-not $focused) { return }
    $Ui.Tabs.UpdateLayout()
    foreach ($child in $panel.Children) {
        $button = if ($child -is [Windows.Controls.Border]) { $child.Child } else { $child }
        if ($button -is [Windows.Controls.Button] -and $button.Tag -eq $focused -and $button.Focus()) { return }
    }
    [void]$Ui.HomeScroll.Focus()
}

function New-Tile {
    # A button without a look of its own around -Content.
    param([string] $Tag, [string] $Name, $Content, [string] $Padding = '8,9')
    $button = New-Object Windows.Controls.Button
    $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'Tile')
    $button.Padding = $Padding
    $button.Tag = $Tag
    $button.Content = $Content
    [Windows.Automation.AutomationProperties]::SetName($button, $Name)
    $button
}

function New-GlyphLine {
    # An icon, then one text or a title with a smaller text under it.
    param([string] $Icon, [string] $Colour, [string] $Title, [string] $Text, [double] $Size = 18, [string] $TitleColour = 'Fg', [switch] $Bold)
    $line = New-Object Windows.Controls.DockPanel
    $glyph = New-Glyph $Icon $Colour $Size
    $glyph.Margin = '0,1,12,0'
    $glyph.VerticalAlignment = if ($Bold) { 'Center' } else { 'Top' }
    [void]$line.Children.Add($glyph)
    $stack = New-Object Windows.Controls.StackPanel
    $stack.VerticalAlignment = 'Center'
    $head = New-Text $Title 14 $TitleColour
    if ($Bold) { $head.FontWeight = 'SemiBold' }
    [void]$stack.Children.Add($head)
    if ($Text) { [void]$stack.Children.Add((New-Text $Text 13 'Muted')) }
    [void]$line.Children.Add($stack)
    $line
}

function Update-OverviewLoads {
    # The strip: gone when everything was read, and beside a run in its place where the run is.
    param([hashtable] $Facts)
    $state = $Facts.State
    $waits = $state.apps, $state.tweaks, $state.updates
    $offline = $state.updates -eq 'wait' -and -not (Test-Online)   # the banner says that, nothing to wait for
    $texts = @{
        apps    = if ($Facts.StoreUnread) { Get-Text 'The list of Store apps could not be read' }
                  elseif ($state.apps -eq 'done') { Get-PluralText $Facts.Installed 'installed app' 'installed apps' }
                  else { Get-Text 'Looking for installed apps' }
        tweaks  = switch ($state.tweaks) { 'done' { Get-Text 'System tweaks' } 'failed' { Get-Text 'The state of tweaks could not be read' } default { Get-Text 'Checking tweaks' } }
        updates = switch ($state.updates) { 'done' { Get-Text 'Updates' } 'failed' { Get-Text 'Updates could not be checked' } default { Get-Text 'Looking for updates' } }
    }
    $rows = @(
        if ($Ui.Running) {
            @{ Icon = 'play'; Colour = 'Acc'; Text = Get-Text 'A run is in progress.'; Fg = 'Fg'; Tag = 'page|run'; Link = Get-Text 'Show progress' }
        } elseif ($waits -contains 'failed' -or $Facts.StoreUnread -or $Facts.PointsFailed -or $state.apps -eq 'wait' -or $state.tweaks -eq 'wait' -or ($state.updates -eq 'wait' -and -not $offline)) {
            @{ Icon = 'checkmark-circle'; Colour = 'Ok'; Text = Get-Text 'Catalog'; Fg = 'Muted' }
            foreach ($part in 'apps', 'tweaks', 'updates') {
                if ($part -eq 'updates' -and $offline) { continue }
                $how = if ($part -eq 'apps' -and $Facts.StoreUnread) { 'failed' } else { $state[$part] }
                $look = switch ($how) { 'done' { 'checkmark-circle', 'Ok', 'Muted' } 'failed' { 'warning', 'Amber', 'Fg' } default { 'spinner', 'Acc', 'Fg' } }
                @{ Icon = $look[0]; Colour = $look[1]; Text = $texts[$part]; Fg = $look[2] }
            }
            if ($Facts.PointsFailed) { @{ Icon = 'warning'; Colour = 'Amber'; Text = Get-Text 'Restore points could not be read'; Fg = 'Fg' } }
        })
    $Ui.HomeLoadBox.Visibility = if ($rows) { 'Visible' } else { 'Collapsed' }
    Set-HomePart 'HomeLoads' $rows {
        param($row)
        $line = New-GlyphLine $row.Icon $row.Colour $row.Text '' 16 $row.Fg
        $line.Margin = '0,4,28,4'
        if ($row.Link) {
            $link = New-Object Windows.Controls.Button
            $link.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'LinkButton')
            $link.Content = New-Text $row.Link 14 'Acc'
            $link.Tag = $row.Tag
            $link.Margin = '16,0,0,0'
            [Windows.Automation.AutomationProperties]::SetName($link, $row.Link)
            $line.LastChildFill = $false
            [void]$line.Children.Add($link)
        }
        $line
    }
}

function Update-OverviewNumbers {
    param([hashtable] $Facts)
    $rows = foreach ($entry in @('chip|ChipInstalled', $Facts.Installed, (Get-Text 'Installed')), @('page|updates', $Facts.Updates, (Get-Text 'Updates')),
                               @('chip|ChipTweakActive', $Facts.Tweaks, (Get-Text 'Active tweaks')), @('page|backups', $Facts.Backups, (Get-Text 'Backups'))) {
        $known = $null -ne $entry[1]
        @{ Tag = $entry[0]; Label = $entry[2]; Value = $(if ($known) { [string]$entry[1] } else { [string][char]0x2013 })
           Name = '{0}: {1}' -f $entry[2], $(if ($known) { $entry[1] } else { Get-Text 'not known yet' })
           Colour = $(if (-not $known) { 'Muted' } elseif ($entry[0] -eq 'page|updates' -and $entry[1]) { 'Amber' } else { 'Fg' }) }
    }
    Set-HomePart 'HomeNumbers' $rows {
        param($row)
        $stack = New-Object Windows.Controls.StackPanel
        $value = New-Text $row.Value 28 $row.Colour
        $value.FontWeight = 'SemiBold'
        [void]$stack.Children.Add($value)
        [void]$stack.Children.Add((New-Text $row.Label 14 'Muted'))
        $cell = New-Object Windows.Controls.Border
        $cell.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'Line')
        $cell.BorderThickness = if ($Ui.HomeNumbers.Children.Count) { '1,0,0,0' } else { '0' }
        $cell.Child = New-Tile $row.Tag $row.Name $stack '16,7,8,9'
        $cell.Child.Margin = 4
        $cell
    }
}

function Update-OverviewQuick {
    param([hashtable] $Facts)
    $rows = @(
        if ($Facts.Updates) { @{ Tag = 'update'; Icon = 'arrow-sync'; Text = Get-PluralText $Facts.Updates 'Update {0} app' 'Update {0} apps' } }
        if (Get-CatalogEntry 'scripts' 'restore-point') { @{ Tag = 'point'; Icon = 'shield-checkmark'; Text = Get-Text 'Create a restore point' } }
        @{ Tag = 'page|presets'; Icon = 'box-multiple'; Text = Get-Text 'Use a preset' })
    Set-HomePart 'HomeQuick' $rows {
        param($row)
        $button = New-GlyphButton $row.Text $row.Icon $row.Tag -Primary:($row.Tag -eq 'update')
        $button.Height = 38
        $button.Margin = '0,0,10,10'
        $button
    }
    foreach ($button in $Ui.HomeQuick.Children) { $button.IsEnabled = -not $Ui.Running -or $button.Tag -like 'page|*' }
}

function Update-OverviewCards {
    # The first three presets, own ones first, and the way to the rest.
    $presets = @(Get-AllPresets)
    $more = $presets.Count - 3
    $rows = @(
        foreach ($preset in $presets | Select-Object -First 3) {
            $sum = Get-PresetSum $preset
            @{ Tag = "preset|$($preset.Id)"; Icon = $preset.Icon; Title = $preset.Name; Text = $(if ($preset.Own) { Get-Text 'Yours, {0}' $sum } else { $sum }) }
        }
        @{ Tag = 'page|presets'; Icon = 'box-multiple'; Title = Get-Text 'All presets'; Text = $(if ($more -gt 0) { Get-PluralText $more '{0} more' '{0} more' }) })
    Set-HomePart 'HomeCards' $rows {
        param($row)
        $button = New-Tile $row.Tag "$($row.Title). $($row.Text)" (New-GlyphLine $row.Icon 'Acc' $row.Title $row.Text 24 -Bold) '15,13'
        $button.Margin = '0,0,10,10'
        $button.BorderThickness = 1
        $button.SetResourceReference([Windows.Controls.Control]::BackgroundProperty, 'Bg')
        $button.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty, $(if ($Ui.HomeCards.Children.Count) { 'Line' } else { 'Acc' }))
        $button
    }
    foreach ($button in $Ui.HomeCards.Children) { $button.IsEnabled = -not $Ui.Running -or $button.Tag -like 'page|*' }
}

function Update-OverviewAttention {
    param([hashtable] $Facts)
    $rows = @(Get-OverviewAttention $Facts)
    if (-not $rows) {
        $state = $Facts.State
        $waits = $state.apps -eq 'wait' -or $state.tweaks -eq 'wait' -or $state.records -eq 'wait' -or -not $Ui.Points -or -not $Ui.Pc.ContainsKey('Drives') -or
            ($state.updates -eq 'wait' -and (Test-Online))
        $rows = @(if ($waits -and -not $Ui.Running) { @{ Icon = 'spinner'; Colour = 'Acc'; Title = Get-Text 'Checking' } }
                  # Not everything could be looked at.
                  elseif ($waits -or $Facts.StoreUnread -or $state.updates -ne 'done' -or $state.tweaks -ne 'done' -or $Ui.Points.Error -or
                          -not @($Ui.Pc.Drives | Where-Object { $_ -and $_.Name -eq $env:SystemDrive }) -or $Facts.Records[0].Op.unreadable) { @{ Icon = 'info'; Colour = 'Muted'; Title = Get-Text 'Nothing else to report' } }
                  else { @{ Icon = 'checkmark-circle'; Colour = 'Ok'; Title = Get-Text 'Everything is fine' } })
    }
    Set-HomePart 'HomeAttention' $rows {
        param($row)
        $line = New-GlyphLine $row.Icon $row.Colour $row.Title $row.Text
        if (-not $row.Tag) { $line.Margin = '8,9'; return $line }
        $button = New-Tile $row.Tag "$($row.Title). $($row.Text)" $line
        if ($row.Tip) { $button.ToolTip = $row.Tip }
        $button
    }
}

function Update-OverviewPc {
    $say = {
        param($Name, $Text)
        if ($Text) { $Text } elseif ($Ui.Pc.ContainsKey($Name) -or $Ui.Running) { Get-Text 'Unknown' } else { Get-Text 'Checking' }
    }
    $memory = if ($Ui.Pc.Memory) { '{0} GB' -f [Math]::Ceiling($Ui.Pc.Memory / 1GB) }
    $drives = @($Ui.Pc.Drives | Where-Object { $_ })
    $rows = @(
        @{ Label = Get-Text 'Processor'; Text = & $say 'Processor' $Ui.Pc.Processor }
        @{ Label = Get-Text 'Graphics'; Text = & $say 'Graphics' $Ui.Pc.Graphics }
        @{ Label = Get-Text 'Memory'; Text = & $say 'Memory' $memory }
        foreach ($drive in $drives) {
            $size = Get-SizeText $drive.Free
            @{ Label = Get-Text 'Drive {0}' $drive.Name; Text = Get-Text '{0} free' $size
               Used = [Math]::Round(100 * (1 - $drive.Free / $drive.Size), 1)
               Name = Get-Text 'Drive {0}: {1} free of {2}' $drive.Name $size (Get-SizeText $drive.Size) }
        }
        if (-not $drives) { @{ Label = Get-Text 'Drives'; Text = & $say 'Drives' '' } })
    Set-HomePart 'HomePc' $rows {
        param($row)
        $line = New-Object Windows.Controls.DockPanel
        $line.Margin = '0,3,0,4'
        $label = New-Text $row.Label 14 'Muted'
        $label.Width = 100
        [void]$line.Children.Add($label)
        $text = New-Text $row.Text
        if (-not $row.Name) { [void]$line.Children.Add($text); return $line }
        $text.Width = 118
        $text.TextAlignment = 'Right'
        [Windows.Controls.DockPanel]::SetDock($text, 'Right')
        [void]$line.Children.Add($text)
        $bar = New-Object Windows.Controls.ProgressBar
        $bar.Height = 6
        $bar.Value = $row.Used
        $bar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $(if ($row.Used -gt 90) { 'Amber' } else { 'Acc' }))
        [Windows.Automation.AutomationProperties]::SetName($bar, $row.Name)
        [void]$line.Children.Add($bar)
        $line
    }
}

function Update-OverviewRecent {
    param([hashtable] $Facts)
    $rows = @(foreach ($record in $Facts.Records | Select-Object -First 3) {
        $state = Get-RecordState $record
        @{ Tag = "record|$($record.Id)"; State = $state; Title = Get-RecordTitle $record; When = Get-FriendlyTime $record.Started
           Word = $(if ($state -eq 'unreadable') { Get-Text 'cannot be read' } else { Get-StatusWord $state }) }
    })
    if (-not $rows) { $rows = @(@{ Title = $(if ($Facts.State.records -eq 'wait') { Get-Text 'Loading' } else { Get-Text 'You have not run anything yet' }) }) }
    Set-HomePart 'HomeRecent' $rows {
        param($row)
        if (-not $row.Tag) { $note = New-Text $row.Title 14 'Muted'; $note.Margin = '8,7'; return $note }
        $line = New-GlyphLine $RecordLook[$row.State][0] $RecordLook[$row.State][1] $row.Title
        $when = New-Text $row.When 14 'Muted'
        $when.Margin = '12,0,0,0'
        [Windows.Controls.DockPanel]::SetDock($when, 'Right')
        $line.Children.Insert(0, $when)
        New-Tile $row.Tag "$($row.Title), $($row.When), $($row.Word)" $line '8,7'
    }
    $Ui.BtnHomeHistory.Visibility = if ($Facts.Records) { 'Visible' } else { 'Collapsed' }
}

function Update-Overview {
    if (-not $Ui.HomePanel -or -not (Test-OverviewOpen)) { return }
    $Ui.HomeDue = $false
    $facts = Get-OverviewFacts
    $Ui.HomeSetupBox.Visibility = if ($facts.Fresh) { 'Visible' } else { 'Collapsed' }
    foreach ($name in 'HomeNumbersBox', 'HomeQuick', 'HomeRecentBox') { $Ui[$name].Visibility = if ($facts.Fresh) { 'Collapsed' } else { 'Visible' } }
    Update-OverviewLoads $facts
    if ($facts.Fresh) { Update-OverviewCards }
    else {
        Update-OverviewNumbers $facts
        Update-OverviewQuick $facts
        Update-OverviewRecent $facts
    }
    Update-OverviewAttention $facts
    Update-OverviewPc
    $Ui.BtnHomeRefresh.IsEnabled = -not $Ui.Running
}

function Open-Overview {
    # Records that are new are noticed here; texts such as "today" get old.
    $Ui.RecordsDue = $true
    Update-Overview
}

function Step-Overview {
    # Called by the heartbeat, after the queries.
    Step-PcQuery
    if ($Ui.HomeDue -and (Test-OverviewOpen)) { Update-Overview }
}

function Set-OverviewLayout {
    # Attention and the PC side by side, or one under the other when there is no room.
    if (-not $Ui.HomeGrid) { return }
    $room = $Ui.Width - $Ui.NavColumn.Width.Value - 57
    $wide = $room -ge 698
    [Windows.Controls.Grid]::SetColumnSpan($Ui.HomeAttentionBox, $(if ($wide) { 1 } else { 2 }))
    [Windows.Controls.Grid]::SetColumnSpan($Ui.HomePcBox, $(if ($wide) { 1 } else { 2 }))
    [Windows.Controls.Grid]::SetColumn($Ui.HomePcBox, [int]$wide)
    [Windows.Controls.Grid]::SetRow($Ui.HomePcBox, [int](-not $wide))
    $Ui.HomeAttentionBox.Margin = if ($wide) { '0,0,9,18' } else { '0,0,0,18' }
    $Ui.HomePcBox.Margin = if ($wide) { '9,0,0,18' } else { '0,0,0,18' }
    $Ui.HomeCards.Columns = if ($room -ge 930) { 4 } else { 2 }
}

# --- what the buttons do -----------------------------------------------------

function Open-OverviewPage {
    # The button that was clicked is gone with its page: the keyboard goes to the sidebar.
    param([string] $Page)
    Show-Page $Page
    if ($Page -in $NavPages) { [void]$Ui[(Get-NavName $Page)].Focus() } else { [void]$Ui.RunScroll.Focus() }
}

function Open-OverviewRecord {
    # History with that row open and in sight.
    param([string] $Id)
    Open-HistoryRow $Id
    Open-OverviewPage 'history'
    $row = $Ui.HistoryRows[$Id]
    if (-not $row) { return }
    $Ui.Tabs.UpdateLayout()
    $row.Root.BringIntoView()
    [void]$row.Toggle.Focus()
}

function Request-OverviewRefresh {
    # Reads everything again. What is being read right now is new anyway.
    if ($Ui.Running) { return }
    $Ui.NeedsScan = $Ui.RecordsDue = $true
    foreach ($entry in @('QueryDue', 'Query'), @('TweaksDue', 'TweakQuery'), @('FilesDue', 'FileQuery'), @('PcDue', 'PcQuery')) {
        if (-not $Ui[$entry[1]]) { $Ui[$entry[0]] = $true }
    }
    Update-Overview
}

function Invoke-OverviewCommand {
    # Tag: "<command>|<what>". Nothing here runs anything.
    param([string] $Tag)
    $command, $key = $Tag -split '\|', 2
    switch ($command) {
        'page'   { Open-OverviewPage $key }
        'record' { Open-OverviewRecord $key }
        'chip'   {
            # Nothing else may hide what was counted.
            $Ui.SearchBox.Text = ''
            $Ui.CategoryBox.SelectedIndex = 0
            Open-OverviewPage $(if ($key -eq 'ChipTweakActive') { 'tweaks' } else { 'apps' })
            $Ui[$key].IsChecked = $true
        }
        'restart' {
            # The page of a run has the button for it, otherwise Windows does.
            if ($Ui.Run.Restart) { Open-OverviewPage 'run' } else { Open-WebLink 'ms-settings:windowsupdate' }
        }
        'space'  {
            $Ui.SearchBox.Text = ''
            Open-OverviewPage 'scripts'
            foreach ($row in $Rows['scripts']) {
                if ($row.Id -eq 'clean-temp') { $row.Toggle.IsChecked = $true; $Ui.Tabs.UpdateLayout(); $row.Root.BringIntoView(); [void]$row.Toggle.Focus() }
            }
        }
        'update' { Add-OverviewSteps @(New-ActionSteps 'update' @(Get-UnplannedUpdates)) }
        'point'  { Add-OverviewSteps @(New-ActionSteps 'script' (Get-CatalogEntry 'scripts' 'restore-point')) }
        'preset' { Add-OverviewPreset $key }
    }
}

function Add-OverviewSteps {
    # Into the plan, which then opens.
    param([object[]] $Steps)
    if ($Ui.Running) { return }
    $new = @($Steps | Where-Object { $_ -and -not (Test-StepAction $Ui.PlanSteps[(Get-PlanKey $_)] $_.Kind) })
    if ($new) { Add-GuiSteps $new }
    Show-Page 'plan'
    Set-PlanFocus
}

function Add-OverviewPreset {
    param([string] $Id)
    $Ui.Presets = @(Get-AllPresets)   # the Presets page may have read them long ago
    Add-PresetToPlan $Id
}

function Register-OverviewEvents {
    $Ui.HomeLooks = @{}
    $Ui.Pc = @{}
    $Ui.WindowsName = Get-WindowsName
    $Ui.HomePanel.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($panel, $e)
        Invoke-OverviewCommand ([string]$e.OriginalSource.Tag)
    })
    $Ui.BtnHomeRefresh.Add_Click({ Request-OverviewRefresh })
}
