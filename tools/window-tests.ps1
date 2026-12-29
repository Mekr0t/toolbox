# The window: navigation, themes, languages, settings page. Part of
# smoke-test.ps1, group 'window'.

Check 'window: icons are valid path data' {
    Add-Type -AssemblyName PresentationCore, WindowsBase
    foreach ($name in $IconData.Keys) { [void][Windows.Media.Geometry]::Parse($IconData[$name]) }
    foreach ($name in $LogoData.Keys) { [void][Windows.Media.Geometry]::Parse($LogoData[$name]) }
    $true
}

function New-ShownWindow {
    # A sandbox with the real catalog, read anew so that a check may change it.
    $copy = New-Sandbox
    $copy.Manifest = Get-ToolboxManifest
    $copy
}

function Get-Colour { param($Brush) $Brush.Color.ToString() }
function Get-Argb { param([string] $Hex) '#FF' + $Hex.Substring(1) }

function Select-Item {
    # The way a user's choice arrives: the combo box raises SelectionChanged.
    param($Combo, [string] $Tag)
    Select-ComboTag $Combo $Tag
    if ($Combo.SelectedItem.Tag -ne $Tag) { throw "no item $Tag" }
}

function Read-SavedSettings {
    $now = $Settings.Clone()
    Read-Settings
    $saved = $Settings.Clone()
    foreach ($key in $now.Keys) { $Settings[$key] = $now[$key] }
    $saved
}

Check 'window: the sidebar shows the right page and marks it' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $titles = 'Apps', 'System tweaks', 'Scripts', 'History', 'Settings', 'Updates'
    foreach ($index in 4, 2, 0, 5, 3, 1) {
        $Ui[(Get-NavName $PageNames[$index])].IsChecked = $true
        $marked = @($PageNames | Where-Object { $Ui[(Get-NavName $_)].IsChecked })
        if ($Ui.Tabs.SelectedIndex -ne $index -or $marked.Count -ne 1) { throw "nav $index : $($Ui.Tabs.SelectedIndex) $marked" }
        if ($Ui.PageTitle.Text -ne $titles[$index]) { throw "title $($Ui.PageTitle.Text)" }
        if (($Ui.SearchArea.Visibility -eq 'Visible') -ne ($index -in 0, 1, 2, 5)) { throw "search on page $index" }
    }
    $Ui.Tabs.SelectedIndex = 3
    if (-not $Ui.NavHistory.IsChecked -or $Ui.PageSub.Text -ne 'What Toolbox did on this PC') { throw 'the sidebar did not follow the page' }
    $Ui.Tabs.SelectedIndex = 0
    # A title of the run's own is shown as it is; one made from the plan is translated.
    if ((Get-OperationTitleText 'Dev machine') -ne 'Dev machine' -or (Get-OperationTitleText 'Restore: Dev machine') -ne 'Restore: Dev machine' -or
        (Get-OperationTitleText 'Apply 2 tweaks, Run 1 script') -ne 'Apply: 2 tweaks, Run: 1 script') { throw 'operation titles' }
    $total = @($Toolbox.Manifest.apps | Where-Object { $_.category -ne 'Debloat' }).Count
    $Ui.PageSub.Text -eq "$total apps in the catalog, 0 installed"
}

Check 'window: the sidebar collapses by width and by button, and saves only the button' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $width = { $Ui.NavColumn.Width.Value }
    Update-Navigation -Width 1280
    if ((& $width) -ne 232 -or $Ui.NavAppsText.Visibility -ne 'Visible' -or $Ui.NavApps.ToolTip) { throw 'wide' }
    Update-Navigation -Width 1000
    if ((& $width) -ne 56 -or $Ui.NavAppsText.Visibility -ne 'Collapsed' -or $Ui.NavApps.ToolTip -ne 'Apps' -or
        $Ui.FootAdmin.ToolTip -ne $Ui.FootAdminText.Text) { throw 'narrow' }
    if (Test-Path -LiteralPath $Toolbox.SettingsFile) { throw 'the width was saved' }

    # Below 1100 the button opens and closes it, and that choice is saved.
    Invoke-Click $Ui.BtnMenu
    if ((& $width) -ne 232) { throw 'no peek' }
    Invoke-Click $Ui.BtnMenu
    if ((& $width) -ne 56 -or (Read-SavedSettings).navOpen) { throw 'the closing was not saved' }
    Update-Navigation -Width 1280
    if ((& $width) -ne 56) { throw 'the setting is ignored' }
    Invoke-Click $Ui.BtnMenu
    if ((& $width) -ne 232 -or -not (Read-SavedSettings).navOpen) { throw 'the opening was not saved' }
    Update-Navigation -Width 1099
    (& $width) -eq 56 -and (Read-SavedSettings).navOpen
}

Check 'window: both themes colour page, text, markers and old log lines, live' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    Add-LogLine 'warn' 'written before the switch'
    Set-AvailableUpdates @{ 'Git.Git' = @{ Current = '1'; Available = '2' } }
    $marker = @($Rows['apps'] | Where-Object { $_.Id -eq 'git' })[0].State
    $run = @($Ui.LogBox.Document.Blocks.FirstBlock.Inlines)[0]
    foreach ($theme in 'light', 'dark', 'light') {
        Select-Item $Ui.SetTheme $theme
        $p = $Palettes[$theme]
        $got = @((Get-Colour $Ui.PageArea.Background), (Get-Colour $Ui.PageTitle.Foreground), (Get-Colour $marker.Foreground),
                 (Get-Colour $run.Foreground), (Get-Colour $Rows['apps'][0].Desc.Foreground), (Get-Colour $window.Background))
        $want = @($p.Bg, $p.Fg, $p.Amber, $p.Amber, $p.Muted, $p.Side | ForEach-Object { Get-Argb $_ })
        if (($got -join ' ') -ne ($want -join ' ')) { throw "$theme : $got" }
        if ((Read-SavedSettings).theme -ne $theme) { throw 'not saved' }
    }
    # "system" asks Windows, at start and when it is chosen.
    function Get-SystemTheme { 'dark' }
    Select-Item $Ui.SetTheme 'system'
    (Get-Colour $Ui.PageArea.Background) -eq (Get-Argb $Palettes.dark.Bg)
}

Check 'window: English and Slovak switch live and keep ticks and selection' {
    $Toolbox = New-ShownWindow
    $git = @($Toolbox.Manifest.apps | Where-Object { $_.id -eq 'git' })[0]
    $git.sk = @{ description = 'Sprava verzii' }
    $window = New-TestWindow
    $op = New-Operation -Kind 'run' -Title 'Install 1 app' -Plan @(Step-Of 'install' $git)
    $op.status = 'done'; $op.actions[0].status = 'ok'; $op.actions[0].installedBefore = $false; $op.actions[0].installedAfter = $true
    Save-Operation $op
    Update-HistoryList
    $Ui.HistoryList.Items[0].IsSelected = $true
    $Ui.HistoryList.Items[0].Content.Children[2].IsExpanded = $true
    $row = @($Rows['apps'] | Where-Object { $_.Cb.Tag.id -eq 'git' })[0]
    $row.Cb.IsChecked = $true
    $git.installed = $true; $git.installedVersion = '2.5'
    Update-AppList
    $heading = $Rows['tweaks'][0].Group.Head.Children[1]
    Add-LogLine 'info' 'Preset selected.'

    $read = {
        @($Ui.NavTweaksText.Text, $Ui.BtnUninstall.Content, $Ui.BtnLists.Content, $Ui.ChipInstalled.Content,
          $Ui.AppsCount.Text, $Ui.PageTitle.Text, $row.Desc.Text, $row.State.Text, $heading.Text,
          $Ui.HistoryList.Items[0].Content.Children[2].Header, $Ui.StatusText.Text, $Ui.SetTheme.Items[1].Content,
          (Get-RestoreSummary (Read-Operation $op.id)).Text, [Windows.Automation.AutomationProperties]::GetName($Ui.SetCompact))
    }
    $english = & $read
    Select-Item $Ui.SetLanguage 'sk'
    $slovak = & $read
    for ($i = 0; $i -lt $english.Count; $i++) {
        if ($slovak[$i] -ceq $english[$i]) { throw "text $i stayed: $($english[$i])" }
    }
    if ($slovak[6] -ne 'Sprava verzii' -or (Read-SavedSettings).language -ne 'sk') { throw 'catalog text or setting' }
    if (-not $row.Cb.IsChecked -or $Ui.HistoryList.SelectedItem.Tag -ne $op.id -or
        -not $Ui.HistoryList.Items[0].Content.Children[2].IsExpanded) { throw 'tick, selection or history lost' }
    if ((Get-LogText) -notmatch 'Preset selected\.') { throw 'the log changed' }
    Select-Item $Ui.SetLanguage 'en'
    $again = & $read
    # The restore box names things in one language only, also what it leaves out.
    $tweak = @($Toolbox.Manifest.tweaks | Where-Object { $_.id -eq 'show-file-extensions' })[0]
    $mixed = New-Operation -Kind 'run' -Title 'Apply 1 tweak, Update 1 app' -Plan @((Step-Of 'tweak' $tweak), (Step-Of 'tweak' $tweak))
    $mixed.actions[0].status = $mixed.actions[1].status = 'ok'; $mixed.actions[0].backupRecorded = $true
    Set-TextLanguage 'sk'
    $box = (Get-RestoreSummary $mixed).Text
    $slovakName = Get-ItemText $tweak 'name'
    Set-TextLanguage 'en'
    if ($box -match 'Apply|Update|Show file extensions|changed nothing' -or [regex]::Matches($box, [regex]::Escape($slovakName)).Count -ne 2) { throw "restore box: $box" }
    ($again -join '|') -ceq ($english -join '|') -and $row.Cb.IsChecked
}

Check 'window: sk.json has exactly the keys that the window asks for' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $wanted = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($entry in $Ui.Texts) { [void]$wanted.Add($entry.Key) }
    foreach ($file in Get-ChildItem (Join-Path $root 'src') -Filter *.ps1) {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
        $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and
            $n.GetCommandName() -in 'Get-Text', 'Get-PluralText' }, $true)
        foreach ($call in $calls) {
            $words = @($call.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.StringConstantExpressionAst] } |
                Select-Object -Skip 1 | ForEach-Object { $_.Value })
            if ($call.GetCommandName() -eq 'Get-PluralText') {
                if ($words.Count -eq 2) { [void]$wanted.Add("$($words[0])|$($words[1])") }
            } elseif ($call.CommandElements[1] -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                [void]$wanted.Add($call.CommandElements[1].Value)
            }
        }
    }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($item in $Toolbox.Manifest[$kind]) { if ($item.category) { [void]$wanted.Add($item.category) } }
    }
    [void]$wanted.Add('Other')
    foreach ($texts in $FailureTexts.Values) { foreach ($text in $texts) { [void]$wanted.Add($text) } }

    $path = Join-Path $root 'catalog\texts\sk.json'
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes[0] -eq 0xEF) { throw 'sk.json has a BOM' }
    $table = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    $keys = @($table.PSObject.Properties | ForEach-Object { $_.Name })
    $exact = New-Object 'System.Collections.Generic.HashSet[string]' (, [string[]]$keys)
    $missing = @($wanted | Where-Object { -not $exact.Contains($_) })
    $unused = @($keys | Where-Object { -not $wanted.Contains($_) })
    if ($missing -or $unused) { throw "missing: $($missing -join ' // ')  unused: $($unused -join ' // ')" }
    $sorted = [string[]]$keys.Clone()
    [Array]::Sort($sorted, [StringComparer]::OrdinalIgnoreCase)
    if (($sorted -join "`n") -cne ($keys -join "`n")) { throw 'sk.json is not sorted' }
    foreach ($key in $keys) {
        $value = $table.$key
        if ($key.Contains('|')) {
            if (@($value).Count -ne 3 -or @($value | Where-Object { -not $_ }).Count) { throw "plural $key" }
            continue
        }
        if ($value -isnot [string] -or -not $value) { throw "no text for $key" }
        $holes = { param($text) @([regex]::Matches($text, '\{\d+\}') | ForEach-Object { $_.Value } | Sort-Object) -join '' }
        if ((& $holes $key) -ne (& $holes $value)) { throw "placeholders of $key" }
    }
    $true
}

Check 'window: settings save and apply at once' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    Select-Item $Ui.SetStart 'history'
    if ((Read-SavedSettings).start -ne 'history') { throw 'start screen' }
    $desc = @($Rows['apps'] | Where-Object { $_.Desc.Text })[0].Desc
    $Ui.SetCompact.IsChecked = $true
    if ($desc.Visibility -ne 'Collapsed' -or -not (Read-SavedSettings).compact) { throw 'compact' }
    $Ui.SetCompact.IsChecked = $false
    if ($desc.Visibility -ne 'Visible' -or (Read-SavedSettings).compact) { throw 'compact off' }

    $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$Xaml)))
    Read-Settings
    $window = New-ToolboxWindow
    if ($Ui.Tabs.SelectedIndex -ne 3 -or $Ui.SetStart.SelectedItem.Tag -ne 'history') { throw 'the next start ignores it' }

    Invoke-Click $Ui.BtnCheckCatalog
    if ($Ui.BtnCheckCatalog.IsEnabled -or $Ui.CatalogResult.Text -ne 'Checking the connection...') { throw 'no sign of the check' }
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    if ($Ui.CatalogResult.Text -ne 'Connected, the catalog was fetched.' -or -not $Ui.BtnCheckCatalog.IsEnabled) { throw $Ui.CatalogResult.Text }
    $Toolbox.BaseUrl = Join-Path $Toolbox.DataDir 'nowhere'
    Invoke-Click $Ui.BtnCheckCatalog
    Wait-For { Step-CatalogCheck; -not $Ui.Check }
    if ($Ui.CatalogResult.Text -notmatch '^Not reachable: ' -or $Ui.FootCatalogText.Text -ne 'Catalog unavailable') { throw $Ui.CatalogResult.Text }

    if ($Ui.LogPanel.Visibility -ne 'Collapsed') { throw 'the log starts closed' }
    Invoke-Click $Ui.BtnDetails
    if ($Ui.LogPanel.Visibility -ne 'Visible') { throw 'the button does not open the log' }
    Invoke-Click $Ui.BtnDetails
    # A run does not open it: the page of the run says what goes on.
    Set-Busy $true
    $opened = $Ui.LogPanel.Visibility -eq 'Visible'
    Set-Busy $false
    -not $opened -and $Ui.LogPath.Text -eq $Toolbox.DataDir
}

Check 'window: search finds an entry by a Slovak word' {
    $a = New-TestApp 'a'; $b = New-TestApp 'b'
    $a.description = 'Password manager'; $a.category = 'Utilities'
    $a.sk = @{ description = "Spr$([char]0x00E1)vca hesiel" }
    $b.description = 'Browser'; $b.category = 'Browsers'
    $Toolbox = New-AppSandbox $a, $b
    $Toolbox.Manifest.texts = @{ sk = @{ Browsers = "Prehliada$([char]0x010D)e" } }
    $window = New-TestWindow
    foreach ($case in @(@('hesiel', 'a'), @("prehliada$([char]0x010D)", 'b'), @('browser', 'b'), @('password', 'a'))) {
        $Ui.SearchBox.Text = $case[0]
        $seen = @($Rows['apps'] | Where-Object { $_.Cb.Visibility -eq 'Visible' } | ForEach-Object { $_.Cb.Tag.id }) -join ' '
        if ($seen -ne $case[1]) { throw "$($case[0]) finds: $seen" }
    }
    $true
}

Check 'window: typed text starts where the search hint does' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $Ui.SearchBox.Text = 'git'
    Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'search.png')
    $typed = $Ui.SearchBox.TranslatePoint($Ui.SearchBox.GetRectFromCharacterIndex(0).TopLeft, $window.Content).X
    $Ui.SearchBox.Text = ''
    Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'search.png')
    $hint = $Ui.SearchHint.TranslatePoint((New-Object Windows.Point(0, 0)), $window.Content).X
    if ([Math]::Abs($typed - $hint) -gt 2) { throw "text at $typed, hint at $hint" }
    $true
}

Check 'window: the size is saved and restored within limits' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $area = [Windows.SystemParameters]::WorkArea
    if ($window.Width -ne [Math]::Min(1280, $area.Width) -or $window.MinWidth -ne [Math]::Min(960, $area.Width)) { throw "default $($window.Width)" }
    $window.Width = 1111; $window.Height = 701
    $window.Close()
    $saved = Read-SavedSettings
    if ($saved.width -ne 1111 -or $saved.height -ne 701 -or $saved.maximized) { throw "saved $($saved.width)x$($saved.height)" }
    Read-Settings
    $window = New-ToolboxWindow
    if ($window.Width -ne [Math]::Min(1111, $area.Width) -or $window.Height -ne [Math]::Min(701, $area.Height)) { throw 'not restored' }

    $Settings.width = 9000; $Settings.height = 9000
    $window = New-ToolboxWindow
    if ($window.Width -gt $area.Width -or $window.Height -gt $area.Height) { throw 'larger than the screen' }
    $window.Width = 100; $window.Height = 100
    Save-WindowPlacement
    $saved = Read-SavedSettings
    if ($saved.width -ne 960 -or $saved.height -ne 640) { throw 'below the minimum' }
    $window.WindowState = 'Maximized'
    Save-WindowPlacement
    $saved = Read-SavedSettings
    if (-not $saved.maximized -or $saved.width -ne 960) { throw 'maximised' }
    Update-WindowState
    $window.WindowState = 'Minimized'
    Update-WindowState
    Save-WindowPlacement
    if (-not (Read-SavedSettings).maximized) { throw 'minimising lost the maximised state' }
    Read-Settings
    (New-ToolboxWindow).WindowState -eq 'Maximized'
}

$TextWidths = @{}

function Get-FullWidth {
    # How wide a text is when nothing limits it.
    param($Block)
    $key = '{0}|{1}|{2}|{3}' -f $Block.Text, $Block.FontSize, $Block.FontWeight, $Block.FontFamily
    if (-not $TextWidths.ContainsKey($key)) {
        $copy = New-Object Windows.Controls.TextBlock
        [Windows.Media.TextOptions]::SetTextFormattingMode($copy, [Windows.Media.TextOptions]::GetTextFormattingMode($Block))
        foreach ($name in 'Text', 'FontSize', 'FontWeight', 'FontFamily') { $copy.$name = $Block.$name }
        $copy.Measure((New-Object Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)))
        $TextWidths[$key] = $copy.DesiredSize.Width
    }
    $TextWidths[$key]
}

function Test-TrimAllowed {
    # Names and descriptions of rows may be cut, with an ellipsis and a tooltip.
    param($Block)
    $own = @(foreach ($kind in 'apps', 'tweaks', 'scripts') { foreach ($row in $Rows[$kind]) { $row.Title; $row.Desc } })
    if ($own -notcontains $Block -or $Block.TextTrimming -eq 'None') { return $false }
    for ($up = $Block; $up; $up = [Windows.Media.VisualTreeHelper]::GetParent($up)) {
        if ($up -is [Windows.FrameworkElement] -and $up.ToolTip -is [string] -and $up.ToolTip.Contains($Block.Text)) { return $true }
    }
    $false
}

function Find-LayoutProblems {
    # Controls and texts that are cut off, trimmed, outside the window or on each
    # other. What a scroll viewer has scrolled out of sight does not count.
    param($Window)
    $root = $Window.Content
    $all = New-Object Collections.ArrayList
    $problems = @()
    $stack = New-Object Collections.Stack
    $stack.Push(@{ Node = $root; Inside = $false })
    while ($stack.Count) {
        $item = $stack.Pop()
        $node = $item.Node
        if ($node -is [Windows.UIElement] -and $node.Visibility -ne 'Visible') { continue }
        $control = $node -is [Windows.Controls.Primitives.ButtonBase] -or $node -is [Windows.Controls.ComboBox] -or
                   $node -is [Windows.Controls.TextBox]
        $text = $node -is [Windows.Controls.TextBlock]
        if (($control -or $text) -and $node.RenderSize.Width -gt 0) {
            $box = $node.TransformToAncestor($root).TransformBounds((New-Object Windows.Rect($node.RenderSize)))
            $name = if ($node.Name) { $node.Name } elseif ($text) { "'$($node.Text)'" } else { "$($node.GetType().Name) $($node.Content)" }
            $seen = $box
            $scrolled = $false
            $up = $node
            while ($up -and $up -ne $root) {
                if ($up -is [Windows.Controls.ScrollContentPresenter]) {
                    $view = $up.TransformToAncestor($root).TransformBounds((New-Object Windows.Rect($up.RenderSize)))
                    if ($box.Left -lt $view.Left - 1 -or $box.Right -gt $view.Right + 1) { $problems += "$name leaves its list sideways" }
                    $seen = [Windows.Rect]::Intersect($seen, $view)
                    $scrolled = $true
                } elseif ($up -is [Windows.FrameworkElement] -and [Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($up)) {
                    if (-not $scrolled) { $problems += "$name is clipped by $($up.GetType().Name)" }
                }
                $up = [Windows.Media.VisualTreeHelper]::GetParent($up)
            }
            if (-not $seen.IsEmpty -and $seen.Height -gt 1) {
                if ($text -and $node.TextWrapping -eq 'NoWrap' -and (Get-FullWidth $node) -gt $node.RenderSize.Width + 1 -and
                    -not (Test-TrimAllowed $node)) { $problems += "$name is trimmed" }
                if ($seen.Left -lt -1 -or $seen.Top -lt -1 -or $seen.Right -gt $root.ActualWidth + 1 -or
                    $seen.Bottom -gt $root.ActualHeight + 1) { $problems += "$name is outside the window" }
                if (-not $item.Inside -and $node.Name -ne 'SearchHint') { [void]$all.Add(@{ Name = $name; Box = $seen }) }
            }
        }
        $inside = $item.Inside -or $control
        for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($node); $i++) {
            $stack.Push(@{ Node = [Windows.Media.VisualTreeHelper]::GetChild($node, $i); Inside = $inside })
        }
    }
    for ($i = 0; $i -lt $all.Count; $i++) {
        for ($j = $i + 1; $j -lt $all.Count; $j++) {
            $both = [Windows.Rect]::Intersect($all[$i].Box, $all[$j].Box)
            if (-not $both.IsEmpty -and $both.Width -gt 1.5 -and $both.Height -gt 1.5) { $problems += "$($all[$i].Name) overlaps $($all[$j].Name)" }
        }
    }
    $problems
}

function Find-AutomationIds {
    param($Peer)
    $id = $Peer.GetAutomationId()
    if ($id) { $id }
    $Peer.ResetChildrenCache()   # no message loop does it here
    foreach ($child in @($Peer.GetChildren()) | Where-Object { $_ }) { Find-AutomationIds $child }
}

Check 'window: screen readers reach the content of every page' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    $peer = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($Ui.Tabs)
    $page = 0
    foreach ($wanted in 'BtnInstall', 'ChipTweakAll', 'ScriptsCount', 'BtnRestore', 'SetLanguage', 'BtnUpdateAll') {
        $Ui.Tabs.SelectedIndex = $page++
        Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'peer.png')   # lays it out
        $ids = @(Find-AutomationIds $peer)
        if ($ids -notcontains $wanted) { throw "$wanted cannot be reached" }
        if ($page -in 1, 6 -and ($Ui.BtnLists.Visibility -eq 'Visible') -ne ($page -eq 1)) { throw "the presets button on page $page" }
    }
    $row = @($Rows['apps'] | Where-Object { $_.Id -eq 'git' })[0]
    [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($row.Cb).GetName() -eq 'Git'
}

Check 'window: the taskbar identity can be set' {
    # An internal WPF method; without it only the taskbar icon would be wrong.
    $type = [Windows.Window].Assembly.GetType('Standard.NativeMethods')
    $null -ne $type -and $null -ne $type.GetMethod('SetCurrentProcessExplicitAppUserModelID', [Reflection.BindingFlags]'Static, NonPublic, Public')
}

# Real versions, as long as they get.
$LongUpdates = @{
    '7zip.7zip'           = @{ Current = '14.50.35719.0'; Available = '14.50.36231.0' }
    'Bitwarden.Bitwarden' = @{ Current = '2025.12.0.12345'; Available = '2026.1.0.12345' }
    'Brave.Brave'         = @{ Current = '143.0.7499.170'; Available = '143.0.7499.193' }
    'Git.Git'             = @{ Current = '2.54.0'; Available = '2.56.1.2' }
}

Check 'window: the layout check reports trimmed text' {
    $Toolbox = New-ShownWindow
    $window = New-TestWindow
    Set-AvailableUpdates $LongUpdates
    $row = @($Rows['apps'] | Where-Object { $_.Id -eq 'brave' })[0]
    $look = {
        Save-WindowImage $window 960 640 (Join-Path $Toolbox.DataDir 'trim.png')
        @(Find-LayoutProblems $window | Where-Object { $_ -match 'is trimmed$|is clipped' }) -join ';'
    }
    if (& $look) { throw "at start: $(& $look)" }
    # The column as it was before: too narrow for "old -> new" on one line.
    $row.Version.TextWrapping = 'NoWrap'
    $row.Version.TextTrimming = 'CharacterEllipsis'
    $row.Grid.ColumnDefinitions[2].Width = New-Object Windows.GridLength(165)
    if ((& $look) -notmatch '143\.0\.7499\.193') { throw 'a trimmed version is not reported' }
    $row.Version.TextWrapping = 'Wrap'
    $row.State.Text = 'A state that is much too long for its column'
    if ((& $look) -notmatch 'A state that') { throw 'a trimmed state is not reported' }
    $row.State.Text = 'x'
    # A name may be trimmed, but not without a tooltip that has all of it.
    $row.Title.Text = 'A name ' * 40
    if ((& $look) -notmatch 'A name') { throw 'a trimmed name without its tooltip is not reported' }
    $row.Name.ToolTip = $row.Title.Text
    if (& $look) { throw "a name with a tooltip: $(& $look)" }
    $Ui.BtnLists.Width = 40
    (& $look) -match 'Presets and lists'
}

Check 'window: every page renders uncut at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -in '7zip', 'git', 'brave', 'bitwarden', 'discord'; $app.installedVersion = '26.03' }
    foreach ($app in $Toolbox.Manifest.apps) {
        $update = $LongUpdates[[string](Get-AppWingetId $app)]
        if ($update) { $app.installedVersion = $update.Current }
    }
    $window = New-TestWindow
    Set-AvailableUpdates $LongUpdates
    $Ui.TweakStates = @{}
    $n = 0
    foreach ($tweak in $Toolbox.Manifest.tweaks) { $Ui.TweakStates[$tweak.id] = @('on', 'off', 'partly', $null)[$n++ % 4] }
    $Ui.TweakStates['ultimate-power-plan'] = 'on'   # the longest word
    Update-TweakList
    Update-PageHeader
    $Ui.RestartPending.Visibility = 'Visible'
    # One to install, one to update: every button is there.
    foreach ($row in $Rows['apps']) { $row.Cb.IsChecked = $row.Id -in 'brave', 'bruno' }
    $Rows['tweaks'][0].Cb.IsChecked = $true
    $Rows['tweaks'][0].Toggle.IsChecked = $true
    $Rows['scripts'][0].Toggle.IsChecked = $true
    Add-LogLine 'step' 'Toolbox v1.4.0 ready. Catalog: https://tools.example.com'
    Add-LogLine 'ok'   '  installed'
    Add-LogLine 'warn' 'Nothing selected.'
    Add-LogLine 'err'  'Git : it failed'
    Add-LogLine 'dim'  'Update check: 2 catalog app(s) have an update.'
    $apps = @($Toolbox.Manifest.apps)
    $op = New-Operation -Kind 'run' -Title 'Dev machine' -Plan @((Step-Of 'update' $apps[0]), (Step-Of 'install' $apps[1]), (Step-Of 'install' $apps[2]))
    $op.status = 'failed'
    $op.actions[0].status = 'ok'; $op.actions[0].versionBefore = '26.03'; $op.actions[0].versionAfter = '26.06'; $op.actions[0].reboot = $true
    $op.actions[1].status = 'skipped'; $op.actions[1].reason = 'installed'
    $op.actions[2].status = 'failed'
    Save-Operation $op
    $older = New-Operation -Kind 'run' -Title 'Apply 2 tweaks, Run 1 script' -Plan @((Step-Of 'tweak' @{ id = 'dark-mode'; name = 'Dark mode' }))
    $older.status = 'done'; $older.actions[0].status = 'ok'; $older.actions[0].restored = $true
    Save-Operation $older
    Update-HistoryList
    $Ui.HistoryList.Items[0].IsSelected = $true
    $Ui.HistoryList.Items[0].Content.Children[2].IsExpanded = $true
    Update-RetryButton

    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    foreach ($language in 'en', 'sk') {
        Set-WindowLanguage $language
        # Laid out before the colours change, as in a shown window, where the two
        # never happen in one pass; a hidden one keeps the old button widths.
        Save-WindowImage $window 960 640 (Join-Path $Toolbox.DataDir 'probe.png')
        foreach ($theme in 'dark', 'light') {
            Set-WindowTheme $theme
            foreach ($size in @(960, 640), @(1280, 800)) {
                foreach ($view in 'apps', 'preinstalled', 'detail', 'updates', 'updates-detail', 'tweaks', 'scripts', 'history', 'settings', 'log') {
                    Close-Detail
                    Show-Page $(if ($view -in 'log', 'detail', 'preinstalled') { 'apps' } else { $view -replace '-detail$' })
                    $Ui[$(if ($view -eq 'preinstalled') { 'ChipPreinstalled' } else { 'ChipAll' })].IsChecked = $true
                    Set-LogPanel ($view -eq 'log')
                    Update-Navigation -Width $size[0]
                    if ($view -match 'detail') { Open-Detail 'git' }
                    $path = Join-Path $shots ('window-{0}-{1}-{2}-{3}x{4}.png' -f $view, $language, $theme, $size[0], $size[1])
                    Save-WindowImage $window $size[0] $size[1] $path
                    if ((Get-Item -LiteralPath $path).Length -lt 10000) { throw "empty image $path" }
                    foreach ($problem in Find-LayoutProblems $window) { $bad += "$view $language $($size[0]): $problem" }
                }
            }
        }
    }
    # Compact rows, in the smallest window with the sidebar closed and open.
    Close-Detail
    Set-LogPanel $false
    $Ui.ChipAll.IsChecked = $true
    $Ui.SetCompact.IsChecked = $true
    # A hidden window is laid out wider in between, which would close the sidebar again.
    $navigate = ${function:Update-Navigation}
    function Update-Navigation { & $navigate -Width 960 }
    Update-Navigation
    foreach ($language in 'en', 'sk') {
        Set-WindowLanguage $language
        foreach ($peek in $false, $true) {
            $Ui.NavPeek = $peek
            foreach ($view in 'apps', 'tweaks', 'scripts') {
                Show-Page $view
                Update-Navigation -Width 960
                Save-WindowImage $window 960 640 (Join-Path $shots "window-$view-compact-$language-960-$peek.png")
                foreach ($problem in Find-LayoutProblems $window) { $bad += "$view compact $language ${peek}: $problem" }
            }
        }
    }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
    $true
}
