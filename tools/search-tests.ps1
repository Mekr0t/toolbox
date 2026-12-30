# Search everywhere. Part of smoke-test.ps1, group 'search'; uses the helpers of
# the other window tests. Nothing is shown, run or opened.

function New-SearchWindow {
    # The real catalog on a made-up PC: Git has an update, 7-Zip is there.
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = $app.id -in 'git', '7zip'; $app.installedVersion = '1.0' }
    $window = New-TestWindow
    Set-AvailableUpdates @{ 'Git.Git' = @{ Current = '1.0'; Available = '2.0' } }
    $Ui.TweakStates = @{}
    foreach ($tweak in $Toolbox.Manifest.tweaks) { $Ui.TweakStates[$tweak.id] = 'off' }
    $Ui.TweakStates['show-file-extensions'] = 'on'
    Update-TweakList
    $window
}

function Get-FoundText {
    # "Apps: Git|New version; ..." of what the layer shows; "!" is locked, "*" chosen.
    $out = @()
    for ($i = 0; $i -lt $Ui.FindRows.Count; $i++) {
        $row = $Ui.FindRows[$i]
        if ($row.Root.Visibility -ne 'Visible') { continue }
        if ($row.Title.Visibility -eq 'Visible') { $out += "[$($row.Title.Text)]" }
        $out += '{0}{1}{2}{3}' -f $(if ($Ui.FindList.SelectedIndex -eq $i) { '*' }), $row.Name.Text, $(if ($row.Note.Text) { "|$($row.Note.Text)" }), $(if (-not $row.Root.IsEnabled) { '!' })
    }
    $out -join '; '
}

function Search-For { param([string] $Text) $Ui.FindBox.Text = $Text; Get-FoundText }

function Select-Found {
    # Enter on the line with that name.
    param([string] $Text, [string] $Name)
    if (-not $Ui.FindOpen) { Open-Search }
    $Ui.FindBox.Text = $Text
    for ($i = 0; $i -lt $Ui.FindLines.Count; $i++) { if ($Ui.FindLines[$i].Name -eq $Name) { $Ui.FindList.SelectedIndex = $i; [void](Invoke-SearchKey 'Return'); return } }
    throw "'$Text' does not find '$Name': $(Get-FoundText)"
}

Check 'search: what a text finds, and in which order' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    [void](New-OwnPreset 'Moja zostava' @('git'))
    $window = New-SearchWindow
    Open-Search
    $empty = Get-FoundText
    if ($empty -notmatch '^\[Actions\]; \*Update all apps\|1; Create a restore point\|adds to the plan; Set up from a preset; \[Go to\]; .*Apps; Updates; System tweaks; Scripts; Presets; History; Backups; Settings$') { throw "empty: $empty" }

    $git = Search-For 'git'
    if ($git -notmatch '^\[Apps\]; \*Git\|New version; GitHub ' -or $git -notmatch '\[Presets\]; .*\|contains Git;' -or
        $git -notmatch 'Moja zostava\|contains Git' -or $git -notmatch '\[Actions\]; Update Git\|adds to the plan; Show details of Git$') { throw "git: $git" }
    foreach ($kind in $SearchMost.Keys) { if (@($Ui.FindLines | Where-Object { $_.Command -eq $kind }).Count -gt $SearchMost[$kind] + 1) { throw "too many $kind" } }
    # Case, accents, id, a page by its name, a verb, only the content.
    foreach ($case in @(@('GIT', '\*Git\|'), @('vscode', '\*Visual Studio Code\|'), @('settings', '^\[Go to\]; \*Settings'), @('file ext', 'Show file extensions\|.+\[Actions\]; Undo Show file extensions'),
                        @('uninstall git', '^\[Actions\]; \*Uninstall Git\|adds to the plan'), @('unins 7zip', '\*Uninstall 7-Zip'), @('reinstall git', '\*Reinstall Git'),
                        @('restore p', 'Create a restore point'), @('update all', 'Update all apps\|1'), @('moja', '\[Presets\]; \*Moja zostava\|1 app'), @('c++', '^\[Apps\]; \*Visual C\+\+[^;]*(; [^;]*\+\+[^;]*)*(; \[|$)'))) {
        $found = Search-For $case[0]
        if ($found -notmatch $case[1]) { throw "$($case[0]): $found" }
    }
    if ((Search-For 'uninstall git') -match 'Uninstall GitHub') { throw 'uninstalls what is not there' }
    foreach ($none in 'zzzz', '-*/') { if (Search-For $none) { throw $none }; if ($Ui.FindNone.Visibility -ne 'Visible') { throw 'no word about it' } }

    # A state that is read while the layer is open changes its line at once.
    if ((Search-For 'show file ext') -notmatch 'Undo Show file') { throw 'before' }
    $Ui.TweakStates['show-file-extensions'] = 'off'
    Update-TweakList
    if ((Get-FoundText) -notmatch 'Apply Show file extensions' -or (Get-FoundText) -match 'Undo') { throw "stale: $(Get-FoundText)" }
    $Ui.TweakStates['show-file-extensions'] = 'on'
    Update-TweakList

    # Slovak words with and without accents, English names and ids.
    Set-WindowLanguage 'sk'
    foreach ($case in @(@('nastav', '\*Nastavenia'), @('hist', "\*Hist$([char]0xF3)ria"), @('settings', '\*Nastavenia'), @('show file', 'show-file|Zobraz|zobraz|Pr'), @('odinstalovat git', '\*Odin.+ Git'))) {
        $found = Search-For $case[0]
        if ($found -notmatch $case[1]) { throw "sk $($case[0]): $found" }
    }
    (Search-For 'git') -match 'obsahuje Git'
}

Check 'search: keys choose, wrap and open, and nothing runs' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    $hidden = New-HiddenHost $window
    try {
        $now = { [Windows.Input.FocusManager]::GetFocusedElement([Windows.Input.FocusManager]::GetFocusScope($Ui.FindBox)) }
        [void]$Ui.SearchBox.Focus()
        if ((Invoke-SearchKey 'Down') -or (Invoke-SearchKey 'K') -or -not (Invoke-SearchKey 'K' 'Control')) { throw 'Ctrl+K' }
        if ($Ui.FindLayer.Visibility -ne 'Visible' -or (& $now) -ne $Ui.FindBox) { throw 'not open or no focus' }
        [void](Search-For 'git')
        $last = $Ui.FindLines.Count - 1
        foreach ($press in @(@('Up', $last), @('Down', 0), @('Down', 1), @('End', $last), @('Down', 0), @('End', $last), @('Home', 0))) {
            if (-not (Invoke-SearchKey $press[0]) -or $Ui.FindList.SelectedIndex -ne $press[1]) { throw "$($press[0]) leads to $($Ui.FindList.SelectedIndex)" }
        }
        # The chosen row is one for a screen reader too, and the field keeps the keyboard.
        [void](Invoke-SearchKey 'Down')
        if (-not $Ui.FindRows[1].Root.IsSelected -or (& $now) -ne $Ui.FindBox) { throw 'selection' }
        if ([Windows.Automation.AutomationProperties]::GetName($Ui.FindRows[0].Root) -ne 'Git, New version') { throw 'name of a row' }
        if ([Windows.Automation.AutomationProperties]::GetName($Ui.FindCount) -notmatch '^GitHub.+2 of \d+$') { throw "said: $([Windows.Automation.AutomationProperties]::GetName($Ui.FindCount))" }
        if (-not (Invoke-SearchKey 'F' 'Control') -or (Invoke-SearchKey 'A' 'Control')) { throw 'other keys' }
        # A new letter starts at the best one again.
        [void](Search-For 'gith')
        if ($Ui.FindList.SelectedIndex -ne 0) { throw 'after a letter' }

        $key = New-Object Windows.Input.KeyEventArgs([Windows.Input.Keyboard]::PrimaryDevice, $hidden.Source, 0, [Windows.Input.Key]::Escape)
        $key.RoutedEvent = [Windows.Input.Keyboard]::PreviewKeyDownEvent
        $Ui.PlanAsk = @{ Kind = 'delete' }
        $window.RaiseEvent($key)
        if ($Ui.FindOpen -or -not $Ui.PlanAsk -or -not $key.Handled) { throw 'Esc closes the wrong thing' }
        $Ui.PlanAsk = $null
        if ((& $now) -ne $Ui.SearchBox) { throw "the keyboard went to $(& $now)" }
        foreach ($close in { Invoke-Click $Ui.BtnFindClose }, {
                $click = New-Object Windows.Input.MouseButtonEventArgs([Windows.Input.Mouse]::PrimaryDevice, 0, 'Left')
                $click.RoutedEvent = [Windows.UIElement]::MouseLeftButtonDownEvent
                $Ui.FindShade.RaiseEvent($click) }) {
            Invoke-Click $Ui.BtnFind
            if (-not $Ui.FindOpen -or $Ui.FindBox.Text) { throw 'the field in the title bar' }
            & $close
            if ($Ui.FindOpen) { throw "not closed by $close" }
        }
        # A click on a row.
        Open-Search
        [void](Search-For 'settings')
        $click = New-Object Windows.Input.MouseButtonEventArgs([Windows.Input.Mouse]::PrimaryDevice, 0, 'Left')
        $click.RoutedEvent = [Windows.Input.Mouse]::PreviewMouseUpEvent
        $Ui.FindRows[0].Name.RaiseEvent($click)
        $Ui.Page -eq 'settings' -and -not $Ui.FindOpen -and -not $mock.runs
    } finally { $hidden.Source.Dispose() }
}

Check 'search: a result opens where it lives, whatever the filters hide' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    $hidden = New-HiddenHost $window
    try {
        Show-Page 'apps'
        $Ui.SearchBox.Text = 'firefox'
        $Ui.ChipMissing.IsChecked = $true
        $Ui.CategoryBox.SelectedIndex = 2
        Select-Found 'git' 'Git'
        $row = Get-ListRow 'git'
        if ($Ui.Page -ne 'apps' -or $Ui.DetailId -ne 'git' -or $row.Root.Visibility -ne 'Visible' -or $Ui.FindOpen) { throw 'app' }
        Select-Found 'git' 'Show details of Git'   # open already: it stays
        if ($Ui.DetailId -ne 'git') { throw 'the panel was closed' }

        $last = @($Toolbox.Manifest.tweaks | ForEach-Object { Get-ListRow $_.id 'tweaks' } | Sort-Object { $_.Root.TranslatePoint([Windows.Point]::new(0, 0), $Ui.TweaksPanel).Y })[-1]
        foreach ($id in 'show-file-extensions', $last.Id) {
            $row = Get-ListRow $id 'tweaks'
            $Ui.SearchBox.Text = 'nothing like it'
            Select-Found $row.Title.Text $row.Title.Text
            if ($Ui.Page -ne 'tweaks' -or -not $row.Toggle.IsChecked -or $row.Root.Visibility -ne 'Visible') { throw "tweak $id" }
            $Ui.Tabs.UpdateLayout()   # a scroll waits for it
            $top = $row.Root.TranslatePoint([Windows.Point]::new(0, 0), $Ui.Tabs).Y
            if ($top -lt 0 -or $top + $row.Root.ActualHeight -gt $Ui.Tabs.ActualHeight + 1) { throw "$id is out of sight at $top" }
        }
        $row = $Rows['scripts'][0]
        Select-Found $row.Title.Text $row.Title.Text
        if ($Ui.Page -ne 'scripts' -or -not $row.Toggle.IsChecked) { throw 'script' }
        $preset = @(Get-AllPresets)[0]
        foreach ($time in 1, 2) {
            Select-Found $preset.Name $preset.Name
            if ($Ui.Page -ne 'presets' -or $Ui.PresetOpen -ne $preset.Id) { throw "preset, time $time" }
        }
        if ($Ui.Plan.Count) { throw 'something was planned' }

        # Actions only join the plan, and say so.
        Show-Page 'apps'
        Select-Found 'git' 'Update Git'
        if ((Get-GuiPlanText) -ne 'update:git' -or $Ui.Page -ne 'apps' -or $Ui.PlanBarText.Text -ne 'Added to the plan: Update Git') { throw "action: $($Ui.PlanBarText.Text)" }
        Open-Search
        if ((Search-For 'git') -notmatch 'Update Git\|In plan') { throw 'planned already' }
        Select-Found 'git' 'Update Git'
        if ($Ui.Page -ne 'plan' -or $Ui.Plan.Count -ne 1) { throw 'a planned one leads to the plan' }
        Select-Found 'show file ext' 'Undo Show file extensions'
        Select-Found 'restore point' 'Create a restore point'
        if ((Get-GuiPlanText) -ne 'update:git untweak:show-file-extensions script:restore-point' -or $Ui.Page -ne 'plan') { throw (Get-GuiPlanText) }
        Set-GuiPlan @()
        Select-Found '' 'Update all apps'
        if ((Get-GuiPlanText) -ne 'update:git' -or $Ui.Page -ne 'plan') { throw 'update all' }
        Select-Found 'preset' 'Set up from a preset'
        $Ui.Page -eq 'presets' -and -not $mock.runs
    } finally { $hidden.Source.Dispose() }
}

Check 'search: an editor with changes asks before a result leads away' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    Open-PresetEditor
    $Ui.EditName.Text = 'Not saved'
    Open-Search
    Select-Found 'new preset' 'New preset'
    if ($Ui.Page -ne 'preset-edit' -or $Ui.PlanAsk.Kind -ne 'preset-leave' -or $Ui.EditName.Text -ne 'Not saved') { throw 'no question' }
    $Ui.PlanAsk = $null; Update-PlanAsk
    Open-Search
    Select-Found 'install vlc' 'Install VLC'
    $Ui.EditName.Text -eq 'Not saved' -and (Get-GuiPlanText) -eq 'install:vlc'
}

Check 'search: a run locks actions, a missing catalog leaves the pages' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    Open-Search
    [void](Search-For 'git')
    # The open layer follows the start and the end of a run, and keeps the choice.
    [void](Invoke-SearchKey 'Down')
    Set-Busy $true
    if ((Get-FoundText) -notmatch '\*GitHub.+Update Git\|A run is in progress\.!; Show details of Git$') { throw "run: $(Get-FoundText)" }
    for ($i = 0; $i -lt $Ui.FindLines.Count; $i++) { if ($Ui.FindLines[$i].Name -eq 'Update Git') { $Ui.FindList.SelectedIndex = $i } }
    [void](Invoke-SearchKey 'Return')
    if (-not $Ui.FindOpen -or $Ui.Plan.Count) { throw 'a locked action did something' }
    if ((Search-For '') -notmatch '^\[Actions\]; Update all apps\|A run is in progress\.!; Create a restore point\|A run is in progress\.!; \*Set up') { throw (Get-FoundText) }
    Set-Busy $false
    if ((Get-FoundText) -match '!') { throw 'still locked' }
    Close-Search

    $Toolbox.NoCatalog = 'no answer'
    $Toolbox.Manifest = @{ apps = @(); tweaks = @(); scripts = @(); presets = @() }
    $window = New-TestWindow
    Open-Search
    $found = Get-FoundText
    if ($found -match 'Actions|Presets\]' -or $found -notmatch 'Apps\|Catalog unavailable!' -or $found -notmatch '; Settings$' -or $found -notmatch '; \*?History;') { throw "no catalog: $found" }
    if ((Search-For 'git') -or (Search-For 'hist') -notmatch '^\[Go to\]; \*History$') { throw 'search without a catalog' }
    [void](Invoke-SearchKey 'Return')
    $Ui.Page -eq 'history'
}

Check 'search: fast enough for every letter, and the index is made once' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    $hidden = New-HiddenHost $window
    try {
        Open-Search
        $index = $Ui.FindIndex
        $watch = New-Object Diagnostics.Stopwatch
        foreach ($round in 1, 2) {
            $all = @(foreach ($word in 'git', 'privacy', 'uninstall git', 'e', 'zzz') {
                for ($n = 1; $n -le $word.Length; $n++) {
                    $watch.Restart()
                    $Ui.FindBox.Text = $word.Substring(0, $n)
                    $work = $watch.Elapsed.TotalMilliseconds
                    $hidden.Content.UpdateLayout()
                    @{ Work = $work; All = $watch.Elapsed.TotalMilliseconds }
                }
            })
        }
        $middle = { param($Name) $sorted = @($all | ForEach-Object { $_[$Name] } | Sort-Object); '{0:0} ms, at most {1:0}' -f $sorted[[int]($sorted.Count / 2)], $sorted[-1] }
        Write-Host "        (a letter: $(& $middle 'Work'); with layout $(& $middle 'All'))" -ForegroundColor DarkGray
        if (-not [object]::ReferenceEquals($index, $Ui.FindIndex)) { throw 'the index was made again' }
        Close-Search
        Open-Search
        if (-not [object]::ReferenceEquals($index, $Ui.FindIndex)) { throw 'made again at the next opening' }
        Set-WindowLanguage 'sk'
        if ([object]::ReferenceEquals($index, $Ui.FindIndex) -or (Get-FoundText) -notmatch '\[Akcie\]') { throw 'the language did not change' }
        # Generous: a busy PC must not fail the check.
        $sorted = @($all | ForEach-Object { $_.Work } | Sort-Object)
        $sorted[[int]($sorted.Count / 2)] -lt 100
    } finally { $hidden.Source.Dispose() }
}

Check 'search: the layer is uncut at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $PlanMocks
    $window = New-SearchWindow
    Set-RowIcons
    $hidden = New-HiddenHost $window
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    try {
        foreach ($look in @('sk', 'dark', 1280, 800), @('en', 'light', 1280, 800), @('sk', 'light', 960, 640), @('en', 'dark', 960, 640)) {
            Set-WindowLanguage $look[0]
            Update-Navigation -Width $look[2]
            # Before the colours change, see the same check of the window tests.
            Save-WindowImage $hidden $look[2] $look[3] (Join-Path $Toolbox.DataDir 'probe.png')
            Set-WindowTheme $look[1]
            foreach ($view in 'bar', 'empty', 'git', 'none', 'run') {
                Close-Search
                Update-Navigation -Width $look[2]
                Set-Busy ($view -eq 'run')
                if ($view -ne 'bar') { Open-Search; $Ui.FindBox.Text = @{ git = 'git'; run = 'git'; none = 'xyzzy' }[$view] }
                Save-WindowImage $hidden $look[2] $look[3] (Join-Path $shots ('search-{0}-{1}-{2}-{3}.png' -f $view, $look[0], $look[1], $look[2]))
                # Of the open layer only its card: it covers the page on purpose.
                $what = if ($view -eq 'bar') { $hidden } else { @{ Content = $Ui.FindCard } }
                foreach ($problem in Find-LayoutProblems $what) { $bad += "$view $($look -join ' '): $problem" }
            }
            Set-Busy $false
            Close-Search
        }
        # Smaller than the window can be made: the field shrinks, it never covers its neighbours.
        Save-WindowImage $hidden 700 500 (Join-Path $shots 'search-small.png')
        foreach ($problem in Find-LayoutProblems $hidden | Where-Object { $_ -match 'BtnFind|BtnMenu|BtnMin' }) { $bad += "small: $problem" }
    } finally { $hidden.Source.Dispose() }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 20) -join "`n") }
    $true
}
