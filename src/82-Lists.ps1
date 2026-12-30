# =============================================================================
#  Toolbox :: window lists - apps, system tweaks and scripts
# =============================================================================
# The rows are parsed from XAML, one string per list, which is much faster than
# building every element from PowerShell. $Rows[kind] holds one table per entry:
# .Cb (Tag = the catalog entry), .Root (the row) and its parts.

$TweakGroupOrder  = 'Performance', 'Privacy', 'Explorer', 'Appearance', 'Updates', 'Developer'
$ScriptGroupOrder = 'Maintenance', 'Backup', 'Setup', 'Personal'

$RiskLook = @{ low = 'checkmark-circle', 'Ok'; advanced = 'info', 'Amber'; high = 'warning', 'Red' }

$XamlNamespaces = 'xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"'

$AppRowXaml = @'
<Border Style="{DynamicResource ListRow}">
  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="60"/><ColumnDefinition Width="*"/><ColumnDefinition Width="128"/>
      <ColumnDefinition Width="128"/><ColumnDefinition Width="150"/><ColumnDefinition Width="138"/>
    </Grid.ColumnDefinitions>
    <CheckBox Margin="28,0,0,0" HorizontalAlignment="Left" VerticalAlignment="Center"/>
    <Button Grid.Column="1" Style="{DynamicResource NameButton}">
      <DockPanel>
        <Border DockPanel.Dock="Left" Width="28" Height="28" Margin="0,0,13,0" VerticalAlignment="Center">
          <Image RenderOptions.BitmapScalingMode="HighQuality"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
          <TextBlock FontSize="12" Foreground="{DynamicResource Muted}" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
      </DockPanel>
    </Button>
    <TextBlock Grid.Column="2" Margin="0,0,12,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <TextBlock Grid.Column="3" Margin="0,0,12,0" VerticalAlignment="Center" TextWrapping="Wrap"/>
    <DockPanel Grid.Column="4" VerticalAlignment="Center" Margin="0,0,12,0">
      <Viewbox DockPanel.Dock="Left" Width="15" Height="15" Margin="0,0,7,0"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
      <TextBlock TextTrimming="CharacterEllipsis"/>
    </DockPanel>
    <Button Grid.Column="5" Style="{DynamicResource BtnAdd}" Height="32" Margin="0,0,16,0" HorizontalAlignment="Right" Visibility="Collapsed"/>
  </Grid>
</Border>
'@

$ItemRowXaml = @'
<Border Style="{DynamicResource ItemRow}">
  <StackPanel>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="128"/></Grid.ColumnDefinitions>
      <CheckBox Margin="16,0,0,0" VerticalAlignment="Center"/>
      <ToggleButton Grid.Column="1" Style="{DynamicResource ExpandButton}">
        <Grid>
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="108"/>
            <ColumnDefinition Width="112"/><ColumnDefinition Width="112"/>
          </Grid.ColumnDefinitions>
          <Path Data="M 0,0 L 4,4 L 0,8" Stroke="{DynamicResource Muted}" StrokeThickness="1.3" Width="8" Height="9"
                Margin="0,0,14,0" VerticalAlignment="Center"/>
          <WrapPanel Orientation="Vertical" Grid.Column="1" Margin="0,0,10,0" VerticalAlignment="Center">
            <TextBlock FontWeight="SemiBold" TextWrapping="Wrap"/>
            <TextBlock FontSize="13" TextWrapping="Wrap"/>
          </WrapPanel>
          <DockPanel Grid.Column="2" VerticalAlignment="Center">
            <Viewbox DockPanel.Dock="Left" Width="15" Height="15" Margin="0,0,6,0"><Canvas Width="20" Height="20"><Path/></Canvas></Viewbox>
            <TextBlock FontSize="13" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
          <TextBlock Grid.Column="3" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap"/>
          <TextBlock Grid.Column="4" FontSize="13" VerticalAlignment="Center" TextWrapping="Wrap"/>
        </Grid>
      </ToggleButton>
      <Button Grid.Column="2" Style="{DynamicResource BtnAdd}" Height="32" Margin="0,0,16,0"/>
    </Grid>
  </StackPanel>
</Border>
'@

function Test-Debloat {
    param([hashtable] $Item)
    [string]$Item['category'] -eq 'Debloat'
}

function Get-EntryName {
    param([hashtable] $Item)
    $name = Get-ItemText $Item 'name'
    if ($name) { $name } else { '' + (Get-ItemProp $Item 'id' '?') }
}

function Get-SearchText {
    # Everything a search can find the entry by, in both languages.
    param([hashtable] $Item)
    $category = [string](Get-ItemProp $Item 'category' '')
    $words = @(Get-ItemProp $Item 'name' ''; Get-ItemProp $Item 'id' ''; Get-ItemProp $Item 'description' ''; $category)
    $sk = Get-ItemProp $Item 'sk' $null
    if ($sk -is [hashtable]) { $words += @($sk['name'], $sk['description']) }
    $texts = if ($Toolbox.Manifest) { Get-ItemProp $Toolbox.Manifest 'texts' $null }
    if ($texts -is [hashtable] -and $texts['sk'] -is [hashtable]) { $words += $texts['sk'][$category] }
    ($words -join ' ').ToLower()
}

# --- icons -------------------------------------------------------------------

function Get-IconImage {
    <#  The icon of an app, or nothing. The data comes with the catalog and is
        not trusted: only a small, readable PNG is shown. #>
    param([string] $Id)
    if (-not $Ui.Icons) { $Ui.Icons = @{} }
    if ($Ui.Icons.ContainsKey($Id)) { return $Ui.Icons[$Id] }
    $image = $null
    try {
        $all = if ($Toolbox.Manifest) { Get-ItemProp $Toolbox.Manifest 'icons' $null }
        $data = if ($all -is [hashtable]) { $all[$Id] }
        if ($data -is [string] -and $data.Length -le 44000) {
            $image = ConvertTo-PngImage ([Convert]::FromBase64String($data))
        }
    } catch { $image = $null }
    $Ui.Icons[$Id] = $image
    $image
}

function ConvertTo-PngImage {
    # -> a frozen bitmap, or nothing. The size is in the header: a huge picture
    # is never decoded.
    param([byte[]] $Bytes)
    if ($Bytes.Length -gt 24 -and $Bytes[0] -eq 0x89 -and $Bytes[1] -eq 0x50 -and
        $Bytes[16] -eq 0 -and $Bytes[17] -eq 0 -and $Bytes[18] -le 1 -and
        $Bytes[20] -eq 0 -and $Bytes[21] -eq 0 -and $Bytes[22] -le 1) {
        $stream = [IO.MemoryStream]::new($Bytes)
        $bitmap = [Windows.Media.Imaging.BitmapImage]::new()
        $bitmap.BeginInit()
        $bitmap.CacheOption = 'OnLoad'
        $bitmap.StreamSource = $stream
        $bitmap.EndInit()
        $bitmap.Freeze()
        $stream.Dispose()
        $bitmap
    }
}

function Get-Initials {
    param([string] $Name)
    $letters = $Name -replace '[^\p{L}\p{Nd}]', ''
    $letters.Substring(0, [Math]::Min(2, $letters.Length))
}

function Set-IconHost {
    # Fills a square with the icon, or with initials on a coloured tile.
    param($Border, [hashtable] $Item, [double] $Size)
    $Border.Width = $Size
    $Border.Height = $Size
    $image = Get-ItemIconImage $Item
    if ($image) {
        $picture = $Border.Child
        if ($picture -isnot [Windows.Controls.Image]) {
            $picture = [Windows.Controls.Image]::new()
            [Windows.Media.RenderOptions]::SetBitmapScalingMode($picture, 'HighQuality')
            $Border.Child = $picture
        }
        $picture.Source = $image
        $Border.ClearValue([Windows.Controls.Border]::BackgroundProperty)
        return
    }
    $text = New-Object Windows.Controls.TextBlock
    $text.Text = Get-Initials (Get-EntryName $Item)
    $text.FontSize = [Math]::Round($Size * 0.42)
    $text.FontWeight = 'SemiBold'
    $text.HorizontalAlignment = 'Center'
    $text.VerticalAlignment = 'Center'
    Set-ColourKey $text 'Acc'
    $Border.CornerRadius = New-Object Windows.CornerRadius([Math]::Round($Size / 5))
    $Border.SetResourceReference([Windows.Controls.Border]::BackgroundProperty, 'Sel')
    $Border.Child = $text
}

$GlyphCache = @{}

function Set-Glyph {
    param($Path, [string] $Icon, [string] $Colour)
    if (-not $GlyphCache[$Icon]) { $GlyphCache[$Icon] = [Windows.Media.Geometry]::Parse('F1 ' + $IconData[$Icon]) }
    $Path.Data = $GlyphCache[$Icon]
    $Path.SetResourceReference([Windows.Shapes.Shape]::FillProperty, $Colour)
}

# --- order -------------------------------------------------------------------

function Get-NameKey {
    # Two of these compare, character by character, as the names do in the
    # alphabet of the window's language.
    param([string] $Name)
    $compare = [Globalization.CultureInfo]::GetCultureInfo($TextState.Language).CompareInfo
    [BitConverter]::ToString($compare.GetSortKey($Name, [Globalization.CompareOptions]::IgnoreCase).KeyData)
}

function Set-PanelOrder {
    # Puts the elements into the order of their keys. They are moved, not made
    # again: ticks and opened rows stay as they are.
    param($Children, [object[]] $Elements, [string[]] $Keys, [bool] $Down)
    if (-not $Elements) { return }
    $order = [object[]]$Elements.Clone()
    [Array]::Sort([Array]$Keys.Clone(), [Array]$order, [Collections.IComparer][StringComparer]::OrdinalIgnoreCase)
    if ($Down) { [Array]::Reverse($order) }
    for ($i = 0; $i -lt $order.Count; $i++) {
        $at = $Children.IndexOf($order[$i])
        if ($at -eq $i) { continue }
        $Children.RemoveAt($at)
        $Children.Insert($i, $order[$i])
    }
}

function Get-RowGroups {
    # The cards that hold these rows, each once.
    param([object[]] $List)
    $seen = @{}
    foreach ($row in $List) {
        if (-not $seen[$row.Group.Category]) { $seen[$row.Group.Category] = $true; $row.Group }
    }
}

function Update-ItemOrder {
    # Tweaks and scripts, inside each card. $Rows keeps the order of the English
    # names, so a run does the same in every language.
    param([string] $Kind)
    foreach ($group in @(Get-RowGroups $Rows[$Kind])) {
        $list = @($Rows[$Kind] | Where-Object { $_.Group -eq $group })
        Set-PanelOrder $group.Card.Child.Children @($list | ForEach-Object { $_.Root }) @($list | ForEach-Object { Get-NameKey $_.Title.Text })
    }
}

# --- building ----------------------------------------------------------------

function Read-RowXaml {
    # -> a panel with that many rows.
    param([string] $Row, [int] $Count)
    [Windows.Markup.XamlReader]::Parse("<StackPanel $XamlNamespaces>" + ($Row * $Count) + '</StackPanel>')
}

function Build-AppList {
    param([object[]] $Items, $Panel)
    $sorted = @($Items | Sort-Object { Get-ItemProp $_ 'name' '' })
    $parsed = Read-RowXaml $AppRowXaml $sorted.Count
    $built = @(for ($i = 0; $i -lt $sorted.Count; $i++) {
        $item = $sorted[$i]
        $root = $parsed.Children[0]
        $parsed.Children.RemoveAt(0)
        $cells = $root.Child.Children
        $dock = $cells[1].Content
        $state = $cells[4]
        $row = @{
            Cb = $cells[0]; Root = $root; Grid = $root.Child; Name = $cells[1]; Icon = $dock.Children[0]
            Title = $dock.Children[1].Children[0]; Desc = $dock.Children[1].Children[1]
            Version = $cells[2]; Available = $cells[3]; StateIcon = $state.Children[0].Child.Children[0]; State = $state.Children[1]
            Haystack = $null; Id = [string]$item['id']; IconSource = ''
        }
        $row.Cb.Tag = $item
        $row.Name.Tag = $row.Id
        $row.Act = $cells[5]
        Set-RowText $row
        Set-RowState $row
        [void]$Panel.Children.Add($root)
        $row
    })
    $Rows['apps'] = $built
    Set-PanelOrder $Panel.Children @($built | ForEach-Object { $_.Root }) @($built | ForEach-Object { Get-NameKey $_.Title.Text })
}

function Set-RowIcons {
    # Once the window is up, so that decoding does not hold it back. With
    # -Changed only the rows whose local icon source moved since.
    param([switch] $Changed)
    foreach ($row in $Rows['apps']) {
        $source = [string]$row.Cb.Tag['iconSource']
        if ($Changed -and $source -ceq $row.IconSource) { continue }
        Set-IconHost $row.Icon $row.Cb.Tag 28
        $row.IconSource = $source
    }
}

function New-GroupCard {
    # A heading with the column names, and a card for its rows.
    param([string] $Category, $Panel)
    $head = [Windows.Markup.XamlReader]::Parse(@"
<Grid $XamlNamespaces Margin="0,10,17,8">
  <Grid.ColumnDefinitions>
    <ColumnDefinition Width="*"/><ColumnDefinition Width="108"/><ColumnDefinition Width="112"/><ColumnDefinition Width="112"/>
    <ColumnDefinition Width="128"/>
  </Grid.ColumnDefinitions>
  <TextBlock FontWeight="SemiBold"/>
  <TextBlock Grid.Column="1" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Bottom"/>
  <TextBlock Grid.Column="2" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Bottom"/>
  <TextBlock Grid.Column="3" FontSize="13" Foreground="{DynamicResource Muted}" VerticalAlignment="Bottom"/>
</Grid>
"@)
    $card = New-Object Windows.Controls.Border
    $card.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'CardBox')
    $card.Margin = '0,0,0,4'
    $card.Child = New-Object Windows.Controls.StackPanel
    $group = @{ Category = $Category; Head = $head; Card = $card }
    Set-GroupTexts $group
    [void]$Panel.Children.Add($head)
    [void]$Panel.Children.Add($card)
    $group
}

function Set-GroupTexts {
    param([hashtable] $Group)
    $cells = $Group.Head.Children
    $cells[0].Text = Get-Text $Group.Category
    $cells[1].Text = Get-Text 'Risk'
    $cells[2].Text = Get-Text 'Reversible'
    $cells[3].Text = Get-Text 'Restart'
}

function Build-ItemList {
    # Tweaks and scripts: one card per category, in the order of the design.
    param([string] $Kind, [object[]] $Items, $Panel)
    $order = if ($Kind -eq 'tweaks') { $TweakGroupOrder } else { $ScriptGroupOrder }
    $groups = @(Group-ByCategory $Items | ForEach-Object { $_ } | Sort-Object {
        $at = [Array]::IndexOf($order, $_.Name)
        if ($at -lt 0) { $order.Count } else { $at }
    }, { $_.Name })
    $count = @($Items).Count
    $parsed = Read-RowXaml $ItemRowXaml $count
    $built = @(foreach ($entry in $groups) {
        $group = New-GroupCard $entry.Name $Panel
        foreach ($item in $entry.Items) {
            $root = $parsed.Children[0]
            $parsed.Children.RemoveAt(0)
            $top = $root.Child.Children[0].Children
            $cells = $top[1].Content.Children
            $row = @{
                Cb = $top[0]; Root = $root; Toggle = $top[1]; Chevron = $cells[0]
                Lines = $cells[1]; Title = $cells[1].Children[0]; Desc = $cells[1].Children[1]
                RiskIcon = $cells[2].Children[0].Child.Children[0]; Risk = $cells[2].Children[1]
                Reversible = $cells[3]; Restart = $cells[4]; Group = $group; Kind = $Kind
                Haystack = $null; Id = [string]$item['id']; Detail = $null
            }
            $row.Cb.Tag = $item
            $row.Toggle.Tag = $row.Id
            $row.Act = $top[2]
            $row.Grid = $root.Child.Children[0]
            Set-RowText $row
            [void]$group.Card.Child.Children.Add($root)
            $row
        }
    })
    $Rows[$Kind] = $built
    Update-ItemOrder $Kind
}

function Build-Panel {
    <#  Fills one list with the entries of the catalog. #>
    param([string] $Kind, [object[]] $Items, $Panel)
    $Panel.Children.Clear()
    $Items = @($Items | Where-Object { $_ })
    if (-not $Items) { $Rows[$Kind] = @(); return }
    if ($Kind -eq 'apps') { Build-AppList $Items $Panel } else { Build-ItemList $Kind $Items $Panel }
}

# --- texts and states --------------------------------------------------------

function Get-AppInfo {
    # What the row and the detail panel say about an app. Reason says why a state
    # is less than one would like to know.
    param([hashtable] $App)
    $update = $App['update']
    $unknown = Test-InstalledUnknown $App
    $reason = ''
    $installed = [bool]$App['installed'] -or [bool]$update
    $version = '' + $App['installedVersion']
    if (-not $version -and $update) { $version = '' + $update.Current }
    if (Test-Debloat $App) {
        $look = if ($installed) { 6, (Get-Text 'Preinstalled'), 'checkmark', 'Fg' }
                elseif ($unknown) { 7, (Get-Text 'Unknown'), 'info', 'Amber' }
                elseif (-not $App.ContainsKey('installed')) { 9, (Get-Text 'Checking'), 'subtract', 'Muted' }   # before the first scan
                else { 8, (Get-Text 'Not on this PC'), 'subtract', 'Muted' }
        if ($unknown) { $reason = Get-Text 'The list of Store apps could not be read' }
        $version = ''
    } elseif ($update) { $look = 1, (Get-Text 'New version'), 'arrow-up', 'Amber' }
    elseif ($installed) {
        if ($App['updateChecked']) { $look = 2, (Get-Text 'Up to date'), 'checkmark', 'Ok' }
        else { $look = 3, (Get-Text 'Installed'), 'checkmark', 'Fg'; $reason = Get-UpdateUnknownReason $App }
    }
    elseif ($unknown) { $look = 4, (Get-Text 'Unknown'), 'info', 'Amber'; $version = ''; $reason = Get-Text 'The list of Store apps could not be read' }
    elseif ($App.ContainsKey('installed')) { $look = 5, (Get-Text 'Not installed'), 'subtract', 'Muted'; $version = '' }
    else { $look = 9, (Get-Text 'Checking'), 'subtract', 'Muted'; $version = '' }
    @{ Installed = $installed; Version = $version; Available = $(if ($update) { '' + $update.Available } else { '' }); Reason = $reason
       Rank = $look[0]; State = $look[1]; Icon = $look[2]; Colour = $look[3] }
}

function Get-UpdateUnknownReason {
    # Why nothing says whether an installed app is up to date.
    param([hashtable] $App)
    if (-not (Get-AppWingetId $App)) { Get-Text 'Toolbox does not check updates of this app' }
    elseif (-not (Test-Online)) { Get-Text 'Updates are checked once you are online' }
    elseif ($Ui.UpdateFailed -and -not ($Ui.Query -or $Ui.QueryDue)) { Get-Text 'Updates could not be checked' }
    else { Get-Text 'Looking for updates' }
}

function Get-AppActions {
    # The actions that make sense for this app as it is now.
    param([hashtable] $App)
    $installed = [bool]$App['installed'] -or [bool]$App['update']
    # Unknown is offered too: the run looks at the PC again before it acts.
    if (Test-Debloat $App) { if ($installed -or (Test-InstalledUnknown $App)) { 'uninstall' }; return }
    if (-not $installed) { if (@($App['install'] | Where-Object { $_ }).Count) { 'install' }; return }
    if ($App['update']) { 'update' }
    'uninstall'
}

function Get-TweakStateText {
    # The catalog's word for the state 'on' or 'off', in the window's language.
    param([hashtable] $Item, [string] $State)
    $states = $null
    if ($TextState.Language -ne 'en') {
        $block = Get-ItemProp $Item $TextState.Language $null
        if ($block -is [hashtable]) { $states = $block['states'] }
    }
    if ($states -isnot [hashtable]) { $states = Get-ItemProp $Item 'states' $null }
    if ($states -is [hashtable] -and $states[$State]) { return [string]$states[$State] }
    if ($State -eq 'on') { Get-Text 'On' } else { Get-Text 'Off' }
}

function Get-TweakStateName {
    # -> 'on', 'off', 'partly', 'unknown', or 'checking' while it is not known yet.
    param([string] $Id)
    if (-not $Ui.TweakStates -or -not $Ui.TweakStates.ContainsKey($Id)) { return 'checking' }
    $state = [string]$Ui.TweakStates[$Id]
    if ($state -in 'on', 'off', 'partly') { $state } else { 'unknown' }
}

function Get-TweakStateWord {
    # The state of a tweak right now. The catalog's words stay as written: some
    # are names, such as "Ultimate Performance" or the page "Home".
    param([hashtable] $Item)
    $state = Get-TweakStateName ([string]$Item['id'])
    if ($state -eq 'checking') { Get-Text 'Checking' } else { Get-StateWord $Item $state }
}

function Get-StateWord {
    # The same for a state of any time, such as one from the history.
    param([hashtable] $Item, [string] $State)
    switch ($State) {
        'unknown' { Get-Text 'Unknown' }
        'partly'  { Get-Text 'Partly set' }
        default   { Get-TweakStateText $Item $State }
    }
}

function Get-TweakNowText {
    # "Now: ..." of a row.
    param([hashtable] $Item)
    $word = Get-TweakStateWord $Item
    if ((Get-TweakStateName ([string]$Item['id'])) -eq 'checking') { $word } else { Get-Text 'Now: {0}' $word }
}

function Get-RiskText {
    param([string] $Risk)
    switch ($Risk) {
        'low'      { Get-Text 'Low' }
        'advanced' { Get-Text 'Advanced' }
        'high'     { Get-Text 'High' }
    }
}

function Get-RestartText {
    param([string] $Restart)
    switch ($Restart) {
        'no'       { Get-Text 'Not needed' }
        'explorer' { Get-Text 'Explorer only' }
        'signout'  { Get-Text 'Sign out' }
        'yes'      { Get-Text 'Yes' }
        'maybe'    { Get-Text 'Maybe' }
    }
}

function Get-ReversibleText {
    param([string] $Reversible)
    switch ($Reversible) {
        'yes'       { Get-Text 'Yes' }
        'no'        { Get-Text 'No' }
        'partly'    { Get-Text 'Partly' }
        'limited'   { Get-Text 'Partly' }
        'unneeded'  { Get-Text 'Changes nothing' }
        'uninstall' { Get-Text 'By uninstalling' }
    }
}

function Get-RowAction {
    # The one action the button of a row offers, or nothing.
    param([hashtable] $Row)
    $item = $Row.Cb.Tag
    if ($Row.Kind -eq 'scripts') { return 'script' }
    if ($Row.Kind -eq 'tweaks') { if ((Get-TweakStateName $Row.Id) -eq 'on') { return 'untweak' }; return 'tweak' }
    # Before the first scan it is not known what fits.
    if (-not $item.ContainsKey('installed') -and -not $item['update']) { return }
    $action = @(Get-AppActions $item)[0]
    if ($action -ne 'uninstall' -or (Test-Debloat $item)) { $action }
}

function Set-RowButton {
    # What the button of a row does, or that the entry is planned.
    param([hashtable] $Row)
    $button = $Row.Act
    if (-not $button) { return }
    $section = if ($Row.Kind) { $Row.Kind } else { 'apps' }
    $step = if ($Ui.PlanSteps) { $Ui.PlanSteps["${section}:$($Row.Id)"] }
    $action = if ($step) { Get-StepAction $step } else { Get-RowAction $Row }
    $width = if ($Row.Kind) { $(if ($Ui.ItemSmall) { 34 } else { 112 }) } elseif ($Ui.AppLayout) { $AppColumns[$Ui.AppLayout][3] } else { 138 }
    $name = $Row.Title.Text
    # Called for every row after every change; most stay as they are.
    $look = "$action|$([bool]$step)|$width|$([bool]$Ui.Running)|$($TextState.Language)|$name"
    if ($Row.ActLook -ceq $look) { return }
    $Row.ActLook = $look
    $button.Visibility = if ($action -and $width) { 'Visible' } else { 'Collapsed' }
    if (-not $action) { return }
    $verb = Get-KindVerb $action
    $small = $width -lt 100
    $button.Width = if ($small) { 32 } elseif ($Row.Kind) { 112 } else { [double]::NaN }
    $button.Padding = if ($small) { '0' } else { '12,0' }
    $button.IsEnabled = -not $Ui.Running
    $button.Tag = if ($step) { 'planned' } else { 'free' }
    $button.Content = if ($small) { $null } elseif ($step) { Get-Text 'In plan' } else { $verb }
    $button.ToolTip = if ($step) { Get-Text 'In plan: {0}. Click to take it out.' $verb } else { Get-Text 'Add to plan: {0}' $verb }
    [Windows.Automation.AutomationProperties]::SetName($button, $(
        if ($step) { Get-Text '{0}: in plan, {1}' $name $verb } else { Get-Text '{0}: {1}, add to plan' $name $verb }))
}

function Set-RowText {
    param([hashtable] $Row)
    $item = $Row.Cb.Tag
    $compact = [bool]$Settings['compact']
    $name = Get-EntryName $item
    $Row.Title.Text = $name
    [Windows.Automation.AutomationProperties]::SetName($Row.Cb, $name)
    $Row.Act.Height = if ($compact) { 28 } else { 32 }
    if (-not $Row.Kind) {
        $Row.Desc.Text = Get-ItemText $item 'description'
        $Row.Desc.Visibility = if ($Row.Desc.Text -and -not $compact) { 'Visible' } else { 'Collapsed' }
        # Both may be trimmed, and a compact row has no description at all.
        $Row.Name.ToolTip = ($name, $Row.Desc.Text -join "`n").Trim()
        $Row.Root.MinHeight = if ($compact) { 34 } else { 50 }
        return
    }

    $risk = [string]$item['risk']
    $Row.Risk.Text = Get-RiskText $risk
    if ($RiskLook[$risk]) { Set-Glyph $Row.RiskIcon $RiskLook[$risk][0] $RiskLook[$risk][1] }
    $Row.Reversible.Text = Get-ReversibleText $(if ($Row.Kind -eq 'tweaks') { 'yes' } else { $item['reversible'] })
    $Row.Restart.Text = Get-RestartText ([string]$item['restart'])

    # A compact row has one line: the state of a tweak moves beside the name,
    # or stays under it when there is no room.
    $Row.Lines.Orientation = if ($compact) { 'Horizontal' } else { 'Vertical' }
    $Row.Desc.Margin = if ($compact) { '12,1,0,0' } else { '0' }
    if ($Row.Kind -eq 'tweaks') {
        $Row.Desc.Text = Get-TweakNowText $item
        Set-ColourKey $Row.Desc $(if ((Get-TweakStateName $Row.Id) -eq 'on') { 'Ok' } else { 'Muted' })
        $Row.Desc.Visibility = 'Visible'
    } else {
        $Row.Desc.Text = Get-ItemText $item 'description'
        Set-ColourKey $Row.Desc 'Muted'
        $Row.Desc.Visibility = if ($Row.Desc.Text -and -not $compact) { 'Visible' } else { 'Collapsed' }
    }
    $Row.Toggle.MinHeight = if ($compact) { 34 } else { 52 }
    $Row.Toggle.Padding = if ($compact) { '12,3,16,3' } else { '12,6,16,6' }
    [Windows.Automation.AutomationProperties]::SetName($Row.Toggle, $name)
    [Windows.Automation.AutomationProperties]::SetHelpText($Row.Toggle, ('{0}. {1}: {2}. {3}: {4}. {5}: {6}' -f $Row.Desc.Text,
        (Get-Text 'Risk'), $Row.Risk.Text, (Get-Text 'Reversible'), $Row.Reversible.Text, (Get-Text 'Restart'), $Row.Restart.Text))
    if ($Row.Detail) { Set-RowDetail $Row }
    Set-RowButton $Row
}

# Widths of the version, available, state and button columns, for the room there
# is. 'full' is also written in the XAML of the header and of a row. The button
# gives way before a name is cut: first its text goes, then all of it.
$AppColumns = @{
    full     = 128, 128, 150, 138
    fullicon = 128, 128, 150, 48
    line     = 240, 0, 150, 138   # "old -> new" on one line, without the Available column
    stacked  = 125, 0, 145, 138   # the same on two lines when it is long
    icon     = 125, 0, 142, 48
    plain    = 125, 0, 145, 0
    tight    = 125, 0, 34, 0      # and only the icon of the state
}

function Get-AppLayout {
    # -> the layout that leaves the names enough room.
    $room = $Ui.Width - $Ui.NavColumn.Width.Value - 73   # the boxes, the scroll bar and a border
    if (-not $Ui.Narrow -and -not $Ui.DetailId) { if ($room -ge 870) { return 'full' }; return 'fullicon' }
    if ($Ui.DetailId) { $room -= $Ui.DetailPane.Width }
    # 330 is what the longest name of the catalog takes.
    foreach ($name in 'line', 'stacked', 'icon') {
        if ($room -ge 330 + ($AppColumns[$name] | Measure-Object -Sum).Sum) { return $name }
    }
    if ($room -ge 450) { 'plain' } else { 'tight' }
}

function Set-RowState {
    # Version, available version and state of an app row.
    param([hashtable] $Row)
    $info = Get-AppInfo $Row.Cb.Tag
    $dash = [string][char]0x2014
    $version = if ($info.Version) { $info.Version } else { $dash }
    $available = if ($info.Available) { $info.Available } else { $dash }
    $small = $Ui.AppLayout -and $Ui.AppLayout -notlike 'full*'
    # The no-break space keeps the arrow with the new version on a second line.
    if ($small -and $info.Available) { $version = '{0} {1}{2}{3}' -f $version, [char]0x2192, [char]0x00A0, $info.Available }
    $Row.Version.Text = $version
    $Row.Version.ToolTip = if ($info.Version) { $version }
    $Row.Available.Text = $available
    $Row.Available.Visibility = if ($small) { 'Collapsed' } else { 'Visible' }
    Set-ColourKey $Row.Available $(if ($info.Available) { 'Amber' } else { 'Muted' })
    $Row.State.Text = $info.State
    $Row.State.Visibility = if ($Ui.AppLayout -eq 'tight') { 'Collapsed' } else { 'Visible' }
    Set-ColourKey $Row.State $info.Colour
    Set-Glyph $Row.StateIcon $info.Icon $info.Colour
    # In the tightest layout the icon stands alone. Only something painted has a tooltip.
    $cell = $Row.State.Parent
    $cell.Background = [Windows.Media.Brushes]::Transparent
    $cell.ToolTip = if ($info.Reason) { "$($info.State)`n$($info.Reason)" } else { $info.State }
    [Windows.Automation.AutomationProperties]::SetHelpText($Row.Name, $info.Reason)
    [Windows.Automation.AutomationProperties]::SetName($Row.Name, ('{0}, {1}' -f $Row.Title.Text, $info.State))
    Set-RowButton $Row
}

function Set-AppColumns {
    # After the room for the list changed: the window, the sidebar or the panel.
    if (-not $Ui.AppHead) { return }
    $layout = Get-AppLayout
    if ($layout -eq $Ui.AppLayout) { return }
    $Ui.AppLayout = $layout
    $widths = @($AppColumns[$layout] | ForEach-Object { New-Object Windows.GridLength($_) })
    foreach ($grid in @($Ui.AppHead) + @($Rows['apps'] | ForEach-Object { $_.Grid })) {
        for ($i = 0; $i -lt 4; $i++) { $grid.ColumnDefinitions[$i + 2].Width = $widths[$i] }
    }
    $Ui.SortAvailable.Visibility = if ($layout -like 'full*') { 'Visible' } else { 'Collapsed' }
    $Ui.SortState.Visibility = if ($layout -eq 'tight') { 'Collapsed' } else { 'Visible' }
    foreach ($row in $Rows['apps']) { Set-RowState $row }
}

function Set-ItemColumns {
    # Tweaks and scripts: only the icon of the button where names need the room.
    $small = $Ui.Width - $Ui.NavColumn.Width.Value -lt 800
    if ($small -eq [bool]$Ui.ItemSmall) { return }
    $Ui.ItemSmall = $small
    $width = New-Object Windows.GridLength($(if ($small) { 48 } else { 128 }))
    foreach ($kind in 'tweaks', 'scripts') {
        foreach ($group in @(Get-RowGroups $Rows[$kind])) { $group.Head.ColumnDefinitions[4].Width = $width }
        foreach ($row in $Rows[$kind]) { $row.Grid.ColumnDefinitions[2].Width = $width; Set-RowButton $row }
    }
}

# --- sorting and filtering ---------------------------------------------------

function Get-VersionKey {
    # Numbers compare as numbers: 1.9 before 1.10.
    param([string] $Version)
    if (-not $Version) { return '~' }
    [regex]::Replace($Version, '\d+', { param($m) $m.Value.PadLeft(12, '0') })
}

function Update-AppOrder {
    $list = @($Rows['apps'])
    if (-not $list.Count -or -not $Ui.AppsPanel) { return }
    $keys = New-Object string[] $list.Count
    for ($i = 0; $i -lt $list.Count; $i++) {
        $row = $list[$i]
        $first = ''
        if ($Ui.SortBy -ne 'name') {
            $info = Get-AppInfo $row.Cb.Tag
            $first = switch ($Ui.SortBy) {
                'version'   { Get-VersionKey $info.Version }
                'available' { Get-VersionKey $info.Available }
                'state'     { [string]$info.Rank }
            }
        }
        $keys[$i] = $first + [char]1 + (Get-NameKey $row.Title.Text)
    }
    Set-PanelOrder $Ui.AppsPanel.Children @($list | ForEach-Object { $_.Root }) $keys ([bool]$Ui.SortDown)
}

function Update-SortHeaders {
    if (-not $Ui.SortName) { return }
    foreach ($entry in @(@('SortName', 'name', 'App'), @('SortVersion', 'version', 'Version'),
                         @('SortAvailable', 'available', 'Available'), @('SortState', 'state', 'State'))) {
        $button = $Ui[$entry[0]]
        $arrow = $button.Content.Children[1]
        $sorted = $Ui.SortBy -eq $entry[1]
        $arrow.Visibility = if ($sorted) { 'Visible' } else { 'Hidden' }
        $arrow.Data = [Windows.Media.Geometry]::Parse($(if ($Ui.SortDown) { 'M 0,4 L 4,0 L 8,4' } else { 'M 0,0 L 4,4 L 8,0' }))
        Set-ColourKey $button.Content.Children[0] $(if ($sorted) { 'Fg' } else { 'Muted' })
        $title = Get-Text $entry[2]
        $name = if (-not $sorted) { $title } elseif ($Ui.SortDown) { Get-Text '{0}, sorted descending' $title }
                else { Get-Text '{0}, sorted ascending' $title }
        [Windows.Automation.AutomationProperties]::SetName($button, $name)
    }
}

function Set-SortColumn {
    # A second click on the same column turns the order round.
    param([string] $By)
    $Ui.SortDown = if ($Ui.SortBy -eq $By) { -not $Ui.SortDown } else { $false }
    $Ui.SortBy = $By
    Update-SortHeaders
    Update-AppOrder
}

function Test-AppShown {
    param([hashtable] $Row, [string] $Filter, [string] $Category)
    $app = $Row.Cb.Tag
    $debloat = Test-Debloat $app
    if ($Ui.Page -eq 'updates') {
        if (-not $app['update']) { return $false }
    } elseif ($Filter -eq 'preinstalled') {
        return $debloat
    } elseif ($Filter -eq 'selected') {
        if (-not $Row.Cb.IsChecked) { return $false }
    } else {
        if ($debloat) { return $false }
        $installed = [bool]$app['installed'] -or [bool]$app['update']
        if ($Filter -eq 'installed' -and -not $installed) { return $false }
        if ($Filter -eq 'missing' -and ($installed -or (Test-InstalledUnknown $app))) { return $false }
        if ($Filter -eq 'favourites' -and $Settings['favourites'] -cnotcontains $Row.Id) { return $false }
    }
    -not $Category -or [string]$app['category'] -eq $Category
}

function Test-ItemShown {
    param([hashtable] $Row, [string] $Filter)
    switch ($Filter) {
        'active'   { return (Get-TweakStateName $Row.Id) -eq 'on' }
        'low'      { return $Row.Cb.Tag['risk'] -eq 'low' }
        'advanced' { return $Row.Cb.Tag['risk'] -eq 'advanced' }
        'high'     { return $Row.Cb.Tag['risk'] -eq 'high' }
    }
    $true
}

function Set-GroupShape {
    # Cards without a visible row disappear; the rounded corners follow the rows
    # in the order on screen.
    param([object[]] $List)
    foreach ($group in @(Get-RowGroups $List)) {
        $roots = @($group.Card.Child.Children | Where-Object { $_.Visibility -eq 'Visible' })
        $shown = if ($roots.Count) { 'Visible' } else { 'Collapsed' }
        $group.Head.Visibility = $shown
        $group.Card.Visibility = $shown
        for ($i = 0; $i -lt $roots.Count; $i++) {
            $top = if ($i -eq 0) { 6 } else { 0 }
            $bottom = if ($i -eq $roots.Count - 1) { 6 } else { 0 }
            $roots[$i].CornerRadius = New-Object Windows.CornerRadius($top, $top, $bottom, $bottom)
            $roots[$i].BorderThickness = New-Object Windows.Thickness(0, $(if ($top) { 0 } else { 1 }), 0, 0)
        }
    }
}

function Update-Filter {
    $needle = ('' + $Ui.SearchBox.Text).Trim().ToLower()
    $Ui.SearchHint.Visibility = if ($needle) { 'Collapsed' } else { 'Visible' }
    $category = if ($Ui.CategoryBox -and $Ui.CategoryBox.SelectedItem) { [string]$Ui.CategoryBox.SelectedItem.Tag } else { '' }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $filter = if ($kind -eq 'apps') { [string]$Ui.AppFilter } elseif ($kind -eq 'tweaks') { [string]$Ui.TweakFilter } else { '' }
        foreach ($row in $Rows[$kind]) {
            # Made at the first search, not while the window opens.
            if ($needle -and $null -eq $row.Haystack) { $row.Haystack = Get-SearchText $row.Cb.Tag }
            $hit = (-not $needle) -or $row.Haystack.Contains($needle)
            if ($hit) {
                $hit = if ($kind -eq 'apps') { Test-AppShown $row $filter $category } else { Test-ItemShown $row $filter }
            }
            $shown = if ($hit) { 'Visible' } else { 'Collapsed' }
            $row.Cb.Visibility = $shown
            $row.Root.Visibility = $shown
        }
        if ($kind -ne 'apps') { Set-GroupShape $Rows[$kind] }
    }
    # Nothing is offered on Updates for an app that is not listed there.
    if ($Ui.Page -eq 'updates' -and $Ui.DetailId -and -not (Get-DetailApp)['update']) { Close-Detail }
    Update-EmptyTexts
    Update-SelectionLines
}

function Update-EmptyTexts {
    $Ui.HomeDue = $true   # whatever is said here is counted there
    $none = Get-Text 'Nothing matches the search or filter.'
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $empty = $Ui[$kind.Substring(0, 1).ToUpper() + $kind.Substring(1) + 'Empty']
        if (-not $empty) { continue }
        $text = if (-not @($Rows[$kind] | Where-Object { $_.Root.Visibility -eq 'Visible' }).Count) { $none } else { '' }
        if ($kind -eq 'apps' -and $Ui.Page -eq 'updates' -and -not (Get-UpdatableApps)) {
            $text = if (-not (Test-Online)) { Get-Text 'Updates are checked once you are online' }
                    elseif ($Ui.Query -or $Ui.QueryDue) { Get-Text 'Looking for updates' }
                    elseif ($Ui.UpdateFailed) { Get-Text 'Updates could not be checked' }
                    else { Get-Text 'Everything is up to date' }
        }
        $empty.Text = $text
        $empty.Visibility = if ($text) { 'Visible' } else { 'Collapsed' }
    }
}

# --- ticks and the actions that fit them -------------------------------------

function Get-Checked {
    param([string] $Kind)
    @($Rows[$Kind] | Where-Object { $_.Cb.IsChecked } | ForEach-Object { $_.Cb.Tag })
}

function Test-OnPage {
    # The Updates page lists only some of the apps. What it says and does about
    # ticks is about those; a search or filter hides rows but not their ticks.
    param([string] $Kind, [hashtable] $Item)
    $Kind -ne 'apps' -or $Ui.Page -ne 'updates' -or [bool]$Item['update']
}

function Get-PageChecked {
    param([string] $Kind)
    @(Get-Checked $Kind | Where-Object { Test-OnPage $Kind $_ })
}

function Get-UpdatableApps {
    @($Rows['apps'] | ForEach-Object { $_.Cb.Tag } | Where-Object { $_['update'] })
}

function Get-UnplannedUpdates {
    @(Get-UpdatableApps | Where-Object { -not (Test-StepAction $Ui.PlanSteps["apps:$($_.id)"] 'update') })
}

function Get-ActionItems {
    # The ticked entries of the page that an action applies to.
    param([string] $Kind, [string] $Action)
    $ticked = @(Get-PageChecked $Kind)
    if ($Kind -eq 'apps') { return @($ticked | Where-Object { @(Get-AppActions $_) -contains $Action }) }
    if ($Action -eq 'tweak') { return @($ticked | Where-Object { (Get-TweakStateName ([string]$_['id'])) -ne 'on' }) }
    if ($Action -eq 'untweak') { return @($ticked | Where-Object { (Get-TweakStateName ([string]$_['id'])) -ne 'off' }) }
    $ticked
}

function Set-ActionButton {
    # "Install 2", or gone when it applies to nothing.
    param($Button, [int] $Count, [string] $Label)
    if (-not $Button) { return }
    $Button.Content = $Label
    $Button.Visibility = if ($Count) { 'Visible' } else { 'Collapsed' }
}

function Update-SelectionLines {
    $any = @{}
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $count = $Ui[$kind.Substring(0, 1).ToUpper() + $kind.Substring(1) + 'Count']
        if (-not $count) { continue }
        $ticked = @(Get-PageChecked $kind).Count
        $any[$kind] = $ticked
        $count.Text = if ($ticked) { Get-Text 'Selected {0}' $ticked }
                      else { Get-Text 'Showing {0}' @($Rows[$kind] | Where-Object { $_.Root.Visibility -eq 'Visible' }).Count }
    }
    if (-not $Ui.BtnAppsNone) { return }
    $n = if ($any.apps) { @(Get-ActionItems 'apps' 'install').Count } else { 0 }
    Set-ActionButton $Ui.BtnInstall $n (Get-Text 'Install {0}' $n)
    $n = if ($any.apps) { @(Get-ActionItems 'apps' 'update').Count } else { 0 }
    Set-ActionButton $Ui.BtnUpdate $n (Get-Text 'Update {0}' $n)
    $n = if ($any.apps) { @(Get-ActionItems 'apps' 'uninstall').Count } else { 0 }
    Set-ActionButton $Ui.BtnUninstall $n (Get-Text 'Uninstall {0}' $n)
    $n = if ($any.tweaks) { @(Get-ActionItems 'tweaks' 'tweak').Count } else { 0 }
    Set-ActionButton $Ui.BtnTweakApply $n (Get-Text 'Apply {0}' $n)
    $n = if ($any.tweaks) { @(Get-ActionItems 'tweaks' 'untweak').Count } else { 0 }
    Set-ActionButton $Ui.BtnTweakUndo $n (Get-Text 'Undo {0}' $n)
    $n = if ($any.scripts) { @(Get-ActionItems 'scripts' 'script').Count } else { 0 }
    Set-ActionButton $Ui.BtnRunScripts $n (Get-Text 'Run {0}' $n)
    foreach ($entry in @(@('Apps', 'BtnInstall', 'BtnUpdate', 'BtnUninstall'), @('Tweaks', 'BtnTweakApply', 'BtnTweakUndo'),
                         @('Scripts', 'BtnRunScripts'))) {
        if (-not @($entry[1..3] | Where-Object { $_ -and $Ui[$_].Visibility -eq 'Visible' }).Count) { continue }
        $Ui[$entry[0] + 'Count'].Text = Get-Text 'Selected {0}. Add to plan:' $any[$entry[0]]
    }
    foreach ($entry in @(@('BtnAppsNone', 'apps'), @('BtnTweaksNone', 'tweaks'), @('BtnScriptsNone', 'scripts'))) {
        $Ui[$entry[0]].Visibility = if ($any[$entry[1]]) { 'Visible' } else { 'Collapsed' }
    }
    # Presets are chosen on the Apps page.
    $Ui.BtnLists.Visibility = if ($Ui.Page -eq 'updates') { 'Collapsed' } else { 'Visible' }
    $all = if ($Ui.Page -eq 'updates' -and -not $any.apps) { @(Get-UnplannedUpdates).Count } else { 0 }
    Set-ActionButton $Ui.BtnUpdateAll $all (Get-Text 'Update all ({0})' $all)

    $shown = @($Rows['apps'] | Where-Object { $_.Root.Visibility -eq 'Visible' })
    $Ui.SettingAll = $true
    $Ui.AppsAll.IsChecked = [bool]($shown.Count -and -not @($shown | Where-Object { -not $_.Cb.IsChecked }).Count)
    $Ui.SettingAll = $false
}

function Update-Counts {
    # After a tick changed. -Bulk changes call it once at their end.
    if ($Ui.Ticking) { return }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($row in $Rows[$kind]) { $row.Root.Tag = if ($row.Cb.IsChecked) { 'ticked' } elseif ($row.Id -eq $Ui.DetailId -and $kind -eq 'apps') { 'open' } else { $null } }
    }
    if ($Ui.ChipSelected) {
        $n = @(Get-Checked 'apps').Count
        $Ui.ChipSelected.Content = Get-Text 'Selected {0}' $n
        $Ui.ChipSelected.Visibility = if ($n) { 'Visible' } else { 'Collapsed' }
        if (-not $n -and $Ui.AppFilter -eq 'selected') { $Ui.ChipAll.IsChecked = $true; return }
    }
    if ($Ui.AppFilter -eq 'selected') { Update-Filter } else { Update-SelectionLines }
}

function Set-Ticks {
    # Sets many boxes and updates the texts once. -Wanted sees the caller's
    # variables, so no name here may hide one of them.
    param([object[]] $Boxes, [scriptblock] $Wanted)
    $Ui.Ticking = $true
    try { foreach ($row in $Boxes) { $row.Cb.IsChecked = [bool](& $Wanted $row) } }
    finally { $Ui.Ticking = $false }
    Update-Counts
}

function Clear-Checked {
    # Those of the page, as "Clear selection" stands beside their number.
    param([string] $Kind)
    Set-Ticks @($Rows[$Kind] | Where-Object { Test-OnPage $Kind $_.Cb.Tag }) { $false }
}

function Set-AllShown {
    # The box in the table header.
    $on = [bool]$Ui.AppsAll.IsChecked
    $shown = @($Rows['apps'] | Where-Object { $_.Root.Visibility -eq 'Visible' })
    Set-Ticks $shown { $on }
}

function Add-Selection {
    # The ticked entries an action applies to go into the plan and lose their tick.
    param([string] $Kind, [string] $Action)
    $items = @(Get-ActionItems $Kind $Action)
    if (-not $items -or $Ui.Running) { return }
    Add-GuiSteps (New-ActionSteps $Action $items)
    $ids = @($items | ForEach-Object { $_.id })
    Set-Ticks @($Rows[$Kind] | Where-Object { $ids -contains $_.Id }) { $false }
}

# --- tweak and script details ------------------------------------------------

function Get-TechnicalText {
    # The id, which a run without the window needs, and what the entry changes.
    param([hashtable] $Item)
    $lines = @(
        "id: $($Item['id'])"
        foreach ($entry in @(Get-ItemProp $Item 'registry' @())) {
            if (-not $entry) { continue }
            $name = [string]$entry['name']
            if (-not $name) { $name = '(Default)' }
            $value = @($entry['value']) -join ', '
            if (-not $value) { $value = '(empty)' }
            "$($entry['path'])`n  $name = $value"
        }
        foreach ($entry in @(Get-ItemProp $Item 'services' @())) { if ($entry) { "service $($entry['name']): $($entry['startup'])" } }
        foreach ($name in @(Get-ItemProp $Item 'tasks' @())) { if ($name) { "task $($name): Disabled" } }
        $detect = Get-ItemProp $Item 'detect' $null
        if ($detect -is [hashtable] -and $detect.ContainsKey('hibernation')) { "hibernation: $(if ($detect['hibernation']) { 'on' } else { 'off' })" }
        if ($detect -is [hashtable] -and $detect.ContainsKey('powerplan')) { "power plan: $(@($detect['powerplan']) -join ', ')" }
        foreach ($key in 'apply', 'run') { if ($Item[$key]) { "script $($Item[$key])" } }
        if ($Item['undo']) { "undo script $($Item['undo'])" }
    )
    $lines -join "`n"
}

function New-Field {
    # A small heading with its value under it.
    param([string] $Title, [string] $Value)
    $stack = New-Object Windows.Controls.StackPanel
    $stack.Margin = '0,0,12,0'
    [void]$stack.Children.Add((New-Text $Title 12 'Muted'))
    [void]$stack.Children.Add((New-Text $Value))
    $stack
}

function Set-RowDetail {
    # Fills the part of a tweak or script row that opens under it.
    param([hashtable] $Row)
    $item = $Row.Cb.Tag
    $technical = if ($Row.Detail.Technical) { $Row.Detail.Technical.IsExpanded } else { $Row.Kind -eq 'scripts' }
    $panel = $Row.Detail.Panel
    $panel.Children.Clear()
    if ($Row.Kind -eq 'tweaks') {
        $description = New-Text (Get-ItemText $item 'description')
        $description.Margin = '0,0,0,14'
        $description.MaxWidth = 640
        $description.HorizontalAlignment = 'Left'
        [void]$panel.Children.Add($description)

        $state = Get-TweakStateName $Row.Id
        $fields = New-Object Windows.Controls.Primitives.UniformGrid
        $fields.Columns = 2
        [void]$fields.Children.Add((New-Field (Get-Text 'Current state') (Get-TweakStateWord $item)))
        [void]$fields.Children.Add((New-Field (Get-Text 'After the change') (Get-TweakStateText $item $(if ($state -eq 'on') { 'off' } else { 'on' }))))
        [void]$panel.Children.Add($fields)
    }

    $expander = New-Object Windows.Controls.Expander
    $expander.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'PlainExpander')
    $expander.Header = Get-Text 'Technical details'
    $expander.IsExpanded = $technical
    $expander.Margin = '0,14,0,0'
    $code = New-Object Windows.Controls.TextBox
    $code.SetResourceReference([Windows.FrameworkElement]::StyleProperty, 'CodeBox')
    $code.Text = Get-TechnicalText $item
    [Windows.Automation.AutomationProperties]::SetName($code, (Get-Text 'Technical details'))
    $expander.Content = $code
    [void]$panel.Children.Add($expander)
    $Row.Detail.Technical = $expander
}

function Set-RowOpen {
    param([hashtable] $Row, [bool] $Open)
    $Row.Chevron.Data = [Windows.Media.Geometry]::Parse($(if ($Open) { 'M 0,2 L 4,6 L 8,2' } else { 'M 0,0 L 4,4 L 0,8' }))
    if ($Open -and -not $Row.Detail) {
        $panel = New-Object Windows.Controls.StackPanel
        $panel.Margin = '64,2,20,18'
        $Row.Detail = @{ Panel = $panel; Technical = $null }
        Set-RowDetail $Row
        [void]$Row.Root.Child.Children.Add($panel)
    } elseif (-not $Open -and $Row.Detail) {
        $Row.Root.Child.Children.Remove($Row.Detail.Panel)
        $Row.Detail = $null
    }
}

# --- filters -----------------------------------------------------------------

function Update-CategoryList {
    # "All categories" first, then the categories of the apps as A to Z in the
    # language of the window, "Other" last.
    if (-not $Ui.CategoryBox) { return }
    $box = $Ui.CategoryBox
    if (-not $box.Items.Count) {
        $names = @($Rows['apps'] | ForEach-Object { [string]$_.Cb.Tag['category'] } |
            Where-Object { $_ -and $_ -ne 'Debloat' } | Sort-Object -Unique)
        foreach ($name in @('') + $names) {
            $item = New-Object Windows.Controls.ComboBoxItem
            $item.Tag = $name
            [void]$box.Items.Add($item)
        }
    }
    foreach ($item in $box.Items) { $item.Content = if ($item.Tag) { Get-Text $item.Tag } else { Get-Text 'All categories' } }
    # A closed combo box keeps showing the old text until it is selected again.
    $chosen = $box.SelectedItem
    $box.SelectedIndex = -1
    $items = @($box.Items)
    Set-PanelOrder $box.Items $items @($items | ForEach-Object {
        $(if (-not $_.Tag) { '0' } elseif ($_.Tag -eq 'Other') { '2' } else { '1' }) + (Get-NameKey $_.Content)
    })
    if ($chosen) { $box.SelectedItem = $chosen } else { $box.SelectedIndex = 0 }
}

function Update-ListTexts {
    # Names, descriptions, states and headings in the current language.
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $done = @{}
        foreach ($row in $Rows[$kind]) {
            Set-RowText $row
            if ($kind -eq 'apps') { Set-RowState $row }
            elseif (-not $done[$row.Group.Category]) { Set-GroupTexts $row.Group; $done[$row.Group.Category] = $true }
        }
    }
    Update-CategoryList
    Update-SortHeaders
    Update-AppOrder
    foreach ($kind in 'tweaks', 'scripts') { Update-ItemOrder $kind }
    Update-Counts
    Update-Filter
    Update-Detail
}

function Update-AppList {
    # After something was learned about the apps.
    foreach ($row in $Rows['apps']) { Set-RowState $row }
    Update-AppOrder
    Update-Filter
    Update-Counts
    Update-Detail
    Update-Badge
    Update-PresetPages
    Update-Search
}

function Update-Badge {
    if (-not $Ui.NavUpdatesBadge) { return }
    $n = @(Get-UpdatableApps).Count
    $Ui.NavUpdatesBadge.Text = if ($n) { [string]$n } else { '' }
    $Ui.NavUpdatesBadge.Visibility = if ($n -and $Ui.NavOpen) { 'Visible' } else { 'Collapsed' }
    $label = Get-Text 'Updates'
    [Windows.Automation.AutomationProperties]::SetName($Ui.NavUpdates, $(if ($n) { "$label, $n" } else { $label }))
}

# --- presets and lists menu --------------------------------------------------

function Add-ListToPlan {
    # A preset or a saved list: what is not in place yet joins the plan.
    param([hashtable] $List, [string] $Name, [string] $Shown, [int] $Unknown)
    if ($Ui.Running) { return }
    $found = Get-PresetSteps -Preset $List -Manifest $Toolbox.Manifest -TweakStates $Ui.TweakStates -Reinstall:(Test-ReinstallLists)
    $new = @($found.Steps | Where-Object { -not (Test-StepAction $Ui.PlanSteps[(Get-PlanKey $_)] (Get-StepAction $_)) })
    Add-LogLine 'info' "'$Name': $($new.Count) added to the plan, $($found.Skipped) already in place. Nothing was run."
    Add-GuiSteps $new -Note @{ Kind = 'list'; Values = $Shown, $new.Count, $found.Skipped, $Unknown }
    Show-Page 'plan'
}

function New-ListMenu {
    # The page of the presets, then Import and Export.
    $menu = New-Object Windows.Controls.ContextMenu
    foreach ($entry in @(@('presets', (Get-Text 'Presets...'), (Get-Text 'Ready-made sets of apps and tweaks')),
                         @('import', (Get-Text 'Import...'), (Get-Text 'Adds what a saved list names to the plan. Nothing runs yet.')),
                         @('export', (Get-Text 'Export...'), (Get-Text 'Saves what is ticked as a list, or the plan when nothing is ticked.')))) {
        $item = New-Object Windows.Controls.MenuItem
        $item.Tag = $entry[0]
        $item.Header = $entry[1]
        $item.ToolTip = $entry[2]
        $item.Add_Click({
            param($source)
            switch ($source.Tag) { 'presets' { Show-Page 'presets' } 'import' { Start-ListImport } 'export' { Start-ListExport } }
        })
        [void]$menu.Items.Add($item)
    }
    $menu.Resources = $Ui.Window.Resources
    $menu
}

function Show-ListMenu {
    $menu = New-ListMenu
    $menu.PlacementTarget = $Ui.BtnLists
    $menu.Placement = 'Bottom'
    $menu.IsOpen = $true
}

# --- events ------------------------------------------------------------------

function Register-ListEvents {
    $Ui.SearchBox.Add_TextChanged({ Update-Filter })
    $Ui.CategoryBox.Add_SelectionChanged({ if ($Ui.CategoryBox.SelectedItem) { Update-Filter } })
    foreach ($name in 'ChipAll', 'ChipInstalled', 'ChipMissing', 'ChipFavourites', 'ChipPreinstalled', 'ChipSelected') {
        $Ui[$name].Add_Checked({
            param($chip)
            $Ui.AppFilter = [string]$chip.Tag
            $Ui.CategoryBox.IsEnabled = $Ui.AppFilter -ne 'preinstalled'
            Update-Filter
        })
    }
    foreach ($name in 'ChipTweakAll', 'ChipTweakActive', 'ChipTweakLow', 'ChipTweakAdvanced', 'ChipTweakHigh') {
        $Ui[$name].Add_Checked({ param($chip) $Ui.TweakFilter = [string]$chip.Tag; Update-Filter })
    }
    $Ui.SortName.Add_Click({      Set-SortColumn 'name' })
    $Ui.SortVersion.Add_Click({   Set-SortColumn 'version' })
    $Ui.SortAvailable.Add_Click({ Set-SortColumn 'available' })
    $Ui.SortState.Add_Click({     Set-SortColumn 'state' })
    # Not Click: screen readers toggle a box without one.
    $Ui.AppsAll.Add_Checked({   if (-not $Ui.SettingAll) { Set-AllShown } })
    $Ui.AppsAll.Add_Unchecked({ if (-not $Ui.SettingAll) { Set-AllShown } })

    # One handler per list: the boxes, names and rows raise their events up to it.
    foreach ($name in 'AppsPanel', 'TweaksPanel', 'ScriptsPanel') {
        foreach ($toggle in [Windows.Controls.Primitives.ToggleButton]::CheckedEvent,
                            [Windows.Controls.Primitives.ToggleButton]::UncheckedEvent) {
            $Ui[$name].AddHandler($toggle, [Windows.RoutedEventHandler]{
                param($panel, $e)
                if ($e.OriginalSource -is [Windows.Controls.CheckBox]) { Update-Counts; return }
                $source = $e.OriginalSource
                if ($source -isnot [Windows.Controls.Primitives.ToggleButton] -or $source.Tag -isnot [string]) { return }
                $kind = if ($panel.Name -eq 'TweaksPanel') { 'tweaks' } else { 'scripts' }
                foreach ($row in $Rows[$kind]) { if ($row.Toggle -eq $source) { Set-RowOpen $row ([bool]$source.IsChecked) } }
            })
        }
    }
    $Ui.AppsPanel.AddHandler([Windows.Controls.Primitives.ButtonBase]::ClickEvent, [Windows.RoutedEventHandler]{
        param($panel, $e)
        $source = $e.OriginalSource
        if (Switch-RowPlan 'apps' $source) { return }
        if ($source -is [Windows.Controls.Button] -and $source.Tag -is [string]) { Open-Detail $source.Tag }
    })
    $click = [Windows.Controls.Primitives.ButtonBase]::ClickEvent
    $Ui.TweaksPanel.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) [void](Switch-RowPlan 'tweaks' $e.OriginalSource) })
    $Ui.ScriptsPanel.AddHandler($click, [Windows.RoutedEventHandler]{ param($panel, $e) [void](Switch-RowPlan 'scripts' $e.OriginalSource) })

    $Ui.BtnInstall.Add_Click({      Add-Selection 'apps'    'install'   })
    $Ui.BtnUpdate.Add_Click({       Add-Selection 'apps'    'update'    })
    $Ui.BtnUninstall.Add_Click({    Add-Selection 'apps'    'uninstall' })
    $Ui.BtnUpdateAll.Add_Click({    Add-GuiSteps (New-ActionSteps 'update' @(Get-UnplannedUpdates)) })
    $Ui.BtnTweakApply.Add_Click({   Add-Selection 'tweaks'  'tweak'     })
    $Ui.BtnTweakUndo.Add_Click({    Add-Selection 'tweaks'  'untweak'   })
    $Ui.BtnRunScripts.Add_Click({   Add-Selection 'scripts' 'script'    })
    $Ui.BtnAppsNone.Add_Click({     Clear-Checked 'apps'    })
    $Ui.BtnTweaksNone.Add_Click({   Clear-Checked 'tweaks'  })
    $Ui.BtnScriptsNone.Add_Click({  Clear-Checked 'scripts' })
    $Ui.BtnLists.Add_Click({        Show-ListMenu })
}
