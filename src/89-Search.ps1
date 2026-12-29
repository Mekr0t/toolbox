# =============================================================================
#  Toolbox :: search everywhere (Ctrl+K)
# =============================================================================
# A field in the title bar opens a layer over the window. $Ui.FindIndex holds the
# catalog prepared for searching, made once per language and catalog, and
# $Ui.FindPresets the presets, read at every opening. A result is a line:
#   Key      tells whether it is the same one as before
#   Name     what it says, Note what stands at the right, Off why it cannot be used
#   App      the app whose icon it has, else Icon (a name) or Shape (a geometry)
#   Command  what Invoke-SearchLine does with Value
# Nothing here runs anything: an action only joins the plan. The rows are made
# once and filled again for every letter, so nothing flickers.

$GuiElements += 'BtnFind', 'FindLayer', 'FindShade', 'FindCard', 'FindBox', 'FindHint', 'FindList', 'FindNone', 'FindCount', 'BtnFindClose'

$SearchMost = @{ apps = 6; tweaks = 5; scripts = 4; presets = 4; pages = 4; actions = 6 }
$SearchVerbs = [ordered]@{ install = 'Install'; update = 'Update'; uninstall = 'Uninstall'; reinstall = 'Reinstall'
                           tweak = 'Apply'; untweak = 'Undo'; script = 'Run' }

$SearchRowXaml = @'
<ListBoxItem Style="{DynamicResource FindItem}">
  <StackPanel>
    <TextBlock FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource Muted}" Margin="10,8,10,4" IsHitTestVisible="False"/>
    <Border Style="{DynamicResource FindRow}">
      <DockPanel>
        <Border DockPanel.Dock="Left" Width="22" Height="22" Margin="0,0,12,0" VerticalAlignment="Center"/>
        <Viewbox DockPanel.Dock="Left" Width="18" Height="18" Margin="2,0,14,0"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
        <TextBlock DockPanel.Dock="Right" FontSize="13" Foreground="{DynamicResource Muted}" Margin="12,0,0,0" MaxWidth="280" VerticalAlignment="Center"
                   TextTrimming="CharacterEllipsis"/>
        <TextBlock VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
      </DockPanel>
    </Border>
  </StackPanel>
</ListBoxItem>
'@

# --- what is searched --------------------------------------------------------

function ConvertTo-SearchText {
    # Lower case, no accents, words apart by one blank and one blank in front:
    # a word that starts with "git" is then found as " git". C++ and C# stay.
    param([string] $Text)
    $plain = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}'
    ' ' + ($plain.ToLowerInvariant() -replace '[^\p{L}\p{Nd}+#]+', ' ').Trim()
}

function New-SearchEntry {
    param([string] $Kind, [string] $Id, [string] $Name, [string[]] $Names, [string] $Text, $Item)
    $all = @(@($Name) + $Names | Where-Object { $_ } | ForEach-Object { ConvertTo-SearchText $_ } | Select-Object -Unique)
    @{ Kind = $Kind; Id = $Id; Name = $Name; Item = $Item; Names = $all; AllNames = $all -join ' '; Text = ConvertTo-SearchText $Text }
}

function Get-SearchIndex {
    # Apps, tweaks and scripts in the order of their names, and the pages.
    $index = $Ui.FindIndex
    if ($index -and $index.Language -eq $TextState.Language -and [object]::ReferenceEquals($index.Manifest, $Toolbox.Manifest)) { return $index }
    $index = @{ Language = $TextState.Language; Manifest = $Toolbox.Manifest }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $index[$kind] = @($Toolbox.Manifest[$kind] | Where-Object { $_ } | Sort-Object { Get-NameKey (Get-EntryName $_) } | ForEach-Object {
            New-SearchEntry $kind ([string]$_.id) (Get-EntryName $_) @([string]$_['name'], [string]$_.id) (Get-SearchText $_) $_
        })
    }
    $index.pages = @(Get-SearchPages)
    $Ui.FindIndex = $index
    $index
}

function Get-SearchPages {
    # The pages of the sidebar with its own words, icons and order.
    foreach ($button in $Ui.NavApps.Parent.Children) {
        if ($button -isnot [Windows.Controls.RadioButton]) { continue }
        $label = $Ui["$($button.Name)Text"]
        $english = [string]@($Ui.Texts | Where-Object { $_.Element -eq $label })[0].Key
        $entry = New-SearchEntry 'pages' $button.Name.Substring(3).ToLower() $label.Text @($english) ''
        $entry.Shape = $button.Content.Children[0].Child.Children[0].Data
        $entry.Button = $button
        $entry
    }
}

function Read-SearchPresets {
    # Own presets may have changed since the last time.
    @(if (-not $Toolbox.NoCatalog) {
        foreach ($preset in Get-AllPresets) {
            $entry = New-SearchEntry 'presets' $preset.Id $preset.Name @() '' $preset
            $entry.Holds = @(foreach ($kind in $PresetKinds) { foreach ($id in $preset[$kind]) { "${kind}:$id" } })
            $entry
        }
    })
}

function Find-SearchEntries {
    <#  -> @{ Entry; Rank }, best first; those of one rank stay in their order.
        Rank: 0 the whole name, 1 the start of it, 2 the start of a word, 3 inside
        a word, 4 every word starts one of the names', 5 in the description too. A
        single letter only finds the start of words. One loop without calls: it
        goes through the whole catalog for every letter. #>
    param([object[]] $Entries, [string] $Query, [string[]] $Words)
    $inside = $Query.Substring(1)
    $found = @(foreach ($entry in $Entries) {
        $best = 9
        foreach ($name in $entry.Names) {
            if (-not $name.Contains($inside)) { continue }
            $rank = if ($name -ceq $Query) { 0 } elseif ($name.StartsWith($Query, 'Ordinal')) { 1 } elseif ($name.Contains($Query)) { 2 } else { 3 }
            if ($rank -lt $best) { $best = $rank }
        }
        if ($inside.Length -eq 1) { if ($best -gt 2) { continue } }
        elseif ($best -eq 9) {
            $best = 4
            foreach ($word in $Words) {
                if ($entry.AllNames.Contains(" $word")) { continue }
                if (-not $entry.Text.Contains($word)) { $best = 9; break }
                $best = 5
            }
            if ($best -eq 9) { continue }
        }
        @{ Entry = $entry; Rank = $best }
    })
    if ($found.Count -lt 2) { return $found }
    foreach ($rank in 0..5) { foreach ($hit in $found) { if ($hit.Rank -eq $rank) { $hit } } }
}

# --- lines -------------------------------------------------------------------

function Get-ActionTitle {
    param([string] $Action, [string] $Name)
    switch ($Action) {
        'install'   { Get-Text 'Install {0}' $Name }
        'update'    { Get-Text 'Update {0}' $Name }
        'uninstall' { Get-Text 'Uninstall {0}' $Name }
        'reinstall' { Get-Text 'Reinstall {0}' $Name }
        'tweak'     { Get-Text 'Apply {0}' $Name }
        'untweak'   { Get-Text 'Undo {0}' $Name }
        'script'    { Get-Text 'Run {0}' $Name }
    }
}

function Get-RunReason { if ($Ui.Running) { Get-Text 'A run is in progress.' } }

function New-ActionLine {
    # An action for one entry. Planned already, it leads to the plan.
    param([string] $Action, [hashtable] $Entry)
    $planned = Test-StepAction $Ui.PlanSteps["$($Entry.Kind):$($Entry.Id)"] $Action
    @{ Key = "$Action $($Entry.Kind):$($Entry.Id)"; Name = Get-ActionTitle $Action $Entry.Name; Icon = $(if ($planned) { 'checkmark' } else { 'add' })
       Note = $(if ($planned) { Get-Text 'In plan' } else { Get-Text 'adds to the plan' }); Off = Get-RunReason
       Command = $(if ($planned) { 'plan' } else { 'add' }); Value = @{ Action = $Action; Item = $Entry.Item } }
}

function Get-EntryChoices {
    # The actions an entry offers as it is now.
    param([hashtable] $Entry)
    $item = $Entry.Item
    switch ($Entry.Kind) {
        'apps' {
            $can = @(Get-AppActions $item)
            $can
            if ($can -contains 'uninstall' -and -not (Test-Debloat $item) -and @($item['install'] | Where-Object { $_ }).Count) { 'reinstall' }
        }
        'tweaks' {
            $state = Get-TweakStateName $Entry.Id
            if ($state -eq 'on') { 'untweak' } elseif ($state -eq 'off') { 'tweak' } else { 'tweak'; 'untweak' }
        }
        'scripts' { 'script' }
    }
}

function New-EntryLine {
    # An entry itself: it opens where it lives.
    param([hashtable] $Entry, [string] $Note)
    $line = @{ Key = "$($Entry.Kind):$($Entry.Id)"; Name = $Entry.Name; Note = $Note; Off = $null; Command = $Entry.Kind; Value = $Entry.Id }
    switch ($Entry.Kind) {
        'apps'    { $line.App = $Entry.Item; $line.Note = (Get-AppInfo $Entry.Item).State }
        'tweaks'  { $line.Icon = 'options'; $line.Note = Get-TweakStateWord $Entry.Item }
        'scripts' { $line.Icon = 'window-console' }
        'presets' { $line.Icon = $Entry.Item.Icon; if (-not $Note) { $line.Note = Get-PresetSum $Entry.Item } }
        'pages'   { $line.Shape = $Entry.Shape; if (-not $Entry.Button.IsEnabled) { $line.Off = Get-Text 'Catalog unavailable' } }
    }
    $line
}

function Get-GeneralLines {
    # Actions about no single entry. English is what they are found by too, Useful
    # whether they are offered before anything is typed. Made when the layer opens
    # and when something changed, not for every letter.
    if ($Toolbox.NoCatalog) { return }
    $busy = Get-RunReason
    $all = @(Get-UpdatableApps).Count
    $new = @(Get-UnplannedUpdates).Count
    $why = if ($busy) { $busy } elseif ($new) { '' } elseif ($all) { Get-Text 'In plan' }
           elseif ($Ui.Query -or $Ui.QueryDue) { Get-Text 'Looking for updates' }
           elseif ($Ui.UpdateFailed) { Get-Text 'Updates could not be checked' } else { Get-Text 'Everything is up to date' }
    @{ Key = 'update-all'; Name = Get-Text 'Update all apps'; English = 'Update all apps'; Icon = 'arrow-sync'; Note = "$new"; Off = $why; Command = 'update-all'; Useful = [bool]$new }
    if (Get-CatalogEntry 'scripts' 'restore-point') {
        $planned = [bool]$Ui.PlanSteps['scripts:restore-point']
        @{ Key = 'point'; Name = Get-Text 'Create a restore point'; English = 'Create a restore point'; Icon = 'shield-checkmark'; Off = $busy; Useful = $true
           Note = $(if ($planned) { Get-Text 'In plan' } else { Get-Text 'adds to the plan' }); Command = $(if ($planned) { 'plan' } else { 'point' }) }
    }
    @{ Key = 'setup'; Name = Get-Text 'Set up from a preset'; English = 'Set up from a preset'; Icon = 'box-multiple'; Command = 'pages'; Value = 'presets'; Useful = $true }
    @{ Key = 'new-preset'; Name = Get-Text 'New preset'; English = 'New preset'; Icon = 'star'; Command = 'new-preset' }
    if ($Ui.Plan.Count) {
        @{ Key = 'plan'; Name = Get-Text 'Review plan'; English = 'Review plan'; Icon = 'checkmark-circle'; Note = Get-PluralText $Ui.Plan.Count 'planned change' 'planned changes'
           Command = 'plan'; Useful = $true }
    }
}

function Get-VerbLines {
    # "uninstall git", also only the start of the verb, in both languages.
    param([hashtable] $Index, [string[]] $Words)
    if ($Words.Count -lt 2 -or $Words[0].Length -lt 3) { return }
    $verbs = @(foreach ($action in $SearchVerbs.Keys) {
        if (@($SearchVerbs[$action], (Get-KindVerb $action) | Where-Object { (ConvertTo-SearchText $_).StartsWith(' ' + $Words[0], 'Ordinal') }).Count) { $action }
    })
    if (-not $verbs) { return }
    $rest = @($Words | Select-Object -Skip 1)
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($hit in @(Find-SearchEntries $Index[$kind] (' ' + ($rest -join ' ')) $rest | Where-Object { $_.Rank -lt 5 } | Select-Object -First $SearchMost.actions)) {
            foreach ($action in Get-EntryChoices $hit.Entry) { if ($verbs -contains $action) { New-ActionLine $action $hit.Entry } }
        }
    }
}

function Get-PresetHits {
    <#  Presets by name, then those that contain an app, tweak or script whose
        name fits: -Inside is "apps:git" -> @{ Entry; Rank }. #>
    param([string] $Query, [string[]] $Words, [hashtable] $Inside)
    $named = @(Find-SearchEntries $Ui.FindPresets $Query $Words)
    foreach ($hit in $named) { @{ Line = New-EntryLine $hit.Entry; Rank = $hit.Rank } }
    if (-not $Inside.Count) { return }
    foreach ($entry in $Ui.FindPresets) {
        if (@($named | Where-Object { $_.Entry -eq $entry }).Count) { continue }
        $best = $null
        foreach ($key in $entry.Holds) { $hit = $Inside[$key]; if ($hit -and (-not $best -or $hit.Rank -lt $best.Rank)) { $best = $hit } }
        if ($best) { @{ Line = New-EntryLine $entry (Get-Text 'contains {0}' $best.Entry.Name); Rank = 5 } }
    }
}

function Get-GroupLevel {
    # 0: a name is or starts with the text, 1: it is inside a name, 2: only a description fits.
    param([object[]] $Hits)
    if (-not $Hits -or $Hits[0].Rank -gt 4) { 2 } elseif ($Hits[0].Rank -gt 1) { 1 } else { 0 }
}

function Get-GroupName {
    param([string] $Kind)
    switch ($Kind) { 'presets' { Get-Text 'Presets' } 'pages' { Get-Text 'Go to' } 'actions' { Get-Text 'Actions' } default { Get-KindTitle $Kind } }
}

function Get-SearchLines {
    <#  The results for a text, group after group; the first line of a group has
        its Title. Groups whose best line fits better come first, in the steps of
        Get-GroupLevel; within one step the order is always the same. #>
    param([string] $Text)
    $query = ConvertTo-SearchText $Text
    $words = @($query.Split(' ') | Where-Object { $_ })
    $index = Get-SearchIndex
    $groups = [ordered]@{}   # kind -> @{ Lines; Level }
    if (-not $Text.Trim()) {
        $groups.actions = @{ Lines = @($Ui.FindGeneral | Where-Object { $_.Item.Useful } | ForEach-Object { $_.Item }) }
        $groups.pages = @{ Lines = @($index.pages | ForEach-Object { New-EntryLine $_ }) }
    } elseif ($words) {
        $inside = @{}
        $choices = @()
        foreach ($kind in 'apps', 'tweaks', 'scripts') {
            $hits = @(Find-SearchEntries $index[$kind] $query $words)
            foreach ($hit in $hits) { if ($hit.Rank -le 2 -and $query.Length -gt 2) { $inside["${kind}:$($hit.Entry.Id)"] = $hit } }
            $groups[$kind] = @{ Level = Get-GroupLevel $hits; Lines = @($hits | Select-Object -First $SearchMost[$kind] | ForEach-Object { New-EntryLine $_.Entry }) }
            # What the best one offers.
            if (-not $hits -or $hits[0].Rank -gt 2) { continue }
            $entry = $hits[0].Entry
            $first = @(Get-EntryChoices $entry)[0]
            if ($first -and ($first -ne 'uninstall' -or (Test-Debloat $entry.Item))) { $choices += New-ActionLine $first $entry }
            if ($kind -eq 'apps') {
                $choices += @{ Key = "detail $($entry.Id)"; Name = Get-Text 'Show details of {0}' $entry.Name; Icon = 'info'; Command = 'apps'; Value = $entry.Id }
            }
        }
        $hits = @(Get-PresetHits $query $words $inside)
        $groups.presets = @{ Level = Get-GroupLevel $hits; Lines = @($hits | Select-Object -First $SearchMost.presets | ForEach-Object { $_.Line }) }
        $hits = @(Find-SearchEntries $index.pages $query $words)
        $groups.pages = @{ Level = Get-GroupLevel $hits; Lines = @($hits | Select-Object -First $SearchMost.pages | ForEach-Object { New-EntryLine $_.Entry }) }

        $asked = @(Get-VerbLines $index $words)
        $hits = @(Find-SearchEntries $Ui.FindGeneral $query $words)
        $level = if ($asked) { 0 } else { Get-GroupLevel $hits }
        foreach ($hit in $hits) { $asked += $hit.Entry.Item }
        $seen = @{}
        $groups.actions = @{ Level = $level; Lines = @(@($asked) + $choices | Where-Object { -not $seen[$_.Key] } | ForEach-Object { $seen[$_.Key] = $true; $_ } |
            Select-Object -First $SearchMost.actions) }
    }
    foreach ($level in 0, 1, 2) {
        foreach ($kind in @($groups.Keys)) {
            $lines = $groups[$kind].Lines
            if (-not $lines -or [int]$groups[$kind].Level -ne $level) { continue }
            $lines[0].Title = Get-GroupName $kind
            $lines
        }
    }
}

# --- the layer ---------------------------------------------------------------

function Add-SearchRows {
    param([int] $Count)
    $parsed = Read-RowXaml $SearchRowXaml $Count
    while ($parsed.Children.Count) {
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $cells = $root.Content.Children[1].Child.Children
        $root.Tag = $Ui.FindRows.Count
        [void]$Ui.FindRows.Add(@{ Root = $root; Title = $root.Content.Children[0]; Host = $cells[0]; Glyph = $cells[1]; Path = $cells[1].Child.Children[0]
                                  Note = $cells[2]; Name = $cells[3]; Look = '' })
        [void]$Ui.FindList.Items.Add($root)
    }
}

function Set-SearchRow {
    # Touches only a row that says something else now.
    param([hashtable] $Row, [hashtable] $Line)
    $note = if ($Line.Off) { $Line.Off } else { [string]$Line.Note }
    $look = '{0}|{1}|{2}|{3}|{4}|{5}' -f $Line.Key, $Line.Name, $note, $Line.Title, [bool]$Line.Off, $Line.App.iconSource
    if ($Row.Look -ceq $look) { return }
    $Row.Look = $look
    $Row.Title.Text = [string]$Line.Title
    $Row.Title.Visibility = if ($Line.Title) { 'Visible' } else { 'Collapsed' }
    $Row.Name.Text = $Line.Name
    $Row.Note.Text = $note
    $Row.Root.IsEnabled = -not $Line.Off
    $Row.Host.Visibility = if ($Line.App) { 'Visible' } else { 'Collapsed' }
    $Row.Glyph.Visibility = if ($Line.App) { 'Collapsed' } else { 'Visible' }
    if ($Line.App) { Set-IconHost $Row.Host $Line.App 22 }
    elseif ($Line.Shape) { $Row.Path.Data = $Line.Shape; $Row.Path.SetResourceReference([Windows.Shapes.Shape]::FillProperty, 'Muted') }
    else { Set-Glyph $Row.Path $Line.Icon 'Muted' }
    [Windows.Automation.AutomationProperties]::SetName($Row.Root, (@($Line.Name, $note | Where-Object { $_ }) -join ', '))
    [Windows.Automation.AutomationProperties]::SetHelpText($Row.Root, [string]$Line.Title)
}

function Update-Search {
    # -Typed after a letter, otherwise what the open layer shows may have changed.
    param([switch] $Typed)
    if (-not $Ui.FindOpen) { return }
    if (-not $Typed) { $Ui.FindGeneral = @(Get-GeneralLines | ForEach-Object { New-SearchEntry 'actions' $_.Key $_.Name @($_.English) '' $_ }) }
    $text = $Ui.FindBox.Text
    $Ui.FindHint.Visibility = if ($text) { 'Collapsed' } else { 'Visible' }
    $chosen = if ($text -ceq $Ui.FindText -and $Ui.FindList.SelectedIndex -ge 0) { $Ui.FindLines[$Ui.FindList.SelectedIndex].Key }
    $Ui.FindText = $text
    $lines = @(Get-SearchLines $text | Where-Object { $_ })
    $Ui.FindLines = $lines
    if ($lines.Count -gt $Ui.FindRows.Count) { Add-SearchRows ($lines.Count - $Ui.FindRows.Count) }
    for ($i = 0; $i -lt $Ui.FindRows.Count; $i++) {
        $row = $Ui.FindRows[$i]
        if ($i -lt $lines.Count) { Set-SearchRow $row $lines[$i] }
        $row.Root.Visibility = if ($i -lt $lines.Count) { 'Visible' } else { 'Collapsed' }
    }
    $Ui.FindList.Visibility = if ($lines) { 'Visible' } else { 'Collapsed' }
    $Ui.FindNone.Visibility = if ($lines) { 'Collapsed' } else { 'Visible' }

    $at = -1
    $first = -1
    for ($i = $lines.Count - 1; $i -ge 0; $i--) {
        if (-not $lines[$i].Off) { $first = $i }
        if ($chosen -and $lines[$i].Key -eq $chosen) { $at = $i }
    }
    if ($at -lt 0) { $at = if ($first -ge 0) { $first } else { [Math]::Min(0, $lines.Count - 1) } }
    $Ui.FindList.SelectedIndex = $at
    if (-not $chosen -and $lines) { $Ui.FindRows[0].Root.BringIntoView() }

    $count = if ($lines) { Get-PluralText $lines.Count 'result' 'results' } else { $Ui.FindNone.Text }
    $said = $count -cne $Ui.FindSaid
    $Ui.FindSaid = $count
    $Ui.FindCount.Text = if ($text -and $lines) { $count } else { '' }
    if ($said -and $text) { Send-LiveText $Ui.FindCount $count }
}

function Move-SearchChoice {
    # The keyboard stays in the field, so a screen reader is told what is chosen.
    param([int] $To)
    $count = @($Ui.FindLines).Count
    if (-not $count) { return }
    $at = ($To + $count) % $count   # from the last one to the first and back
    $Ui.FindList.SelectedIndex = $at
    $root = $Ui.FindRows[$at].Root
    $root.BringIntoView()
    Send-LiveText $Ui.FindCount ('{0}. {1}' -f [Windows.Automation.AutomationProperties]::GetName($root), (Get-Text '{0} of {1}' ($at + 1) $count))
}

function Open-Search {
    if ($Ui.FindOpen) { [void]$Ui.FindBox.Focus(); $Ui.FindBox.SelectAll(); return }
    $Ui.FindFrom = [Windows.Input.Keyboard]::FocusedElement
    $Ui.FindPresets = Read-SearchPresets
    $Ui.FindText = $null
    $Ui.FindSaid = $null
    $Ui.FindLayer.Visibility = 'Visible'
    $Ui.FindBox.Text = ''   # still closed, so this is no search
    $Ui.FindOpen = $true
    Update-Search
    $Ui.FindLayer.UpdateLayout()   # it cannot take the focus before
    [void]$Ui.FindBox.Focus()
}

function Close-Search {
    # -Leave when the keyboard goes somewhere else next.
    param([switch] $Leave)
    if (-not $Ui.FindOpen) { return }
    $Ui.FindOpen = $false
    $Ui.FindLayer.Visibility = 'Collapsed'
    $from = $Ui.FindFrom
    $Ui.FindFrom = $null
    if ($Leave) { return }
    if ($from -is [Windows.UIElement] -and $from.IsVisible) { [void]$from.Focus() } else { [void]$Ui.BtnFind.Focus() }
}

# --- what a line does --------------------------------------------------------

function Open-SearchEntry {
    # The page of an app, tweak or script with the entry open and in sight.
    param([string] $Kind, [string] $Id)
    $row = @($Rows[$Kind] | Where-Object { $_.Id -eq $Id })[0]
    if (-not $row) { return }
    Show-Page $Kind
    if ($Ui.Page -ne $Kind) { return }   # the preset editor asks about its changes first
    if ($row.Root.Visibility -ne 'Visible') {
        $Ui.SearchBox.Text = ''
        if ($Kind -eq 'tweaks') { $Ui.ChipTweakAll.IsChecked = $true }
        if ($Kind -eq 'apps') {
            $Ui[$(if (Test-Debloat $row.Cb.Tag) { 'ChipPreinstalled' } else { 'ChipAll' })].IsChecked = $true
            $Ui.CategoryBox.SelectedIndex = 0
        }
    }
    if ($Kind -eq 'apps') { if ($Ui.DetailId -ne $Id) { Open-Detail $Id } } else { $row.Toggle.IsChecked = $true }
    $Ui.Tabs.UpdateLayout()
    if ($Kind -ne 'apps') { [void]$row.Toggle.Focus(); $Ui.Tabs.UpdateLayout() }
    $row.Root.BringIntoView()   # last: the focus scrolls only as far as the heading of the row
}

function Add-SearchAction {
    # Into the plan, and says so: in the bar, or on the page of the plan.
    param([string] $Action, [hashtable] $Item)
    Add-GuiSteps (New-ActionSteps $Action $Item)
    $title = Get-ActionTitle $Action (Get-EntryName $Item)
    Add-LogLine 'info' "Added to the plan: $(Get-ItemProp $Item 'name' $Item.id). Nothing was run."
    if ($Ui.Page -eq 'plan') { Set-PlanFocus; return }
    if ($Ui.PlanBox.Visibility -ne 'Visible' -or $Ui.BarBox.Visibility -ne 'Visible') { Show-Page 'plan'; Set-PlanFocus; return }
    $Ui.PlanBarText.Text = Get-Text 'Added to the plan: {0}' $title
    Send-LiveText $Ui.PlanBarText
}

function Invoke-SearchLine {
    param([hashtable] $Line)
    if (-not $Line -or $Line.Off) { return }
    $from = $Ui.FindFrom
    Close-Search -Leave
    switch ($Line.Command) {
        'pages'   {
            Show-Page $Line.Value
            if ($Ui.Page -eq $Line.Value) { [void]$Ui[(Get-NavName $Line.Value)].Focus() }
        }
        'presets' {
            # The panel that is open already would be closed.
            if ($Ui.PresetOpen -eq $Line.Value) { Show-Page 'presets'; Set-PresetFocus $Line.Value } else { Open-Preset $Line.Value }
        }
        'add'     {
            Add-SearchAction $Line.Value.Action $Line.Value.Item
            if ($Ui.Page -ne 'plan' -and -not $Ui.PlanAsk -and $from -is [Windows.UIElement] -and $from.IsVisible) { [void]$from.Focus() }
        }
        'point'      { Add-GuiSteps (New-ActionSteps 'script' (Get-CatalogEntry 'scripts' 'restore-point')); Show-Page 'plan'; Set-PlanFocus }
        'update-all' { Add-GuiSteps (New-ActionSteps 'update' @(Get-UnplannedUpdates)); Show-Page 'plan'; Set-PlanFocus }
        'plan'       { Show-Page 'plan'; Set-PlanFocus }
        # From an editor with changes the way leads over its question.
        'new-preset' { if ($Ui.Page -eq 'preset-edit') { Show-Page 'presets' }; if ($Ui.Page -ne 'preset-edit') { Open-PresetEditor } }
        default      { Open-SearchEntry $Line.Command $Line.Value }
    }
}

# --- events ------------------------------------------------------------------

function Invoke-SearchKey {
    # -> $true when the key was for the search.
    param([string] $Key, [string] $Modifiers = 'None')
    if ($Modifiers -eq 'Control' -and $Key -eq 'K') { Open-Search; return $true }
    if (-not $Ui.FindOpen) { return $false }
    # Not to the list behind the layer.
    if ($Modifiers -eq 'Control' -and $Key -eq 'F') { return $true }
    if ($Modifiers -ne 'None') { return $false }
    $at = $Ui.FindList.SelectedIndex
    switch ($Key) {
        'Escape' { Close-Search; return $true }
        'Down'   { Move-SearchChoice ($at + 1); return $true }
        'Up'     { Move-SearchChoice ($at - 1); return $true }
        'Home'   { Move-SearchChoice 0; return $true }
        'End'    { Move-SearchChoice (@($Ui.FindLines).Count - 1); return $true }
        'Return' {
            if ($Ui.BtnFindClose.IsKeyboardFocused) { return $false }
            if ($at -ge 0) { Invoke-SearchLine $Ui.FindLines[$at] }
            return $true
        }
    }
    $false
}

function Register-SearchEvents {
    $Ui.FindRows = New-Object Collections.ArrayList
    $Ui.FindBox.ContextMenu = $Ui.SearchBox.ContextMenu   # with the colours and the language of the window
    $Ui.BtnFind.Add_Click({      Open-Search })
    $Ui.BtnFindClose.Add_Click({ Close-Search })
    $Ui.FindBox.Add_TextChanged({ Update-Search -Typed })
    $Ui.FindShade.Add_MouseLeftButtonDown({ param($shade, $e) if ($e.OriginalSource -eq $shade) { Close-Search; $e.Handled = $true } })
    $Ui.FindList.Add_PreviewMouseLeftButtonUp({
        param($list, $e)
        $row = [Windows.Controls.ItemsControl]::ContainerFromElement($list, $e.OriginalSource)
        if ($row) { $e.Handled = $true; Invoke-SearchLine $Ui.FindLines[[int]$row.Tag] }
    })
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if (Invoke-SearchKey "$($e.Key)" "$([Windows.Input.Keyboard]::Modifiers)") { $e.Handled = $true }
    })
    # A question before closing must not hide behind the layer.
    $Ui.Window.Add_Closing({ Close-Search })
}
