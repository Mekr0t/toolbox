# =============================================================================
#  Toolbox :: Presets page and the editor of an own preset
# =============================================================================
# The data is in 58-Lists.ps1. $Ui.Presets is what Get-AllPresets gave,
# $Ui.PresetCards the cards made of it, $Ui.PresetOpen the id in the side panel
# and $Ui.PresetOff what was unticked there ("apps:git").
# $Ui.PresetEdit is the preset in the editor, $null while the editor is closed.
# Names may come from a file: they are only ever the text of a TextBlock.

$PresetCardXaml = @'
<Border Style="{DynamicResource CardBox}" Margin="0,0,14,14" Padding="18,15,18,16">
  <DockPanel>
    <Grid DockPanel.Dock="Bottom" Margin="0,11,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <Button Style="{DynamicResource Btn}" FontWeight="SemiBold" Background="{DynamicResource Bg}" Margin="0"
              ToolTipService.ShowOnDisabled="True"/>
      <Button Grid.Column="1" Style="{DynamicResource Btn}" Margin="8,0,0,0"/>
    </Grid>
    <TextBlock DockPanel.Dock="Bottom" FontSize="13" Margin="0,10,0,0" TextWrapping="Wrap"/>
    <StackPanel>
      <DockPanel>
        <Viewbox DockPanel.Dock="Left" Width="26" Height="26" Margin="0,0,13,0"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
        <StackPanel VerticalAlignment="Center">
          <TextBlock FontSize="15" FontWeight="SemiBold" TextWrapping="Wrap"/>
          <TextBlock FontSize="13" Foreground="{DynamicResource Muted}" TextWrapping="Wrap"/>
        </StackPanel>
      </DockPanel>
      <StackPanel Orientation="Horizontal" Margin="0,10,0,0" Height="24"/>
    </StackPanel>
  </DockPanel>
</Border>
'@

$PresetRowXaml = @'
<Border BorderBrush="{DynamicResource Line}">
  <CheckBox Margin="16,0" MinHeight="42">
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <Border Margin="1,0,13,0"/>
      <TextBlock Grid.Column="1" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,4"/>
      <TextBlock Grid.Column="2" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Center" Margin="12,0,0,0"/>
    </Grid>
  </CheckBox>
</Border>
'@

$PresetPickXaml = @'
<Border>
  <DockPanel MinHeight="34">
    <Button DockPanel.Dock="Right"/>
    <Border DockPanel.Dock="Left" Margin="0,0,10,0" VerticalAlignment="Center"/>
    <TextBlock VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,3,4,3"/>
  </DockPanel>
</Border>
'@

# --- shared ------------------------------------------------------------------

function Get-KindTitle {
    param([string] $Kind)
    switch ($Kind) { 'apps' { Get-Text 'Apps' } 'tweaks' { Get-Text 'System tweaks' } 'scripts' { Get-Text 'Scripts' } }
}

function Get-PresetSum {
    # "10 apps, 8 tweaks"
    param([hashtable] $Preset)
    $parts = foreach ($kind in $PresetKinds) {
        $n = @(Get-PresetIds $Preset $kind).Count
        if ($n) { Get-CountText $n $kind.TrimEnd('s') }
    }
    $parts -join ', '
}

function Set-PresetIcon {
    # The icon of an app, or the sign of a tweak or script. -Area says when it is
    # gone again: icons of programs are read later, see Update-PresetIcons.
    param($Border, [string] $Kind, $Item, [double] $Size, [string] $Area)
    if ($Kind -eq 'apps' -and $Item) {
        Set-IconHost $Border $Item $Size
        [void]$Ui.PresetIcons[$Area].Add(@{ Border = $Border; Item = $Item; Size = $Size })
        return
    }
    $Border.Width = $Border.Height = $Size
    $Border.Child = New-Glyph $(if ($Kind -eq 'tweaks') { 'options' } elseif ($Kind -eq 'scripts') { 'window-console' } else { 'apps' }) 'Muted' ($Size - 2)
}

function Update-PresetIcons {
    param([string] $Source)
    if (-not $Ui.PresetIcons) { return }
    foreach ($list in @($Ui.PresetIcons.Values)) {
        foreach ($entry in $list) { if ([string]$entry.Item['iconSource'] -ceq $Source) { Set-IconHost $entry.Border $entry.Item $entry.Size } }
    }
}

function Update-PresetPages {
    # After anything the open page shows may have changed.
    if (-not $Ui.PresetGrid) { return }
    if ($Ui.Page -eq 'presets') { Update-PresetPage } elseif ($Ui.Page -eq 'preset-edit') { Update-PresetEditor }
}

function Test-PcKnown {
    # Whether the scan of the apps and the look at the tweaks are done.
    -not @($Toolbox.Manifest.apps | Where-Object { $_ -and -not $_.ContainsKey('installed') }).Count -and
    -not @($Toolbox.Manifest.tweaks | Where-Object { $_ -and -not ($Ui.TweakStates -and $Ui.TweakStates.ContainsKey([string]$_.id)) }).Count
}

function Convert-PresetError {
    # The sentences of 58-Lists.ps1 in the window's language, others as they are.
    param([string] $Text)
    switch -Regex ($Text) {
        '^the file is larger than 1 MB'  { return Get-Text 'the file is larger than 1 MB, not a Toolbox list' }
        '^the file is not valid JSON$'   { return Get-Text 'the file is not valid JSON' }
        '^the file is not a Toolbox list$' { return Get-Text 'the file is not a Toolbox list' }
        '^"name" must be text$'         { return Get-Text '"name" must be text' }
        '^"(apps|tweaks|scripts)" must be a list of ids$' { return Get-Text '"{0}" must be a list of ids' $Matches[1] }
        '^file not found'                { return Get-Text 'the file was not found' }
        '^unsupported list schema'       { return Get-Text 'unsupported list schema, expected "schema": 1' }
        '^There can be no more than 100' { return Get-Text 'There can be no more than 100 own presets' }
        '^Your presets are too big'      { return Get-Text 'Your presets are too big for one file' }
        '^The file with your presets'    { return Get-Text 'The file with your presets cannot be read now' }
    }
    Get-ShownText $Text 300
}

# --- page --------------------------------------------------------------------

function Get-Preset {
    param([string] $Id)
    $Ui.Presets | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
}

function Get-PresetOffer {
    # The steps the preset would add to the plan now, without what is in -Off.
    param([hashtable] $Preset, [hashtable] $Off = @{})
    if (-not $Toolbox.Manifest) { return }
    (Get-PresetSteps -Preset $Preset -Manifest $Toolbox.Manifest -TweakStates $Ui.TweakStates -Reinstall:(Test-ReinstallLists)).Steps | Where-Object {
        $_ -and -not $Off[(Get-PlanKey $_)] -and -not (Test-StepAction $Ui.PlanSteps[(Get-PlanKey $_)] (Get-StepAction $_))
    }
}

function Get-PresetStatusText {
    param([hashtable] $Preset, [hashtable] $Status)
    if ($Status.Unknown) { Get-Text '{0} of {1} unknown' $Status.Unknown $Status.Total }
    elseif (-not $Status.Known) { Get-Text 'Checking' }
    elseif ($Status.Missing) { Get-Text '{0} of {1} missing' $Status.Missing $Status.Total }
    elseif ($Preset.Scripts.Count) { Get-Text 'Only scripts are left to run' }
    else { Get-Text 'Everything is in place' }
}

function Get-PresetReason {
    # Why nothing of the preset can join the plan, or ''.
    param([hashtable] $Preset, [object[]] $Offer)
    if ($Ui.Running) { return Get-Text 'A run is in progress.' }
    if (@($Offer | Where-Object { $_ }).Count) { return '' }
    if ($Toolbox.Manifest -and @((Get-PresetSteps -Preset $Preset -Manifest $Toolbox.Manifest -TweakStates $Ui.TweakStates -Reinstall:(Test-ReinstallLists)).Steps).Count) {
        return Get-Text 'What is missing is in the plan already.'
    }
    if ((Get-PresetStatus $Preset).Missing) { Get-Text 'What is missing cannot be installed from this catalog.' }
    else { Get-Text 'Everything is in place' }
}

function New-PresetCard {
    param([hashtable] $Preset, $Root)
    $dock = $Root.Child.Children
    $buttons = $dock[0].Children
    $head = $dock[2].Children[0].Children
    $card = @{ Id = $Preset.Id; Root = $Root; Add = $buttons[0]; Open = $buttons[1]; Status = $dock[1] }
    Set-Glyph $head[0].Child.Children[0] $Preset.Icon 'Acc'
    $head[1].Children[0].Text = $Preset.Name
    $sum = Get-PresetSum $Preset
    $head[1].Children[1].Text = if ($Preset.Own) { Get-Text 'Yours, {0}' $sum } else { $sum }
    $icons = $dock[2].Children[1].Children
    foreach ($id in $Preset.Apps | Select-Object -First 6) {
        $border = New-Object Windows.Controls.Border
        $border.Margin = '0,0,7,0'
        Set-PresetIcon $border 'apps' (Get-CatalogEntry 'apps' $id) 22 'cards'
        [void]$icons.Add($border)
    }
    $more = @(Get-PresetIds $Preset 'apps').Count - [Math]::Min(6, $Preset.Apps.Count)
    if ($more) {
        $text = New-Text "+$more" 13 'Muted'
        $text.VerticalAlignment = 'Center'
        [void]$icons.Add($text)
    }
    $card.Add.Tag = "add|$($Preset.Id)"
    $card.Open.Tag = "open|$($Preset.Id)"
    $card.Open.Content = Get-Text 'Contents'
    [Windows.Automation.AutomationProperties]::SetName($card.Open, "$($card.Open.Content): $($Preset.Name)")
    $card
}

function Set-PresetCard {
    # What changes while the page is open.
    param([hashtable] $Card, [hashtable] $Preset)
    $status = Get-PresetStatus $Preset
    $Card.Status.Text = Get-PresetStatusText $Preset $status
    $offer = @(Get-PresetOffer $Preset)
    $reason = Get-PresetReason $Preset $offer
    $Card.Add.Content = if ($reason -eq (Get-Text 'What is missing is in the plan already.')) { Get-Text 'In plan' } else { Get-Text 'Add to plan' }
    $Card.Add.IsEnabled = -not $reason
    $Card.Add.ToolTip = if ($reason) { $reason }
    [Windows.Automation.AutomationProperties]::SetName($Card.Add, "$($Card.Add.Content): $($Preset.Name)")
    [Windows.Automation.AutomationProperties]::SetHelpText($Card.Add, $(if ($reason) { $reason } else { $Card.Status.Text }))
    $open = $Ui.PresetOpen -eq $Card.Id
    $Card.Root.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, $(if ($open) { 'Acc' } else { 'Line' }))
}

function Update-PresetPage {
    $Ui.Presets = @(Get-AllPresets)
    # New cards only when what they are made of has changed: the keyboard stays.
    $look = (@($TextState.Language) + @(foreach ($preset in $Ui.Presets) {
        $preset.Id, $preset.Name, $preset.Icon
        foreach ($kind in $PresetKinds) { (Get-PresetIds $preset $kind) -join ' ' }
        foreach ($id in $preset.Apps | Select-Object -First 6) { (Get-CatalogEntry 'apps' $id)['iconSource'] }
    })) -join "`n"
    if ($look -cne $Ui.PresetLook) {
        $Ui.PresetLook = $look
        $focused = if ($Ui.PresetGrid.IsKeyboardFocusWithin) { [string][Windows.Input.Keyboard]::FocusedElement.Tag }
        $Ui.PresetIcons.cards = New-Object Collections.ArrayList
        $Ui.PresetGrid.Children.Clear()
        $parsed = Read-RowXaml $PresetCardXaml $Ui.Presets.Count
        $Ui.PresetCards = @(foreach ($preset in $Ui.Presets) {
            $root = $parsed.Children[0]
            $parsed.Children.RemoveAt(0)
            [void]$Ui.PresetGrid.Children.Add($root)
            New-PresetCard $preset $root
        })
        $Ui.PresetColumns = 0
        Set-PresetLayout
        if ($focused) { Set-PresetFocus ($focused -split '\|')[1] }
    }
    for ($i = 0; $i -lt $Ui.Presets.Count; $i++) { Set-PresetCard $Ui.PresetCards[$i] $Ui.Presets[$i] }
    $Ui.PresetEmpty.Visibility = if ($Ui.Presets.Count) { 'Collapsed' } else { 'Visible' }
    $Ui.BtnPresetImport.IsEnabled = -not $Ui.Running
    $Ui.BtnPresetPc.IsEnabled = Test-PcKnown
    $Ui.BtnPresetPc.ToolTip = if ($Ui.BtnPresetPc.IsEnabled) { Get-Text 'What is installed and which tweaks are on. Nothing is saved yet.' } else { Get-Text 'Checking' }
    Update-PresetError
    if ($Ui.PresetOpen) { if (Get-Preset $Ui.PresetOpen) { Update-PresetPanel } else { Close-Preset } }
}

function Set-PresetLayout {
    # As many columns as fit. The panel stands beside the cards, or on top of them
    # when there is no room; the keyboard then does not go to what it covers.
    if (-not $Ui.PresetPane) { return }
    $room = $Ui.Width - $Ui.NavColumn.Width.Value
    $over = $room -lt 950
    [Windows.Controls.Grid]::SetColumn($Ui.PresetPane, [int](-not $over))
    [Windows.Controls.Grid]::SetColumnSpan($Ui.PresetPane, $(if ($over) { 2 } else { 1 }))
    [Windows.Input.KeyboardNavigation]::SetTabNavigation($Ui.PresetScroll, $(if ($over -and $Ui.PresetOpen) { 'None' } else { 'Continue' }))
    if ($Ui.PresetOpen -and -not $over) { $room -= $Ui.PresetPane.Width }
    # Without the margins and the scroll bar; a card needs about 290.
    $columns = [int][Math]::Max(1, [Math]::Floor(($room - 43) / 304))
    if ($columns -eq $Ui.PresetColumns) { return }
    $Ui.PresetColumns = $columns
    $grid = $Ui.PresetGrid
    $grid.ColumnDefinitions.Clear()
    $grid.RowDefinitions.Clear()
    for ($i = 0; $i -lt $columns; $i++) { $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition)) }
    for ($i = 0; $i -lt $grid.Children.Count; $i++) {
        $row = [int][Math]::Floor($i / $columns)
        if ($row -ge $grid.RowDefinitions.Count) {
            $definition = New-Object Windows.Controls.RowDefinition
            $definition.Height = [Windows.GridLength]::Auto
            $grid.RowDefinitions.Add($definition)
        }
        [Windows.Controls.Grid]::SetRow($grid.Children[$i], $row)
        [Windows.Controls.Grid]::SetColumn($grid.Children[$i], $i % $columns)
    }
}

function Set-PresetFocus {
    # To "Contents" of a card, or to the page when it is gone.
    param([string] $Id)
    if ($Ui.Page -ne 'presets') { return }
    $Ui.Tabs.UpdateLayout()
    $card = @($Ui.PresetCards | Where-Object { $_.Id -eq $Id })[0]
    if ($card) { [void]$card.Open.Focus() } else { [void]$Ui.PresetScroll.Focus() }
}

function Set-PresetError {
    param([string] $Text)
    $Ui.PresetError = $Text
    Update-PresetError
    if ($Text) { $Ui.PresetScroll.ScrollToTop() }
}

function Update-PresetError {
    $text = if ($Ui.PresetError) { $Ui.PresetError } else {
        switch ((Read-OwnPresets).Problem) {
            'damaged'    { Get-Text 'The file with your presets is damaged. It is kept aside when you save a new one.' }
            'unreadable' { Get-Text 'The file with your presets cannot be read now' }
        }
    }
    $Ui.PresetErrorText.Text = $text
    $Ui.PresetErrorBox.Visibility = if ($text) { 'Visible' } else { 'Collapsed' }
}

function Add-PresetToPlan {
    # What was unticked in the panel only counts for its own button.
    param([string] $Id, [hashtable] $Off = @{})
    if (-not $Ui.Presets) { $Ui.Presets = @(Get-AllPresets) }
    $preset = Get-Preset $Id
    if (-not $preset -or $Ui.Running) { return }
    $list = @{}
    foreach ($kind in $PresetKinds) { $list[$kind] = @($preset[$kind] | Where-Object { -not $Off["${kind}:$_"] }) }
    Close-Preset
    Add-ListToPlan -List $list -Name $preset.Name -Shown $preset.Name -Unknown $preset.Unknown.Count
    Set-PlanFocus
}

# --- panel -------------------------------------------------------------------

function Open-Preset {
    # The panel with the contents; the open one closes it again. For other pages too.
    param([string] $Id)
    if ($Ui.PresetOpen -eq $Id) { Close-Preset; return }
    Show-Page 'presets'
    $Ui.Presets = @(Get-AllPresets)
    if ($Ui.Page -ne 'presets' -or -not (Get-Preset $Id)) { return }
    $Ui.PresetOpen = $Id
    $Ui.PresetOff = @{}
    $Ui.PresetPane.Visibility = 'Visible'
    Set-PresetLayout
    Update-PresetPage
    $Ui.Tabs.UpdateLayout()
    [void]$Ui.PresetPanel.Children[0].Children[0].Focus()
}

function Close-Preset {
    if (-not $Ui.PresetOpen) { return }
    $id = $Ui.PresetOpen
    $focus = $Ui.PresetPane.IsKeyboardFocusWithin
    $Ui.PresetOpen = $null
    $Ui.PresetPane.Visibility = 'Collapsed'
    $Ui.PresetPanel.Children.Clear()
    Set-PresetLayout
    foreach ($card in $Ui.PresetCards) { if ($card.Id -eq $id) { $card.Root.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty, 'Line') } }
    if ($focus) { Set-PresetFocus $id }
}

function Get-PresetLines {
    # -> @{ Key; Name; Text; Can; On } of everything in the open preset.
    param([hashtable] $Preset)
    foreach ($kind in $PresetKinds) {
        foreach ($id in Get-PresetIds $Preset $kind) {
            $item = Get-CatalogEntry $kind $id
            $line = @{ Key = "${kind}:$id"; Name = $id; Text = Get-Text 'Not in this catalog'; Can = $false; On = $false }
            if (-not $item) { $line; continue }
            $line.Name = Get-EntryName $item
            $there = $false
            switch ($kind) {
                'apps' {
                    $info = Get-AppInfo $item
                    # Installed ones can be chosen too when they are installed again.
                    $there = $info.Installed -and -not (Test-ReinstallLists)
                    $line.Text = if ($info.Installed) { Get-Text 'Installed' } else { $info.State }
                    $line.Can = -not $there -and @($item['install'] | Where-Object { $_ }).Count
                }
                'tweaks' {
                    $there = (Get-TweakStateName $id) -eq 'on'
                    $line.Text = Get-TweakStateWord $item
                    $line.Can = -not $there
                }
                'scripts' { $line.Text = Get-Text 'Script'; $line.Can = $true }
            }
            $step = $Ui.PlanSteps[$line.Key]
            if ($line.Can -and $step -and $step.Kind -in 'install', 'tweak', 'script') { $there = $true; $line.Can = $false; $line.Text = Get-Text 'In plan' }
            $line.On = $there -or ($line.Can -and -not $Ui.PresetOff[$line.Key])
            $line
        }
    }
}

function Update-PresetPanel {
    $preset = Get-Preset $Ui.PresetOpen
    if (-not $preset) { return }
    $panel = $Ui.PresetPanel
    $focused = if ($Ui.PresetPane.IsKeyboardFocusWithin) { [string][Windows.Input.Keyboard]::FocusedElement.Tag }
    $panel.Children.Clear()
    $head = New-Object Windows.Controls.DockPanel
    $head.Margin = '0,0,0,10'
    $close = New-IconButton (New-Object Windows.Controls.Button) 'close' (Get-Text 'Close') 'dismiss' 'Muted'
    [Windows.Controls.DockPanel]::SetDock($close, 'Right')
    [void]$head.Children.Add($close)
    $names = New-Object Windows.Controls.StackPanel
    $title = New-Text $preset.Name 18
    $title.FontWeight = 'SemiBold'
    [void]$names.Children.Add($title)
    [void]$names.Children.Add((New-Text (Get-Text 'Untick what you do not want. This changes only what is added now.') 13 'Muted'))
    [void]$head.Children.Add($names)
    [void]$panel.Children.Add($head)
    foreach ($entry in @(Get-PresetLines $preset)) {
        $row = New-Object Windows.Controls.DockPanel
        $row.MinHeight = 34
        $state = New-Text $entry.Text 13 'Muted'
        $state.MaxWidth = 120
        $state.TextAlignment = 'Right'
        $state.VerticalAlignment = 'Center'
        $state.Margin = '10,0,0,0'
        [Windows.Controls.DockPanel]::SetDock($state, 'Right')
        [void]$row.Children.Add($state)
        $box = New-Object Windows.Controls.CheckBox
        $box.Content = New-Text $entry.Name
        $box.Tag = $entry.Key
        $box.IsChecked = $entry.On
        $box.IsEnabled = $entry.Can -and -not $Ui.Running
        [Windows.Automation.AutomationProperties]::SetName($box, "$($entry.Name), $($entry.Text)")
        [void]$row.Children.Add($box)
        [void]$panel.Children.Add($row)
    }
    [Windows.Automation.AutomationProperties]::SetName($Ui.PresetPane, $preset.Name)

    $Ui.PresetMore.Children.Clear()
    foreach ($entry in @(
        if ($preset.Own) { , @('edit', (Get-Text 'Edit')); , @('delete', (Get-Text 'Delete')) } else { , @('copy', (Get-Text 'Duplicate')) }
        , @('export', (Get-Text 'Export')))) {
        $button = New-Object Windows.Controls.Button
        $button.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'Btn')
        $button.Padding = '6,0'
        $button.Margin = '3,0'
        $button.Tag = $entry[0]
        $button.Content = $entry[1]
        $button.IsEnabled = $entry[0] -ne 'delete' -or -not $Ui.Running
        [Windows.Automation.AutomationProperties]::SetName($button, "$($entry[1]): $($preset.Name)")
        [void]$Ui.PresetMore.Children.Add($button)
    }
    Update-PresetAdd
    if ($null -eq $focused) { return }
    $Ui.PresetPane.UpdateLayout()
    $same = @(@($panel.Children | Select-Object -Skip 1 | ForEach-Object { $_.Children[1] }) + @($Ui.PresetMore.Children) + $Ui.BtnPresetAdd |
        Where-Object { $_.Tag -eq $focused -and $_.IsEnabled })[0]
    if ($same) { [void]$same.Focus() } else { [void]$close.Focus() }
}

function Update-PresetAdd {
    $preset = Get-Preset $Ui.PresetOpen
    $offer = @(Get-PresetOffer $preset)
    $reason = Get-PresetReason $preset $offer
    if (-not $reason -and -not @(Get-PresetOffer $preset $Ui.PresetOff).Count) { $reason = Get-Text 'Nothing is ticked.' }
    $Ui.BtnPresetAdd.IsEnabled = -not $reason
    $Ui.PresetAddNote.Text = $reason
    $Ui.PresetAddNote.Visibility = if ($reason) { 'Visible' } else { 'Collapsed' }
    [Windows.Automation.AutomationProperties]::SetName($Ui.BtnPresetAdd, "$(Get-Text 'Add to plan'): $($preset.Name)")
    [Windows.Automation.AutomationProperties]::SetHelpText($Ui.BtnPresetAdd, $reason)
}

function Invoke-PresetCommand {
    # A button under the contents.
    param([string] $Command)
    $preset = Get-Preset $Ui.PresetOpen
    if (-not $preset) { return }
    switch ($Command) {
        'edit'   { Open-PresetEditor $preset }
        'export' { Start-PresetExport $preset }
        'copy' {
            $copy = $preset.Clone()
            $copy.Id = ''
            $copy.Name = $copy.Name.Substring(0, [Math]::Min(58, $copy.Name.Length)) + ' 2'
            Open-PresetEditor $copy
        }
        'delete' {
            if ($Ui.Running) { return }
            $Ui.PlanAsk = @{ Kind = 'preset-delete'; Id = $preset.Id; Name = $preset.Name; From = [Windows.Input.Keyboard]::FocusedElement }
            Update-PlanAsk
            [void]$Ui.BtnAskKeep.Focus()
        }
    }
}

# --- questions in the strip --------------------------------------------------

function Set-PresetAsk {
    param([hashtable] $Ask)
    if ($Ask.Kind -eq 'preset-delete') {
        $Ui.PlanAskText.Text = (Get-Text 'Delete {0}?' $Ask.Name) + ' ' + (Get-Text 'What it brought to this PC stays.')
        $Ui.BtnAskDrop.Content = Get-Text 'Delete'
        return
    }
    $Ui.PlanAskText.Text = Get-Text 'The changes of this preset are not saved.'
    $Ui.BtnAskKeep.Content = Get-Text 'Keep editing'
    $Ui.BtnAskDrop.Content = Get-Text 'Discard changes'
}

function Complete-PresetAsk {
    # The question was answered with yes.
    param([hashtable] $Ask)
    $Ui.PlanAsk = $null
    Update-PlanAsk
    if ($Ask.Kind -eq 'preset-leave') {
        $Ui.PresetEdit = $null
        if ($Ask.Target -eq 'close') { $Ui.Window.Close(); return }
        Show-Page $Ask.Target
        if ($Ask.Target -eq 'presets') { Set-PresetFocus $Ask.Id }
        return
    }
    if ($Ui.Running) { return }
    try {
        Remove-OwnPreset $Ask.Id
        Set-PresetError ''
        Add-LogLine 'info' "Preset deleted: $($Ask.Name)"
    } catch { Set-PresetError (Get-Text '{0} was not deleted: {1}' $Ask.Name (Convert-PresetError $_.Exception.Message)) }
    Update-PresetPage
    Set-PresetFocus $Ui.PresetOpen
}

function Request-PresetLeave {
    param([string] $Target)
    $from = [Windows.Input.Keyboard]::FocusedElement
    $Ui.PlanAsk = @{ Kind = 'preset-leave'; Target = $Target; Id = $Ui.PresetEdit.Id; From = $from }
    # The navigation is no place to go back to: the editor is what stays.
    if (-not ($from -is [Windows.UIElement] -and $from.IsDescendantOf($Ui.Tabs))) { $Ui.PlanAsk.From = $Ui.EditName }
    Update-PlanAsk
    $Ui.AskBox.UpdateLayout()
    [void]$Ui.BtnAskKeep.Focus()
}

function Test-PageHeld {
    <#  Called when another page is about to be shown, whatever asked for it.
        -> $true when the editor stays because of changes that are not saved. #>
    $page = Get-CurrentPage
    if ($page -eq 'preset-edit') {
        if ($Ui.PresetEdit) { return $false }
        # Ctrl+Tab goes through all pages: past the closed editor, either way.
        $at = [Array]::IndexOf($PageNames, 'preset-edit')
        $next = if ($Ui.Page -eq $PageNames[$at - 1]) { $PageNames[($at + 1) % $PageNames.Count] } else { 'presets' }
        Show-Page $next
        return $true
    }
    if ($Ui.Page -ne 'preset-edit' -or -not (Test-PresetDirty)) { return $false }
    $Ui.Tabs.SelectedIndex = [Array]::IndexOf($PageNames, 'preset-edit')
    Request-PresetLeave $page
    $true
}

# --- import and export -------------------------------------------------------

function Import-Preset {
    # A list file opens in the editor. Nothing is saved or run.
    param([string] $Path)
    if ($Ui.Running) { return }
    $catalog = if ($Toolbox.Manifest) { $Toolbox.Manifest } else { @{} }
    try { $list = Read-ListFile -Path $Path -Catalog $catalog }
    catch {
        Add-LogLine 'err' "Import failed: $($_.Exception.Message)"
        Set-PresetError (Get-Text 'The file was not imported: {0}' (Convert-PresetError $_.Exception.Message))
        return
    }
    Set-PresetError ''
    $name = if ($list.Name) { $list.Name } else { [IO.Path]::GetFileNameWithoutExtension($Path) }
    $preset = @{ Id = ''; Name = ConvertTo-PresetName $name; Unknown = @() }
    $lost = 0
    foreach ($kind in $PresetKinds) {
        $unknown = @($list.UnknownIds[$kind] | Where-Object { Test-PresetItemId $_ } | ForEach-Object { "${kind}:$_" })
        $lost += $list.UnknownIds[$kind].Count - $unknown.Count
        $preset[$kind] = @($list[$kind] | Where-Object { Test-PresetItemId $_ } | Select-Object -First $PresetIdMost)
        $preset.Unknown += @($unknown | Select-Object -First ($PresetIdMost - $preset[$kind].Count))
    }
    if ($lost) { Add-LogLine 'warn' "$lost entries of the list are not ids and were left out." }
    Open-PresetEditor $preset
}

function Start-PresetImport {
    $dialog = New-ListDialog 'OpenFileDialog'
    if ($dialog.ShowDialog($Ui.Window)) { Import-Preset $dialog.FileName }
}

function Export-Preset {
    param([hashtable] $Preset, [string] $Path)
    try {
        Write-ListFile -Path $Path -Name $Preset.Name -Apps @(Get-PresetIds $Preset 'apps') -Tweaks @(Get-PresetIds $Preset 'tweaks') `
            -Scripts @(Get-PresetIds $Preset 'scripts')
        Set-PresetError ''
        Add-LogLine 'ok' "Saved the preset '$($Preset.Name)' to $Path"
    } catch {
        Add-LogLine 'err' "Export failed: $($_.Exception.Message)"
        Set-PresetError (Get-Text 'It was not saved: {0}' (Convert-PresetError $_.Exception.Message))
    }
}

function Start-PresetExport {
    param([hashtable] $Preset)
    $dialog = New-ListDialog 'SaveFileDialog'
    $name = ($Preset.Name -replace '[\\/:*?"<>|]', ' ').Trim(' .')
    $dialog.FileName = $(if ($name) { $name } else { 'toolbox-list' }) + '.json'
    if ($dialog.ShowDialog($Ui.Window)) { Export-Preset $Preset $dialog.FileName }
}

# --- editor ------------------------------------------------------------------

function Open-PresetEditor {
    # -Preset as Get-AllPresets gives them. One without an id is saved as a new one.
    param([hashtable] $Preset = @{ Id = ''; Name = '' })
    if ($Ui.Page -eq 'preset-edit' -and (Test-PresetDirty)) { return }
    $edit = @{ Id = [string]$Preset.Id; Tab = 'apps'; Ids = @{}; Picks = @{}; Rows = @(); Look = ''; Error = '' }
    foreach ($kind in $PresetKinds) { $edit.Ids[$kind] = [Collections.Generic.List[string]]@(Get-PresetIds $Preset $kind) }
    $Ui.PresetEdit = $null   # so that filling the fields is no change
    Close-Preset
    $Ui.EditName.Text = $Preset.Name
    $Ui.EditFilter.Text = ''
    $Ui.EditChosen.Children.Clear()
    $Ui.PresetIcons.chosen = New-Object Collections.ArrayList
    $Ui.EditTabApps.IsChecked = $true
    $Ui.PresetEdit = $edit
    $edit.Start = Get-EditLook
    Show-Page 'preset-edit'
    $Ui.EditScroll.ScrollToTop()
    $Ui.Tabs.UpdateLayout()
    [void]$Ui.EditName.Focus()
    $Ui.EditName.SelectAll()
}

function Get-EditLook {
    # What the editor holds, whatever the order of ticking.
    (@($Ui.EditName.Text) + @(foreach ($kind in $PresetKinds) { ($Ui.PresetEdit.Ids[$kind] | Sort-Object) -join ' ' })) -join "`n"
}

function Test-PresetDirty { [bool]$Ui.PresetEdit -and (Get-EditLook) -cne $Ui.PresetEdit.Start }

function Get-EditItems {
    # What the open tab offers: no apps that can only be removed.
    param([string] $Kind)
    @($Toolbox.Manifest.$Kind | Where-Object {
        $_ -and ($Kind -ne 'apps' -or (-not (Test-Debloat $_) -and @($_['install'] | Where-Object { $_ }).Count))
    })
}

function Get-EditNote {
    param([string] $Kind, [hashtable] $Item)
    if ($Kind -eq 'apps' -and (Test-PlanAppPresent $Item)) { (Get-Text 'Installed').ToLower() }
    elseif ($Kind -eq 'apps' -and (Test-InstalledUnknown $Item)) { (Get-Text 'Unknown').ToLower() }
    elseif ($Kind -eq 'tweaks' -and (Get-TweakStateName ([string]$Item['id'])) -eq 'on') { (Get-Text 'On').ToLower() }
}

function Update-EditRows {
    # The list of the open tab, made again only when what it says has changed.
    $edit = $Ui.PresetEdit
    $kind = $edit.Tab
    $items = @(Get-EditItems $kind)
    $look = (@($kind, $TextState.Language) + @(foreach ($item in $items) { "$($item['id'])$(Get-EditNote $kind $item)$($item['iconSource'])" })) -join '|'
    if ($look -ceq $edit.Look) { return }
    $focused = if ($Ui.EditRows.IsKeyboardFocusWithin) { [Windows.Input.Keyboard]::FocusedElement.Tag }
    $edit.Look = $look
    $Ui.PresetIcons.rows = New-Object Collections.ArrayList
    $Ui.EditRows.Children.Clear()
    $parsed = Read-RowXaml $PresetRowXaml $items.Count
    $applying = $Ui.Applying
    $Ui.Applying = $true
    $edit.Rows = @(foreach ($item in $items) {
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $box = $root.Child
        $cells = $box.Content.Children
        $id = [string]$item['id']
        $name = Get-EntryName $item
        $note = Get-EditNote $kind $item
        if ($kind -eq 'apps') { Set-PresetIcon $cells[0] $kind $item 22 'rows' } else { $cells[0].Visibility = 'Collapsed' }
        $cells[1].Text = $name
        $cells[2].Text = $note
        $box.Tag = $id
        $box.IsChecked = $edit.Ids[$kind].Contains($id)
        [Windows.Automation.AutomationProperties]::SetName($box, $(if ($note) { "$name, $note" } else { $name }))
        [void]$Ui.EditRows.Children.Add($root)
        @{ Id = $id; Root = $root; Box = $box; Name = $name; Haystack = Get-SearchText $item }
    })
    $Ui.Applying = $applying
    Set-PanelOrder $Ui.EditRows.Children @($edit.Rows | ForEach-Object { $_.Root }) @($edit.Rows | ForEach-Object { Get-NameKey $_.Name }) $false
    Set-EditFilter
    if ($focused) { foreach ($row in $edit.Rows) { if ($row.Id -eq $focused) { $Ui.EditRows.UpdateLayout(); [void]$row.Box.Focus() } } }
}

function Set-EditFilter {
    $needle = $Ui.EditFilter.Text.Trim().ToLower()
    $Ui.EditFilterHint.Visibility = if ($Ui.EditFilter.Text) { 'Collapsed' } else { 'Visible' }
    if (-not $Ui.PresetEdit) { return }
    foreach ($row in $Ui.PresetEdit.Rows) { $row.Root.Visibility = if (-not $needle -or $row.Haystack.Contains($needle)) { 'Visible' } else { 'Collapsed' } }
    $shown = 0
    foreach ($root in $Ui.EditRows.Children) {
        if ($root.Visibility -eq 'Visible') { $root.BorderThickness = [Windows.Thickness]::new(0, [int]($shown -gt 0), 0, 0); $shown++ }
    }
    $Ui.EditNone.Text = if ($needle) { Get-Text 'Nothing matches the search or filter.' } else { Get-Text 'The catalog has nothing here.' }
    $Ui.EditNone.Visibility = if ($shown) { 'Collapsed' } else { 'Visible' }
}

function New-EditPick {
    # A row of the contents on the right. An id the catalog does not have stays as it is.
    param([string] $Kind, [string] $Id, $Root)
    $item = Get-CatalogEntry $Kind $Id
    $name = if ($item) { Get-EntryName $item } else { $Id }
    $cells = $Root.Child.Children
    Set-PresetIcon $cells[1] $Kind $item 20 'chosen'
    $cells[2].Inlines.Add((New-Object Windows.Documents.Run($name)))
    if (-not $item) {
        $run = New-Object Windows.Documents.Run("  $(Get-Text 'Not in this catalog')")
        $run.FontSize = 12
        Set-ColourKey $run 'Amber'
        $cells[2].Inlines.Add($run)
    }
    $button = New-IconButton $cells[0] "${Kind}:$Id" (Get-Text 'Remove {0}' $name) 'dismiss' 'Muted'
    $button.Content.Width = $button.Content.Height = 13
    $button.VerticalAlignment = 'Center'
    $Root
}

function Update-EditPicks {
    $edit = $Ui.PresetEdit
    if ($edit.Language -cne $TextState.Language) {
        $edit.Language = $TextState.Language
        $edit.Picks = @{}
        $Ui.PresetIcons.chosen = New-Object Collections.ArrayList
    }
    $keys = @(foreach ($kind in $PresetKinds) { foreach ($id in $edit.Ids[$kind]) { "${kind}:$id" } })
    $new = @($keys | Where-Object { -not $edit.Picks[$_] })
    $parsed = Read-RowXaml $PresetPickXaml $new.Count
    foreach ($key in $new) {
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $kind, $id = $key -split ':', 2
        $edit.Picks[$key] = New-EditPick $kind $id $root
    }
    Set-PanelRows $Ui.EditChosen @($keys | ForEach-Object { $edit.Picks[$_] })
}

function Get-EditReason {
    # Why it cannot be saved now, or ''.
    $edit = $Ui.PresetEdit
    if ($Ui.Running) { Get-Text 'A run is in progress.' }
    elseif (-not (ConvertTo-PresetName $Ui.EditName.Text)) { Get-Text 'Give it a name first.' }
    elseif (-not ($edit.Ids.apps.Count + $edit.Ids.tweaks.Count + $edit.Ids.scripts.Count)) { Get-Text 'Tick at least one item first.' }
    else { '' }
}

function Update-EditTexts {
    # Counts, what is wrong and whether it can be saved.
    $edit = $Ui.PresetEdit
    if (-not $edit) { return }
    foreach ($entry in @('EditTabApps', 'apps'), @('EditTabTweaks', 'tweaks'), @('EditTabScripts', 'scripts')) {
        $Ui[$entry[0]].Content = '{0} {1}' -f (Get-KindTitle $entry[1]), $edit.Ids[$entry[1]].Count
    }
    $sum = Get-PresetSum @{ Apps = $edit.Ids.apps; Tweaks = $edit.Ids.tweaks; Scripts = $edit.Ids.scripts }
    $Ui.EditSum.Text = if ($sum) { $sum } else { Get-Text 'Empty so far' }
    $Ui.EditNameHint.Visibility = if ($Ui.EditName.Text) { 'Collapsed' } else { 'Visible' }
    $name = ConvertTo-PresetName $Ui.EditName.Text
    $same = $name -and @($Ui.Presets | Where-Object { $_.Name -eq $name -and $_.Id -ne $edit.Id }).Count
    $Ui.EditNameNote.Visibility = if ($same) { 'Visible' } else { 'Collapsed' }
    $reason = Get-EditReason
    $Ui.BtnEditSave.IsEnabled = -not $reason
    [Windows.Automation.AutomationProperties]::SetHelpText($Ui.BtnEditSave, $reason)
    if ($edit.Error) { $reason = Get-Text 'It was not saved: {0}' (Convert-PresetError $edit.Error) }
    $Ui.EditReason.Text = $reason
    $Ui.EditReason.Visibility = if ($reason) { 'Visible' } else { 'Collapsed' }
    Set-ColourKey $Ui.EditReason $(if ($edit.Error) { 'Red' } else { 'Muted' })
}

function Update-PresetEditor {
    if (-not $Ui.PresetEdit) { return }
    $Ui.Presets = @(Get-AllPresets)   # for the note about the name
    Update-EditRows
    Update-EditPicks
    Set-EditFilter
    Update-EditTexts
}

function Set-EditItem {
    param([string] $Kind, [string] $Id, [bool] $On)
    $ids = $Ui.PresetEdit.Ids[$Kind]
    if ($On -eq $ids.Contains($Id)) { return }
    if ($On) { $ids.Add($Id) } else { [void]$ids.Remove($Id) }
    $Ui.PresetEdit.Error = ''
    Update-EditPicks
    Update-EditTexts
}

function Remove-EditItem {
    # The X in the contents: the keyboard goes on to the next one.
    param([string] $Key)
    $kind, $id = $Key -split ':', 2
    $at = $Ui.EditChosen.Children.IndexOf($Ui.PresetEdit.Picks[$Key])
    $focus = $Ui.EditChosen.IsKeyboardFocusWithin
    Set-EditItem $kind $id $false
    if ($kind -eq $Ui.PresetEdit.Tab) { foreach ($row in $Ui.PresetEdit.Rows) { if ($row.Id -eq $id) { $row.Box.IsChecked = $false } } }
    if (-not $focus) { return }
    $left = $Ui.EditChosen.Children.Count
    if ($left) { $Ui.EditChosen.UpdateLayout(); [void]$Ui.EditChosen.Children[[Math]::Min($at, $left - 1)].Child.Children[0].Focus() }
    else { [void]$Ui.EditFilter.Focus() }
}

function Save-PresetEdit {
    $edit = $Ui.PresetEdit
    if (-not $edit -or (Get-EditReason)) { return }
    $preset = @{ Id = $edit.Id; Name = $Ui.EditName.Text }
    foreach ($kind in $PresetKinds) { $preset[$kind] = @($edit.Ids[$kind]) }
    try { $id = Save-OwnPreset $preset }
    catch {
        $edit.Error = $_.Exception.Message
        Add-LogLine 'err' "The preset was not saved: $($edit.Error)"
        Update-EditTexts
        return
    }
    Add-LogLine 'ok' "Preset saved: $(ConvertTo-PresetName $preset.Name)"
    $Ui.PresetEdit = $null
    Show-Page 'presets'
    Set-PresetFocus $id
}

function Close-PresetEditor {
    # Cancel: asks first when something would be lost.
    if (Test-PresetDirty) { Request-PresetLeave 'presets'; return }
    $id = $Ui.PresetEdit.Id
    $Ui.PresetEdit = $null
    Show-Page 'presets'
    Set-PresetFocus $id
}

# --- events ------------------------------------------------------------------

function Register-PresetEvents {
    $Ui.PresetIcons = @{ cards = New-Object Collections.ArrayList; rows = New-Object Collections.ArrayList; chosen = New-Object Collections.ArrayList }
    $Ui.PresetOff = @{}
    # The menu of the search box has the colours and the language of the window.
    $Ui.EditName.ContextMenu = $Ui.EditFilter.ContextMenu = $Ui.SearchBox.ContextMenu
    $click = [Windows.Controls.Primitives.ButtonBase]::ClickEvent
    $Ui.PresetGrid.AddHandler($click, [Windows.RoutedEventHandler]{
        param($panel, $e)
        $command, $id = [string]$e.OriginalSource.Tag -split '\|', 2
        if ($command -eq 'add') { Add-PresetToPlan $id } elseif ($command -eq 'open') { Open-Preset $id }
    })
    $Ui.PresetPanel.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) if ("$($e.OriginalSource.Tag)" -eq 'close') { Close-Preset } })
    $Ui.PresetMore.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Invoke-PresetCommand ([string]$e.OriginalSource.Tag) })
    $Ui.EditChosen.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) Remove-EditItem ([string]$e.OriginalSource.Tag) })
    # Not Click: screen readers tick a box without one.
    foreach ($toggle in [Windows.Controls.Primitives.ToggleButton]::CheckedEvent,
                        [Windows.Controls.Primitives.ToggleButton]::UncheckedEvent) {
        $Ui.PresetPanel.AddHandler($toggle, [Windows.RoutedEventHandler]{
            param($panel, $e)
            $Ui.PresetOff[[string]$e.OriginalSource.Tag] = -not $e.OriginalSource.IsChecked
            Update-PresetAdd
        })
        $Ui.EditRows.AddHandler($toggle, [Windows.RoutedEventHandler]{
            param($panel, $e)
            if (-not $Ui.Applying -and $Ui.PresetEdit) { Set-EditItem $Ui.PresetEdit.Tab ([string]$e.OriginalSource.Tag) ([bool]$e.OriginalSource.IsChecked) }
        })
    }
    foreach ($name in 'EditTabApps', 'EditTabTweaks', 'EditTabScripts') {
        $Ui[$name].Add_Checked({
            param($chip)
            if (-not $Ui.PresetEdit) { return }
            $Ui.PresetEdit.Tab = [string]$chip.Tag
            Update-EditRows
            $Ui.EditScroll.ScrollToTop()
        })
    }
    $Ui.EditName.Add_TextChanged({ if ($Ui.PresetEdit) { $Ui.PresetEdit.Error = ''; Update-EditTexts } })
    $Ui.EditFilter.Add_TextChanged({ Set-EditFilter })
    $Ui.BtnPresetAdd.Add_Click({    Add-PresetToPlan $Ui.PresetOpen $Ui.PresetOff })
    $Ui.BtnPresetImport.Add_Click({ if (-not $Ui.Running) { Start-PresetImport } })
    $Ui.BtnPresetPc.Add_Click({
        $unsure = @(Get-UnexportableApps $Toolbox.Manifest.apps)
        if ($unsure) { Add-LogLine 'warn' "Left out of the preset, it is not known whether they are installed: $($unsure -join ', ')" }
        Open-PresetEditor (New-PresetFromPc)
    })
    $Ui.BtnPresetNew.Add_Click({    Open-PresetEditor })
    $Ui.BtnEditSave.Add_Click({     Save-PresetEdit })
    $Ui.BtnEditCancel.Add_Click({   Close-PresetEditor })
    $Ui.BtnPlanPreset.Add_Click({     Show-Page 'presets' })
    $Ui.BtnHistoryPresets.Add_Click({ Show-Page 'presets' })
    # It is marked while the editor is open, so it raises no Checked then.
    $Ui.NavPresets.Add_Click({ if ($Ui.Page -eq 'preset-edit' -and -not $Ui.PlanAsk) { Close-PresetEditor } })
    # The question of a run in progress was registered before.
    $Ui.Window.Add_Closing({
        param($control, $e)
        if ($e.Cancel -or $Ui.Page -ne 'preset-edit' -or -not (Test-PresetDirty)) { return }
        $e.Cancel = $true
        if ($Ui.Window.WindowState -eq 'Minimized') { $Ui.Window.WindowState = if ($Ui.WasMaximized) { 'Maximized' } else { 'Normal' } }
        Request-PresetLeave 'close'
    })
    # After the question in the strip, which was registered before.
    $Ui.Window.Add_PreviewKeyDown({
        param($control, $e)
        if ($Ui.Page -eq 'preset-edit') {
            if ($e.Key -eq 'F' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') {
                [void]$Ui.EditFilter.Focus()
                $Ui.EditFilter.SelectAll()
                $e.Handled = $true
            } elseif ($e.Key -eq 'Escape') {
                if ($Ui.EditFilter.IsKeyboardFocused -and $Ui.EditFilter.Text) { $Ui.EditFilter.Text = '' } else { Close-PresetEditor }
                $e.Handled = $true
            }
        } elseif ($e.Key -eq 'Escape' -and $Ui.Page -eq 'presets' -and $Ui.PresetOpen) { Close-Preset; $e.Handled = $true }
    })
}
