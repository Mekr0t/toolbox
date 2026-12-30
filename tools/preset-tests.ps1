# Presets: the file of the own ones, the console, the page and the editor. Part of
# smoke-test.ps1, group 'presets'; uses the helpers of the other window tests. All
# data is in temp folders. No dialog opens and nothing runs: those are replaced.

$PresetMocks = {
    $mock = @{ runs = 0; dialogs = @(); path = '' }
    function Start-ToolboxPlan { $mock.runs++; $true }
    function Start-VersionQuery { }
    function Start-SourceCheck { }
    function Get-PlanEnvironment { @{ Admin = $true; FreeBytes = 412GB; Drive = 'C:'; Online = $true; Winget = $null } }
    function New-ListDialog {
        param($Type)
        $mock.dialogs += $Type
        $dialog = New-Object psobject -Property @{ FileName = '' }
        $dialog | Add-Member ScriptMethod ShowDialog { param($owner) $mock.asked = $this.FileName; if ($mock.path) { $this.FileName = $mock.path; $true } else { $false } }
        $dialog
    }
}

function Set-OwnFile { param([string] $Text) [IO.File]::WriteAllText((Get-OwnPresetPath), $Text) }

function New-OwnPreset {
    param([string] $Name, [string[]] $Apps = @(), [string[]] $Tweaks = @(), [string[]] $Scripts = @())
    Save-OwnPreset @{ Name = $Name; Apps = $Apps; Tweaks = $Tweaks; Scripts = $Scripts }
}

function Get-PresetText {
    param([hashtable] $Preset)
    '{0}|{1}|{2}|{3}|{4}|{5}' -f $Preset.Name, $Preset.Own, ($Preset.Apps -join ' '), ($Preset.Tweaks -join ' '), ($Preset.Scripts -join ' '), ($Preset.Unknown -join ' ')
}

function Get-CardText {
    # "name|sum|icons|status|button" of every card; "!" when the button is off.
    @(foreach ($card in $Ui.PresetCards) {
        $top = $card.Root.Child.Children[2].Children
        $icons = @($top[1].Children | ForEach-Object { if ($_ -is [Windows.Controls.TextBlock]) { $_.Text } else { 'o' } }) -join ''
        '{0}|{1}|{2}|{3}|{4}{5}' -f $top[0].Children[1].Children[0].Text, $top[0].Children[1].Children[1].Text, $icons, $card.Status.Text,
            $card.Add.Content, $(if (-not $card.Add.IsEnabled) { '!' })
    }) -join "`n"
}

function Get-PresetLineText {
    # "x name|state" of the panel; "!" when the box cannot be changed.
    @(foreach ($row in $Ui.PresetPanel.Children | Select-Object -Skip 1) {
        $box = $row.Children[1]
        '{0}{1}{2}|{3}' -f $(if ($box.IsChecked) { 'x ' } else { '- ' }), $box.Content.Text, $(if (-not $box.IsEnabled) { '!' }), $row.Children[0].Text
    }) -join '; '
}

function Get-PresetButton {
    param([string] $Tag)
    @(@($Ui.PresetMore.Children) + @($Ui.PresetCards | ForEach-Object { $_.Add; $_.Open }) | Where-Object { $_.Tag -eq $Tag })[0]
}

function Get-EditBox { param([string] $Id) @($Ui.PresetEdit.Rows | Where-Object { $_.Id -eq $Id })[0].Box }

function Get-PickText {
    @($Ui.EditChosen.Children | ForEach-Object { (@($_.Child.Children[2].Inlines | ForEach-Object { $_.Text }) -join '') }) -join '; '
}

Check 'presets: own ones are saved, changed, deleted and come before those of the catalog' {
    $Toolbox = New-ListSandbox
    if ((@(Get-AllPresets | ForEach-Object { Get-PresetText $_ }) -join "`n") -cne 'My preset|False|alpha|t2|s1|') { throw 'catalog only' }
    $one = New-OwnPreset "  Kitchen`t$([char]0x202E)PC " @('gamma', 'later', 'GAMMA') @('t1') @('s2')
    $two = New-OwnPreset ('x' * 70) 'alpha'
    if ($one -cnotmatch '\Aown\.[0-9a-f]{8}\z' -or $one -eq $two) { throw "ids $one $two" }
    $all = @(Get-AllPresets)
    Assert-Same (@($all | ForEach-Object { Get-PresetText $_ }) -join "`n") (@(
        'Kitchen PC|True|gamma|t1|s2|apps:later', "$('x' * 60)|True|alpha|||", 'My preset|False|alpha|t2|s1|') -join "`n")
    # What the catalog does not have stays in the file, also after a change of the rest.
    $all[0].Name = 'Bath'
    if ((Save-OwnPreset $all[0]) -cne $one) { throw 'a change made a new one' }
    $raw = [IO.File]::ReadAllText((Get-OwnPresetPath)) | ConvertFrom-Json
    if ($raw.presets.Count -ne 2 -or $raw.presets[0].name -cne 'Bath' -or ($raw.presets[0].apps -join ' ') -cne 'gamma later') { throw 'file' }
    if (([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes((Get-OwnPresetPath)))) -match '"run"|"install"') { throw 'more than ids' }
    # Saving a catalog preset makes a copy: its id is never taken over.
    $copy = Save-OwnPreset $all[2]
    if ($copy -notlike 'own.*' -or @(Get-AllPresets).Count -ne 4) { throw 'copy' }
    foreach ($id in $copy, $one, $two, 'own.00000000', 'p') { Remove-OwnPreset $id }
    @(Get-AllPresets).Count -eq 1
}

Check 'presets: names and contents are checked, and so is their number' {
    $Toolbox = New-ListSandbox
    $emoji = [char]::ConvertFromUtf32(0x1F600)
    if ((ConvertTo-PresetName ('a' * 59 + $emoji)) -cne 'a' * 59 -or (ConvertTo-PresetName " `r`n`0 ")) { throw 'names' }
    foreach ($bad in @{ Name = " `n "; Apps = @('alpha') }, @{ Name = 'x' }, @{ Name = 'x'; Apps = @('no id!', '..\x') }) {
        $threw = try { [void](Save-OwnPreset $bad); $false } catch { $true }
        if ($threw -ne $true) { throw 'accepted' }
    }
    if (Test-Path -LiteralPath (Get-OwnPresetPath)) { throw 'written' }
    $entry = '{"id":"own.%","name":"n","apps":["a"],"tweaks":[],"scripts":[]}'
    Set-OwnFile ('{"schema":1,"presets":[' + (@(1..100 | ForEach-Object { $entry.Replace('%', $_.ToString('x8')) }) -join ',') + ']}')
    if (@(Get-AllPresets).Count -ne 101) { throw 'a hundred' }
    $said = try { [void](New-OwnPreset 'one more' 'alpha') } catch { $_.Exception.Message }
    $said -ceq 'There can be no more than 100 own presets' -and @(Get-AllPresets).Count -eq 101
}

Check 'presets: a damaged, huge or foreign file means no own presets and is kept aside' {
    $entry = '{"id":"own.00000001","name":"n","apps":["a"],"tweaks":[],"scripts":[]}'
    $cases = '{ junk', '', '[]', '"x"', 'null', '{"schema":2,"presets":[]}', '{"schema":1,"presets":{}}', '{"schema":1}',
        ('{"schema":1,"presets":[' + "$entry,$entry" + ']}'),
        ('{"schema":1,"presets":[' + $entry.Replace('own.00000001', 'dev') + ']}'),
        ('{"schema":1,"presets":[' + $entry.Replace('"n"', '" "') + ']}'),
        ('{"schema":1,"presets":[' + $entry.Replace('["a"]', '["a",{"run":"calc"}]') + ']}'),
        ('{"schema":1,"presets":[' + $entry.Replace('["a"]', '"a"') + ']}'),
        ('{"schema":1,"presets":[' + $entry + ']}' + ' ' * 1MB)
    foreach ($text in $cases) {
        $Toolbox = New-ListSandbox
        Set-OwnFile $text
        $shown = $text.Substring(0, [Math]::Min(80, $text.Length))
        if ((Read-OwnPresets).Problem -ne 'damaged' -or @(Get-AllPresets).Count -ne 1) { throw "taken: $shown" }
        [void](New-OwnPreset 'New' 'alpha')
        $aside = @(Get-ChildItem -LiteralPath $Toolbox.DataDir -Filter '*.damaged-*')
        if ($aside.Count -ne 1 -or [IO.File]::ReadAllText($aside[0].FullName) -cne $text -or @(Get-AllPresets)[0].Name -ne 'New') { throw "not kept: $shown" }
    }
    # One that is in use now is neither read nor replaced.
    $OwnPresetCache.Clear()
    $lock = [IO.File]::Open((Get-OwnPresetPath), 'Open', 'Read', 'None')
    try {
        if ((Read-OwnPresets).Problem -ne 'unreadable') { throw 'a lock is no damage' }
        $threw = try { [void](New-OwnPreset 'Other' 'alpha'); $false } catch { $true }
    } finally { $lock.Dispose() }
    $threw -and @(Get-AllPresets)[0].Name -eq 'New'
}

Check 'presets: status and a preset of this PC follow what is known' {
    $Toolbox = New-ListSandbox
    $Ui = @{}
    $all = @{ Apps = @('alpha', 'gamma'); Tweaks = @('t1', 't2'); Scripts = @('s1'); Unknown = @('apps:later') }
    $say = { param($States) $s = Get-PresetStatus $all $States; "$($s.Missing) $($s.Total) $($s.Known)" }
    if ((& $say $null) -ne '4 5 False' -or (& $say @{ t1 = 'on' }) -ne '3 5 False') { throw 'not known yet' }
    if ((& $say @{ t1 = 'on'; t2 = 'partly' }) -ne '3 5 True') { throw "$(& $say @{ t1 = 'on'; t2 = 'partly' })" }
    $Toolbox.Manifest.apps[0].Remove('installed')
    if ((& $say @{ t1 = 'on'; t2 = 'on' }) -ne '2 5 False') { throw 'an app that was not looked for' }
    $pc = New-PresetFromPc @{ t1 = 'on'; t2 = 'off'; t3 = 'on' }
    Assert-Same (Get-PresetText $pc) "$env:COMPUTERNAME|True|alpha beta|t1 t3||"
    # Without a catalog, or with one that has no presets, nothing fails.
    foreach ($manifest in $null, @{}, @{ apps = @(); presets = @() }) {
        $Toolbox.Manifest = $manifest
        [void](Get-PresetStatus $all)
        if (@(Get-AllPresets).Count -or (New-PresetFromPc).Apps.Count) { throw 'something out of nothing' }
    }
    $true
}

Check 'presets: the console finds own presets by id and name, the catalog first' {
    $Toolbox = New-ListSandbox
    $id = New-OwnPreset 'Kitchen' @('gamma', 'later') @('t1')
    [void](New-OwnPreset 'My preset' 'beta')
    $plan = { param($Wanted) $Toolbox.Preset = $Wanted; $Toolbox.Action = 'install'; $r = Resolve-HeadlessPlan 6>$null; "$(Get-StepText $r.Plan)|$($r.Unknown -join ' ')|$($r.Title)" }
    foreach ($name in $id, 'kitchen') { Assert-Same (& $plan $name) 'install:gamma tweak:t1|apps:later|Kitchen' }
    Assert-Same (& $plan 'My preset') 'install:alpha tweak:t2 script:s1||My preset'
    Assert-Same (& $plan 'own.none') '|preset:own.none|'
    function Get-ToolboxManifest { $Toolbox.Manifest }
    function Update-InstalledState { @{ Installed = 0; Total = 0; Ms = 0 } }
    $full = Show-ToolboxCatalog 6>&1 | Out-String
    $Toolbox.ListStyle = 'short'
    $short = Show-ToolboxCatalog 6>&1 | Out-String
    $full -match "$([regex]::Escape($id))\s+Kitchen \(yours\)" -and $short -match 'Kitchen \(yours\), My preset \(yours\), My preset'
}

Check 'presets: the build refuses an icon it does not have' {
    foreach ($preset in $Toolbox.Manifest.presets) { if (-not $IconData[[string]$preset.icon]) { throw "no icon: $($preset.id)" } }
    $out, $code = Invoke-BuildCopy 'presets.json' '[{"id":"x","name":"X","icon":"nope","apps":[],"tweaks":[],"scripts":[]}]'
    $code -ne 0 -and ($out -replace '\s+', '') -match "hasan'icon'thatisnotin"
}

Check 'presets: cards count what is missing, and their button fills the plan' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    [void](New-OwnPreset 'All here' 'alpha')
    [void](New-OwnPreset 'Gone' 'later' -Scripts 's1')
    $Toolbox.Manifest.presets[0].apps = @('alpha', 'gamma', 'beta')
    $window = New-ListWindow
    Show-Page 'presets'
    if (-not $Ui.NavPresets.IsChecked -or $Ui.PageTitle.Text -ne 'Presets' -or $Ui.PresetHead.Visibility -ne 'Visible') { throw 'page' }
    # The tweaks are still being read.
    if ((Get-CardText) -notmatch 'My preset\|3 apps, 1 tweak, 1 script\|ooo\|Checking\|Add to plan$' -or $Ui.BtnPresetPc.IsEnabled) { throw (Get-CardText) }
    $Ui.TweakStates = @{ t1 = 'off'; t2 = 'off'; t3 = 'off'; t4 = 'on' }
    Update-TweakList
    Assert-Same (Get-CardText) (@('All here|Yours, 1 app|o|Everything is in place|Add to plan!'
        'Gone|Yours, 1 app, 1 script|+1|1 of 1 missing|Add to plan'
        'My preset|3 apps, 1 tweak, 1 script|ooo|2 of 4 missing|Add to plan') -join "`n")
    if (-not $Ui.BtnPresetPc.IsEnabled) { throw 'from this PC' }
    $named = [Windows.Automation.AutomationProperties]
    $first = $Ui.PresetCards[0]
    if ($named::GetName($first.Add) -ne 'Add to plan: All here' -or $first.Add.ToolTip -ne 'Everything is in place' -or
        $named::GetHelpText($first.Add) -ne 'Everything is in place' -or $named::GetName($first.Open) -ne 'Contents: All here') { throw 'names' }
    Invoke-Click (Get-PresetButton 'add|p')
    if ((Get-StepText $Ui.Plan) -ne 'install:gamma tweak:t2 script:s1' -or $Ui.Page -ne 'plan' -or
        $Ui.PlanNoteText.Text -ne 'My preset: added 3, already in place 2.') { throw "$(Get-StepText $Ui.Plan) $($Ui.PlanNoteText.Text)" }
    Show-Page 'presets'
    if ((Get-CardText) -notmatch 'My preset.+\|In plan!$' -or $Ui.PresetCards[2].Add.ToolTip -ne 'What is missing is in the plan already.') { throw 'in plan' }
    # Another scan is seen at once, on the same cards.
    $card = $Ui.PresetCards[2].Root
    (Get-ListRow 'gamma').Cb.Tag.installed = $true
    Update-AppList
    if (-not [object]::ReferenceEquals($card, $Ui.PresetCards[2].Root) -or (Get-CardText) -notmatch 'My preset.+1 of 4 missing') { throw 'not brought up to date' }
    $Ui.TweakStates.t2 = 'on'
    Set-GuiPlan
    (Get-CardText) -match 'My preset.+\|Only scripts are left to run\|Add to plan$' -and -not $mock.runs
}

Check 'presets: the panel leaves items out for this time only' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $Toolbox.Manifest.presets[0].apps = @('alpha', 'gamma', 'delta', 'echo', 'nope')
    $window = New-ListWindow
    $Ui.TweakStates = @{ t1 = 'off'; t2 = 'off'; t3 = 'off'; t4 = 'on' }
    Show-Page 'presets'
    Invoke-Click (Get-PresetButton 'open|p')
    $want = 'x Alpha!|Installed; x Gamma|Not installed; x Delta!|Installed; - Echo!|Not on this PC; - nope!|Not in this catalog; x Tweak t2|Hidden; x Script one|Script'
    Assert-Same (Get-PresetLineText) $want
    if ((@($Ui.PresetMore.Children | ForEach-Object { $_.Content }) -join ',') -ne 'Duplicate,Export') { throw 'buttons' }
    $boxes = @($Ui.PresetPanel.Children | Select-Object -Skip 1 | ForEach-Object { $_.Children[1] })
    if ([Windows.Automation.AutomationProperties]::GetName($boxes[1]) -ne 'Gamma, Not installed') { throw 'name of a box' }
    foreach ($i in 1, 5, 6) { $boxes[$i].IsChecked = $false }
    if ($Ui.BtnPresetAdd.IsEnabled -or $Ui.PresetAddNote.Text -ne 'Nothing is ticked.') { throw 'nothing ticked' }
    $boxes[5].IsChecked = $true
    Set-WindowLanguage 'sk'
    Set-WindowTheme 'light'
    Set-WindowLanguage 'en'
    if ((Get-PresetLineText) -notmatch '^x Alpha.+- Gamma\|.+x Tweak t2\|.+- Script one') { throw "forgotten: $(Get-PresetLineText)" }
    Invoke-Click $Ui.BtnPresetAdd
    if ((Get-StepText $Ui.Plan) -ne 'tweak:t2' -or $Ui.Page -ne 'plan' -or $Ui.PresetOpen) { throw (Get-StepText $Ui.Plan) }
    Set-GuiPlan
    Open-Preset 'p'
    if ((Get-PresetLineText) -ne $want) { throw 'the choice was kept' }
    Send-Escape $window
    if ($Ui.PresetOpen -or $Ui.PresetPane.Visibility -ne 'Collapsed') { throw 'Esc' }
    Open-Preset 'no-such'
    -not $Ui.PresetOpen -and $Ui.PresetPane.Visibility -eq 'Collapsed'
}

Check 'presets: deleting asks first' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $id = New-OwnPreset 'Kitchen' 'gamma'
    $window = New-ListWindow
    $Ui.TweakStates = @{ t1 = 'off'; t2 = 'off'; t3 = 'off'; t4 = 'off' }
    Open-Preset $id
    if ((@($Ui.PresetMore.Children | ForEach-Object { $_.Content }) -join ',') -ne 'Edit,Delete,Export') { throw 'buttons' }
    Invoke-Click (Get-PresetButton 'delete')
    if ($Ui.AskBox.Visibility -ne 'Visible' -or $Ui.PlanAskText.Text -ne 'Delete Kitchen? What it brought to this PC stays.' -or
        $Ui.BtnAskKeep.Content -ne 'Keep' -or $Ui.BtnAskDrop.Content -ne 'Delete') { throw $Ui.PlanAskText.Text }
    # Esc: first the question, then the panel.
    Send-Escape $window
    if ($Ui.PlanAsk -or -not $Ui.PresetOpen) { throw 'Esc' }
    Invoke-Click (Get-PresetButton 'delete')
    Show-Page 'apps'
    if ($Ui.PlanAsk -or $Ui.AskBox.Visibility -ne 'Collapsed') { throw 'the question followed to another page' }
    Show-Page 'presets'
    if (-not $Ui.PresetOpen) { throw 'panel' }
    Invoke-Click (Get-PresetButton 'delete')
    Invoke-Click $Ui.BtnAskDrop
    if (@(Get-AllPresets).Count -ne 1 -or $Ui.PresetCards.Count -ne 1 -or $Ui.PresetOpen) { throw 'not deleted' }
    # Why it failed is on the page.
    $id = New-OwnPreset 'Bath' 'gamma'
    function Write-AtomicFile { throw 'disk full' }
    Open-Preset $id
    Invoke-Click (Get-PresetButton 'delete')
    Invoke-Click $Ui.BtnAskDrop
    $Ui.PresetErrorBox.Visibility -eq 'Visible' -and $Ui.PresetErrorText.Text -eq 'Bath was not deleted: disk full' -and $Ui.PresetCards.Count -eq 2
}

Check 'presets: the editor picks, filters, removes and saves' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    [void](New-OwnPreset 'Kitchen' 'gamma')
    $window = New-ListWindow
    $Ui.TweakStates = @{ t1 = 'on'; t2 = 'off'; t3 = 'off'; t4 = 'off' }
    Show-Page 'presets'
    Invoke-Click $Ui.BtnPresetNew
    if ($Ui.PageTitle.Text -ne 'New preset' -or -not $Ui.NavPresets.IsChecked -or $Ui.PresetHead.Visibility -ne 'Collapsed' -or
        $Ui.EditReason.Text -ne 'Give it a name first.' -or $Ui.BtnEditSave.IsEnabled -or $Ui.EditSum.Text -ne 'Empty so far') { throw 'empty editor' }
    $Ui.EditName.Text = ' kitchen '
    if ($Ui.EditReason.Text -ne 'Tick at least one item first.' -or $Ui.EditNameNote.Visibility -ne 'Visible') { throw 'name' }
    # Removal-only apps are not offered; what is here says so.
    $names = @($Ui.EditRows.Children | ForEach-Object { $c = $_.Child.Content.Children; "$($c[1].Text)$(if ($c[2].Text) { ":$($c[2].Text)" })" }) -join ' '
    if ($names -ne 'Alpha:installed Beta:installed Gamma') { throw $names }
    (Get-EditBox 'gamma').IsChecked = $true
    (Get-EditBox 'alpha').IsChecked = $true
    $Ui.EditTabTweaks.IsChecked = $true
    if ([Windows.Automation.AutomationProperties]::GetName((Get-EditBox 't1')) -ne 'Tweak t1, on') { throw 'on' }
    (Get-EditBox 't1').IsChecked = $true
    $Ui.EditFilter.Text = 'T3'
    if (@($Ui.EditRows.Children | Where-Object { $_.Visibility -eq 'Visible' }).Count -ne 1) { throw 'filter' }
    $Ui.EditFilter.Text = 'zzz'
    if ($Ui.EditNone.Visibility -ne 'Visible') { throw 'nothing found' }
    $Ui.EditFilter.Text = ''
    if ("$($Ui.EditTabApps.Content),$($Ui.EditTabTweaks.Content),$($Ui.EditTabScripts.Content)" -ne 'Apps 2,System tweaks 1,Scripts 0' -or
        $Ui.EditSum.Text -ne '2 apps, 1 tweak' -or (Get-PickText) -ne 'Gamma; Alpha; Tweak t1') { throw "$(Get-PickText) $($Ui.EditSum.Text)" }
    # Language and theme repaint it and keep what was typed.
    $Ui.EditFilter.Text = 't'
    Set-WindowLanguage 'sk'
    Set-WindowTheme 'light'
    if ($Ui.EditName.Text -ne ' kitchen ' -or $Ui.EditFilter.Text -ne 't' -or $Ui.EditSum.Text -notmatch '^2 aplik' -or $Ui.EditTabTweaks.Content -notlike '* 1' -or
        -not (Get-EditBox 't1').IsChecked -or (Get-EditBox 't1').Content.Children[2].Text -notlike 'zapnut*') { throw 'language' }
    Set-WindowLanguage 'en'
    $Ui.EditFilter.Text = ''
    $remove = $Ui.EditChosen.Children[2].Child.Children[0]
    if ([Windows.Automation.AutomationProperties]::GetName($remove) -ne 'Remove Tweak t1') { throw 'name of the X' }
    Invoke-Click $remove
    if ((Get-EditBox 't1').IsChecked -or (Get-PickText) -ne 'Gamma; Alpha') { throw 'remove' }
    Invoke-Click $Ui.BtnEditSave
    if ($Ui.Page -ne 'presets' -or $Ui.PresetEdit) { throw 'saved, but still open' }
    $saved = @(Get-AllPresets)[1]
    Assert-Same (Get-PresetText $saved) 'kitchen|True|gamma alpha|||'

    # Editing keeps the id, and a failure keeps the editor.
    Open-Preset $saved.Id
    Invoke-Click (Get-PresetButton 'edit')
    if ($Ui.PageTitle.Text -ne 'Edit preset' -or $Ui.EditName.Text -ne 'kitchen') { throw 'edit' }
    $Ui.EditName.Text = 'Bath'
    & {
        function Write-AtomicFile { throw 'disk full' }
        Invoke-Click $Ui.BtnEditSave
    }
    if ($Ui.Page -ne 'preset-edit' -or $Ui.EditReason.Text -ne 'It was not saved: disk full' -or -not $Ui.BtnEditSave.IsEnabled) { throw $Ui.EditReason.Text }
    Invoke-Click $Ui.BtnEditSave
    if ((@(Get-AllPresets | ForEach-Object { $_.Name }) -join ',') -ne 'Kitchen,Bath,My preset') { throw 'names' }

    # A copy of a catalog preset, and what is on this PC.
    Open-Preset 'p'
    Invoke-Click (Get-PresetButton 'copy')
    if ($Ui.EditName.Text -ne 'My preset 2' -or (Get-PickText) -ne 'Alpha; Tweak t2; Script one' -or $Ui.PresetEdit.Id) { throw 'copy' }
    Invoke-Click $Ui.BtnEditCancel   # nothing was changed, so nothing is asked
    if ($Ui.Page -ne 'presets') { throw 'cancel' }
    Invoke-Click $Ui.BtnPresetPc
    $Ui.EditName.Text -eq (ConvertTo-PresetName $env:COMPUTERNAME) -and (Get-PickText) -eq 'Alpha; Beta; Tweak t1' -and @(Get-AllPresets).Count -eq 3
}

Check 'presets: every way out of the editor asks when something is not saved' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $window = New-ListWindow
    $edge = 0
    $ways = [ordered]@{
        history = { $Ui.NavHistory.IsChecked = $true }
        apps    = { Show-Page 'apps' }
        tweaks  = { $Ui.Tabs.SelectedIndex = 1 }
        presets = { Send-Escape $window }
        close   = { $window.Close() }
    }
    foreach ($way in $ways.Keys) {
        Open-PresetEditor
        $Ui.EditName.Text = 'Half done'
        & $ways[$way]
        if ($Ui.Page -ne 'preset-edit' -or $Ui.PageTitle.Text -ne 'New preset' -or -not $Ui.NavPresets.IsChecked -or $Ui.NavHistory.IsChecked -or
            $Ui.PlanAsk.Target -ne $way -or $Ui.PlanAskText.Text -ne 'The changes of this preset are not saved.' -or
            $Ui.BtnAskKeep.Content -ne 'Keep editing' -or $Ui.BtnAskDrop.Content -ne 'Discard changes') { throw "$way was not held: $($Ui.Page) $($Ui.PlanAsk.Target)" }
        Invoke-Click $Ui.BtnAskKeep
        if ($Ui.PlanAsk -or $Ui.EditName.Text -ne 'Half done' -or -not $Ui.PresetEdit) { throw "$way did not stay" }
        & $ways[$way]
        if ($way -eq 'close') { break }
        Invoke-Click $Ui.BtnAskDrop
        if ($Ui.Page -ne $way -or $Ui.PresetEdit -or $Ui.PlanAsk) { throw "$way was not left: $($Ui.Page)" }
    }
    $closed = @{}
    $window.Add_Closed({ $closed.yes = $true })
    Invoke-Click $Ui.BtnAskDrop
    if (-not $closed.yes) { throw 'the window stays open' }
    # Without changes nothing is asked, and the tab alone shows no empty editor.
    $window = New-ListWindow
    Open-PresetEditor
    Show-Page 'apps'
    if ($Ui.Page -ne 'apps' -or $Ui.PresetEdit) { throw 'asked for nothing' }
    $Ui.Tabs.SelectedIndex = [Array]::IndexOf($PageNames, 'preset-edit')
    $Ui.Page -eq 'presets' -and $Ui.NavPresets.IsChecked
}

Check 'presets: import opens the editor, and hostile names stay plain text' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $window = New-ListWindow
    Show-Page 'presets'
    $file = Join-Path $Toolbox.DataDir 'in.json'
    $evil = '_<Bold>{0}</Bold>&{Binding}'
    Write-ListFile -Path $file -Name "$evil`r`n$([char]0x202E)x" -Apps 'gamma', 'later' -Tweaks 't2', '..\..\evil', 't9' -Scripts 's1'
    $mock.path = $file
    Invoke-Click $Ui.BtnPresetImport
    if (($mock.dialogs -join ' ') -ne 'OpenFileDialog' -or $Ui.Page -ne 'preset-edit' -or $Ui.EditName.Text -cne "$evil x") { throw "name: $($Ui.EditName.Text)" }
    if ((Get-PickText) -ne 'Gamma; later  Not in this catalog; Tweak t2; t9  Not in this catalog; Script one') { throw (Get-PickText) }
    if (@(Get-AllPresets).Count -ne 1 -or $Ui.Plan.Count -or $mock.runs) { throw 'saved, planned or run' }
    Invoke-Click $Ui.BtnEditSave
    $own = @(Get-AllPresets)[0]
    if ((Get-CardText) -notmatch [regex]::Escape("$evil x|Yours, 2 apps, 2 tweaks, 1 script")) { throw (Get-CardText) }
    Open-Preset $own.Id
    if ($Ui.PresetPanel.Children[0].Children[1].Children[0].Text -cne "$evil x") { throw 'title' }
    Invoke-Click (Get-PresetButton 'delete')
    if ($Ui.PlanAskText.Text -cne "Delete $evil x`? What it brought to this PC stays.") { throw $Ui.PlanAskText.Text }
    Send-Escape $window
    # Out again: the same ids, also the unknown ones, and a name a file can have.
    $mock.path = Join-Path $Toolbox.DataDir 'out.json'
    Invoke-Click (Get-PresetButton 'export')
    if ($mock.asked -ne '_ Bold {0}  Bold &{Binding} x.json') { throw $mock.asked }
    $out = [IO.File]::ReadAllText($mock.path) | ConvertFrom-Json
    if ($out.name -cne "$evil x" -or ($out.apps -join ' ') -ne 'gamma later' -or ($out.tweaks -join ' ') -ne 't2 t9' -or $out.schema -ne 1) { throw 'export' }
    Invoke-Click (Get-PresetButton "add|$($own.Id)")
    if ($Ui.PlanNoteText.Text -cne "$evil x`: added 3, already in place 0. Not in this catalog: 2.") { throw $Ui.PlanNoteText.Text }
    # Something else than a list.
    Show-Page 'presets'
    [IO.File]::WriteAllText($file, '{ junk')
    $mock.path = $file
    Invoke-Click $Ui.BtnPresetImport
    if ($Ui.Page -ne 'presets' -or $Ui.PresetErrorText.Text -ne 'The file was not imported: the file is not valid JSON') { throw $Ui.PresetErrorText.Text }
    $mock.path = ''   # cancelled
    Invoke-Click $Ui.BtnPresetImport
    $Ui.Page -eq 'presets'
}

Check 'presets: a run locks what changes something, not looking' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $id = New-OwnPreset 'Kitchen' 'gamma'
    $window = New-ListWindow
    $Ui.TweakStates = @{ t1 = 'off'; t2 = 'off'; t3 = 'off'; t4 = 'off' }
    Set-Busy $true
    Open-Preset $id
    $live = @(@($Ui.BtnPresetAdd, $Ui.BtnPresetImport, (Get-PresetButton 'delete')) + @($Ui.PresetCards | ForEach-Object { $_.Add }) | Where-Object { $_.IsEnabled })
    if ($live) { throw 'live buttons' }
    foreach ($button in (Get-PresetButton "open|$id"), (Get-PresetButton 'export'), $Ui.NavPresets) { if (-not $button.IsEnabled) { throw 'looking is locked' } }
    # The handlers do not trust the look of a button either.
    Add-PresetToPlan $id
    Invoke-PresetCommand 'delete'
    Import-Preset 'x.json'
    if ($Ui.Plan.Count -or $Ui.PlanAsk -or $Ui.PresetError) { throw 'something happened' }
    Invoke-PresetCommand 'edit'
    $Ui.EditName.Text = 'Other'
    if ($Ui.BtnEditSave.IsEnabled -or $Ui.EditReason.Text -ne 'A run is in progress.') { throw 'save' }
    Save-PresetEdit
    if (@(Get-AllPresets)[0].Name -ne 'Kitchen') { throw 'saved during a run' }
    Set-Busy $false
    if (-not $Ui.BtnEditSave.IsEnabled) { throw 'still locked' }
    Invoke-Click $Ui.BtnEditSave
    @(Get-AllPresets)[0].Name -eq 'Other'
}

Check 'presets: ids of another catalog survive an import, and Ctrl+Tab gets past the editor' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $window = New-ListWindow
    $long = 'x' * 64
    $file = Join-Path $Toolbox.DataDir 'in.json'
    [IO.File]::WriteAllText($file, (@{ schema = 1; name = 'Other'; apps = @('gamma', $long, 'not an id', ('y' * 65)); tweaks = @(); scripts = @() } | ConvertTo-Json))
    Import-Preset $file
    if ($Ui.Page -ne 'preset-edit' -or $Ui.BarBox.Visibility -ne 'Collapsed') { throw "the editor: $($Ui.Page) $($Ui.BarBox.Visibility)" }
    Invoke-Click $Ui.BtnEditSave
    $own = @(Get-AllPresets)[0]
    Assert-Text ($own.Unknown -join ' ') "apps:$long"
    if ((Get-LogText) -notmatch '2 entries of the list are not ids') { throw (Get-LogText) }
    if ($Ui.BarBox.Visibility -ne 'Visible') { throw 'the bar stayed away' }

    $at = [Array]::IndexOf($PageNames, 'preset-edit')
    Show-Page 'presets'
    $Ui.Tabs.SelectedIndex = $at
    if ($Ui.Page -ne $PageNames[($at + 1) % $PageNames.Count]) { throw "forward: $($Ui.Page)" }
    $Ui.Tabs.SelectedIndex = $at
    $Ui.Page -eq 'presets'
}

Check 'presets: the empty pages lead here, and a window without presets says so' {
    $Toolbox = New-ListSandbox
    . $PresetMocks
    $Toolbox.Manifest.Remove('presets')
    $window = New-ListWindow
    foreach ($from in @('plan', 'BtnPlanPreset'), @('history', 'BtnHistoryPresets')) {
        Show-Page $from[0]
        Invoke-Click $Ui[$from[1]]
        if ($Ui.Page -ne 'presets') { throw $from[1] }
    }
    if ($Ui.PresetEmpty.Visibility -ne 'Visible' -or $Ui.PresetCards.Count) { throw 'empty' }
    Set-OwnFile '{ junk'
    Show-Page 'apps'
    Show-Page 'presets'
    if ($Ui.PresetErrorText.Text -notmatch 'is damaged') { throw 'no word about the damage' }
    # And without a catalog at all.
    $Toolbox.Manifest = @{ apps = @(); tweaks = @(); scripts = @() }
    $window = New-TestWindow
    Show-Page 'presets'
    Open-PresetEditor (New-PresetFromPc)
    $Ui.EditNone.Text -eq 'The catalog has nothing here.' -and $Ui.EditReason.Text -eq 'Tick at least one item first.'
}

Check 'presets: page, panel and editor render uncut at both sizes, themes and languages' {
    $Toolbox = New-ShownWindow
    . $PresetMocks
    $n = 0
    foreach ($app in $Toolbox.Manifest.apps) { $app.installed = [bool]($n++ % 3); $app.installedVersion = '1.0' }
    $window = New-TestWindow
    $states = @{}
    foreach ($tweak in $Toolbox.Manifest.tweaks) { $states[$tweak.id] = @('on', 'off')[$n++ % 2] }
    $Ui.TweakStates = $states
    Update-TweakList
    $kitchen = { New-OwnPreset 'Kuchynsky pocitac pre hosti s velmi dlhym nazvom' @('git', 'vscode', 'firefox', 'nieco-ineho') @('dark-mode', 'show-hidden-files') @('restore-point') }
    $presets = $Toolbox.Manifest.presets
    $views = [ordered]@{
        page     = { Show-Page 'presets' }
        loading  = { $Ui.TweakStates = $null; Show-Page 'presets' }
        panel    = { Open-Preset 'fresh-install' }
        own      = { $id = & $kitchen; Open-Preset $id }
        delete   = { $id = & $kitchen; Open-Preset $id; Invoke-PresetCommand 'delete' }
        damaged  = { Set-OwnFile 'x'; Show-Page 'presets' }
        empty    = { $Toolbox.Manifest.presets = @(); Show-Page 'presets' }
        new      = { Open-PresetEditor }
        apps     = { Open-PresetEditor (New-PresetFromPc); $Ui.EditName.Text = 'DESKTOP-ROMAN' }
        tweaks   = { Open-PresetEditor (New-PresetFromPc); $Ui.EditTabTweaks.IsChecked = $true }
        scripts  = { $id = & $kitchen; Open-PresetEditor (@(Get-AllPresets)[0]); $Ui.EditTabScripts.IsChecked = $true }
        same     = { & $kitchen; Open-PresetEditor (New-PresetFromPc); $Ui.EditName.Text = @(Get-AllPresets)[0].Name; $Ui.PresetEdit.Error = 'There can be no more than 100 own presets'; Update-EditTexts }
        question = { Open-PresetEditor; $Ui.EditName.Text = 'Domov'; Show-Page 'apps' }
    }
    $shots = if ($env:TOOLBOX_TEST_SHOTS) { $env:TOOLBOX_TEST_SHOTS } else { $Toolbox.DataDir }
    New-Item -ItemType Directory -Path $shots -Force | Out-Null
    $bad = @()
    $navigate = ${function:Update-Navigation}
    foreach ($language in 'en', 'sk') {
        # A hidden window keeps a button of the bar, not shown in the editor, as wide as its old text.
        $Ui.PresetEdit = $null
        Show-Page 'settings'
        Save-WindowImage $window 1280 800 (Join-Path $Toolbox.DataDir 'probe.png')
        Set-WindowLanguage $language
        foreach ($shape in @(1280, 800, $false), @(960, 640, $false), @(960, 640, $true)) {
            # A hidden window is laid out wider in between, which would close the open sidebar.
            function Update-Navigation { & $navigate -Width $shape[0] }
            foreach ($view in $views.Keys) {
                if ($shape[2] -and $view -notin 'page', 'panel', 'apps') { continue }
                $Ui.PresetEdit = $null
                Close-PlanAsk
                Close-Preset
                Remove-Item -LiteralPath (Get-OwnPresetPath) -Force -ErrorAction SilentlyContinue
                $Toolbox.Manifest.presets = $presets
                $Ui.TweakStates = $states
                Show-Page 'apps'
                Update-Navigation
                $Ui.NavPeek = $shape[2]
                [void](& $views[$view])
                Update-Navigation
                $Ui.PresetScroll.ScrollToTop()
                # Laid out before the colours change, see the pages test in window-tests.ps1.
                Save-WindowImage $window $shape[0] $shape[1] (Join-Path $Toolbox.DataDir 'probe.png')
                foreach ($theme in $(if ($shape[2]) { 'dark' } else { 'dark', 'light' })) {
                    Set-WindowTheme $theme
                    $peek = if ($shape[2]) { '-peek' }
                    Save-WindowImage $window $shape[0] $shape[1] (Join-Path $shots ('{0}-{1}-{2}-{3}x{4}{5}.png' -f $view, $language, $theme, $shape[0], $shape[1], $peek))
                    foreach ($problem in Find-LayoutProblems $window) {
                        # The panel is meant to lie on top of the cards.
                        if ($view -in 'panel', 'own', 'delete' -and $shape[0] -eq 960 -and $problem -match ' overlaps ') { continue }
                        $bad += "$view $language $theme $($shape[0])${peek}: $problem"
                    }
                }
                if ($view -eq 'page' -and -not $shape[2] -and $Ui.PresetGrid.ColumnDefinitions.Count -ne $(if ($shape[0] -eq 1280) { 3 } else { 2 })) { $bad += "columns at $($shape[0])" }
            }
        }
    }
    if ($bad) { throw (@($bad | Select-Object -Unique -First 30) -join "`n") }
    $true
}
