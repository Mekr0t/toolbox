# =============================================================================
#  Toolbox :: window language
# =============================================================================
# The XAML is walked once, right after loading, while it holds only its own
# English texts. Every one is remembered with its element, so a change of
# language only sets properties: ticks, selection, scroll position and the log
# stay as they are. Texts made in code are set again by the Update functions.

function Find-WindowTexts {
    # -> @{ Element; Property; Key } for every fixed text under $Node.
    param($Node)
    if ($Node -isnot [Windows.DependencyObject]) { return }
    if ($Node -is [Windows.FrameworkElement]) {
        if ($Node.Uid -ne 'fixed') {
            $found = @{}
            if ($Node -is [Windows.Controls.TextBlock]) { $found.Text = $Node.Text }
            if ($Node -is [Windows.Controls.ContentControl]) { $found.Content = $Node.Content }
            if ($Node -is [Windows.Controls.HeaderedContentControl] -or $Node -is [Windows.Controls.HeaderedItemsControl]) {
                $found.Header = $Node.Header
            }
            $found.ToolTip = $Node.ToolTip
            $found.Name = [Windows.Automation.AutomationProperties]::GetName($Node)
            foreach ($property in $found.Keys) {
                $value = $found[$property]
                if ($value -is [string] -and $value -match '[A-Za-z]') { @{ Element = $Node; Property = $property; Key = $value } }
            }
        }
        if ($Node.ContextMenu) { Find-WindowTexts $Node.ContextMenu }
    }
    foreach ($child in [Windows.LogicalTreeHelper]::GetChildren($Node)) { Find-WindowTexts $child }
}

function Set-WindowTexts {
    foreach ($entry in $Ui.Texts) {
        $text = Get-Text $entry.Key
        switch ($entry.Property) {
            'Text'    { $entry.Element.Text = $text }
            'Content' { $entry.Element.Content = $text }
            'Header'  { $entry.Element.Header = $text }
            'ToolTip' { $entry.Element.ToolTip = $text }
            'Name'    { [Windows.Automation.AutomationProperties]::SetName($entry.Element, $text) }
        }
    }
}

function Set-WindowLanguage {
    param([string] $Setting)
    Set-TextLanguage $Setting
    Set-WindowTexts
    # A closed combo box keeps showing the old text until it is selected again.
    $applying = $Ui.Applying
    $Ui.Applying = $true
    foreach ($name in 'SetTheme', 'SetLanguage', 'SetStart') {
        $combo = $Ui[$name]
        if (-not $combo) { continue }
        $index = $combo.SelectedIndex
        $combo.SelectedIndex = -1
        $combo.SelectedIndex = $index
    }
    $Ui.Applying = $applying
    Update-ListTexts
    Update-PresetList
    Update-Counts
    Update-PageHeader
    Update-WindowState
    Update-CatalogStatus
    if ($Ui.HistoryList.Items.Count) { Update-HistoryList }
    if ($Ui.StatusText) { $Ui.StatusText.Text = Convert-StatusText $Ui.Status }
}

function Convert-StatusText {
    # The worker reports in English; the status bar shows the fixed reports in
    # the language of the window. A step in progress is "[1/3] <name>" as it is.
    param([string] $Status)
    if (-not $Status) { return Get-Text 'Ready' }
    $text, $restart = $Status -split ' - restart needed: ', 2
    $text = switch -Regex ($text) {
        '^Done$'                                   { Get-Text 'Done' }
        '^Done \((\d+) failed\)$'                  { Get-Text 'Done ({0} failed)' $Matches[1] }
        '^Cancelled$'                              { Get-Text 'Cancelled' }
        '^Cancelled \((\d+) of (\d+) processed\)$' { Get-Text 'Cancelled ({0} of {1} processed)' $Matches[1] $Matches[2] }
        '^Nothing to retry$'                       { Get-Text 'Nothing to retry' }
        '^Nothing left to restore$'                { Get-Text 'Nothing left to restore' }
        '^Only apps are left to restore$'          { Get-Text 'Only apps are left to restore' }
        '^Another Toolbox operation is running$'   { Get-Text 'Another Toolbox operation is running' }
        '^The update check did not stop$'          { Get-Text 'The update check did not stop' }
        '^Waiting for the update check to stop$'   { Get-Text 'Waiting for the update check to stop' }
        '^Worker failed$'                          { Get-Text 'Worker failed' }
        default                                    { $text }
    }
    if ($restart) { Get-Text '{0} - restart needed: {1}' $text $restart } else { $text }
}
