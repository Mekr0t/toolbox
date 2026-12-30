# =============================================================================
#  Toolbox :: own lists (import / export)
# =============================================================================
# A list holds ids only, so it can never carry code:
#   { "schema": 1, "name": "...", "apps": [], "tweaks": [], "scripts": [] }

function Read-ListFile {
    <#  -> @{ Name; apps; tweaks; scripts; Unknown }. The ids are the ones the
        catalog knows; the rest are in Unknown as "kind:id". Throws on anything
        that is not a list. #>
    param([string] $Path, [hashtable] $Catalog)
    $file = New-Object IO.FileInfo($Path)
    if (-not $file.Exists) { throw "file not found: $Path" }
    if ($file.Length -gt 1MB) { throw 'the file is larger than 1 MB, not a Toolbox list' }
    try { $data = ConvertFrom-Json ([IO.File]::ReadAllText($file.FullName)) }
    catch { throw 'the file is not valid JSON' }
    if ($null -eq $data -or $data.GetType().FullName -ne 'System.Management.Automation.PSCustomObject') {
        throw 'the file is not a Toolbox list'
    }
    if (($data.schema -isnot [int] -and $data.schema -isnot [long]) -or $data.schema -ne 1) {
        throw 'unsupported list schema, expected "schema": 1'
    }
    if ($null -ne $data.name -and $data.name -isnot [string]) { throw '"name" must be text' }

    $list = @{ Name = [string]$data.name -replace '[\x00-\x1f]', ' '; Unknown = @(); UnknownIds = @{} }
    $unknown = New-Object Collections.ArrayList   # shortened, to be shown
    if ($list.Name.Length -gt 80) { $list.Name = $list.Name.Substring(0, 80) }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        $property = $data.PSObject.Properties[$kind]
        $values = @()
        if ($property) {
            if ($property.Value -isnot [Array]) { throw "`"$kind`" must be a list of ids" }
            $values = $property.Value
        }
        $known = @{}
        foreach ($item in @($Catalog[$kind])) { $known[[string]$item.id] = [string]$item.id }
        $seen = @{}
        $foreign = New-Object Collections.ArrayList
        $list[$kind] = @(foreach ($id in $values) {
            if ($id -isnot [string]) { throw "`"$kind`" must be a list of ids" }
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            if ($known.ContainsKey($id)) { $known[$id]; continue }
            [void]$foreign.Add($id)
            $shown = $id -replace '[\x00-\x1f]', ' '
            if ($shown.Length -gt 60) { $shown = $shown.Substring(0, 60) + '...' }
            [void]$unknown.Add("${kind}:$shown")
        })
        $list.UnknownIds[$kind] = @($foreign)
    }
    $list.Unknown = @($unknown)
    $list
}

function Write-ListFile {
    param([string] $Path, [string] $Name, [string[]] $Apps, [string[]] $Tweaks, [string[]] $Scripts, [switch] $NoReplace)
    $list = [ordered]@{
        schema = 1; name = $Name
        apps = @($Apps | Where-Object { $_ }); tweaks = @($Tweaks | Where-Object { $_ }); scripts = @($Scripts | Where-Object { $_ })
    }
    Write-AtomicFile -Path $Path -Text (ConvertTo-Json -InputObject $list -Depth 4) -NoReplace:$NoReplace
}

function Get-ExportableApps {
    # Removal-only entries are left out: a list is something to install from.
    param([object[]] $Apps)
    @($Apps | Where-Object { (Get-ItemProp $_ 'installed' $false) -and @(Get-ItemProp $_ 'install' @()).Count } |
        ForEach-Object { [string]$_.id })
}

function Get-UnexportableApps {
    # What an export of the installed apps may miss: nothing says whether they are.
    param([object[]] $Apps)
    @($Apps | Where-Object { $_ -and (Test-InstalledUnknown $_) -and @(Get-ItemProp $_ 'install' @()).Count } |
        ForEach-Object { [string]$_.id })
}

# --- presets -----------------------------------------------------------------
# A preset is a name with ids, never code. The catalog brings some. The own ones
# of this Windows account are one file in the data folder, which only
# administrators can change. Ids of catalog presets are folder names on the
# server and cannot hold a dot, so an own id never collides with one.

$PresetKinds = 'apps', 'tweaks', 'scripts'
$OwnPresetMost = 100
$PresetIdMost = 500      # of one kind
$OwnPresetCache = @{}

function Get-OwnPresetPath {
    Join-Path $Toolbox.DataDir "presets-$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value).json"
}

function ConvertTo-PresetName {
    # Plain text of 1 to 60 characters, or ''.
    param([string] $Text)
    $name = ($Text -replace '[\p{Cc}\p{Cf}\p{Zl}\p{Zp}\s]+', ' ').Trim()
    if ($name.Length -le 60) { return $name }
    # Not through the middle of a character that takes two.
    $name.Substring(0, $(if ([char]::IsHighSurrogate($name[59])) { 59 } else { 60 })).Trim()
}

function Test-PresetItemId {
    param($Id)
    $Id -is [string] -and $Id -match '\A[a-z0-9][a-z0-9._-]{0,63}\z'
}

function Read-OwnPresets {
    <#  -> @{ Items; Problem }. Problem: '', 'damaged' (not a file of ours: no own
        presets, the next save puts it aside) or 'unreadable' (Windows refused). #>
    $file = New-Object IO.FileInfo((Get-OwnPresetPath))
    if (-not $file.Exists) { return @{ Items = @(); Problem = '' } }
    # Asked for often by the window, so it is read again only after a change.
    $key = '{0}|{1}|{2}' -f $file.FullName, $file.LastWriteTimeUtc.Ticks, $file.Length
    if ($OwnPresetCache.Key -ceq $key) { return $OwnPresetCache.Found }
    $found = @{ Items = @(); Problem = 'damaged' }
    if ($file.Length -le 1MB) {
        try { $text = [IO.File]::ReadAllText($file.FullName) } catch { return @{ Items = @(); Problem = 'unreadable' } }
        try {
            $found.Items = @(ConvertFrom-OwnPresetText $text)
            $found.Problem = ''
        } catch { }
    }
    $OwnPresetCache.Key = $key
    $OwnPresetCache.Found = $found
    $found
}

function ConvertFrom-OwnPresetText {
    # -> @{ id; name; apps; tweaks; scripts } of each. Throws on anything else.
    param([string] $Text)
    $data = ConvertFrom-Json $Text
    if ($data -isnot [Management.Automation.PSCustomObject] -or $data.schema -isnot [int] -or $data.schema -ne 1 -or
        $data.presets -isnot [Array] -or $data.presets.Count -gt $OwnPresetMost) { throw 'not a preset file' }
    $seen = @{}
    foreach ($entry in $data.presets) {
        if ($entry -isnot [Management.Automation.PSCustomObject] -or $entry.id -isnot [string] -or
            $entry.id -cnotmatch '\Aown\.[0-9a-f]{8}\z' -or $seen[$entry.id] -or $entry.name -isnot [string]) { throw 'not a preset' }
        $seen[$entry.id] = $true
        $preset = @{ id = $entry.id; name = ConvertTo-PresetName $entry.name }
        if (-not $preset.name) { throw 'a preset without a name' }
        foreach ($kind in $PresetKinds) {
            $ids = $entry.$kind
            if ($ids -isnot [Array] -or $ids.Count -gt $PresetIdMost -or @($ids | Where-Object { -not (Test-PresetItemId $_) }).Count) { throw 'not a list of ids' }
            $preset[$kind] = $ids
        }
        $preset
    }
}

function Write-OwnPresets {
    param([object[]] $Items)
    $path = Get-OwnPresetPath
    $list = @(foreach ($entry in $Items | Where-Object { $_ }) {
        [ordered]@{ id = $entry.id; name = $entry.name; apps = @($entry.apps); tweaks = @($entry.tweaks); scripts = @($entry.scripts) }
    })
    $text = ConvertTo-Json -InputObject ([ordered]@{ schema = 1; presets = $list }) -Depth 5
    if ([Text.Encoding]::UTF8.GetByteCount($text) -gt 1MB - 3) { throw 'Your presets are too big for one file' }
    if ((Read-OwnPresets).Problem -eq 'damaged') {
        # Perhaps something can still be read out of it by hand.
        [IO.File]::Move($path, ('{0}.damaged-{1:yyyyMMdd-HHmmss}-{2}' -f $path, [DateTime]::Now, [guid]::NewGuid().ToString('N').Substring(0, 4)))
    }
    Write-AtomicFile -Path $path -Text $text
    $OwnPresetCache.Clear()
}

function Get-OwnPresetsToChange {
    # What a change starts from. A file that cannot be read now must not be replaced.
    $found = Read-OwnPresets
    if ($found.Problem -eq 'unreadable') { throw 'The file with your presets cannot be read now' }
    $found.Items
}

function Save-OwnPreset {
    <#  -Preset as Get-AllPresets gives them; one without an own id becomes a new
        one. -> its id. Throws when it was not saved. #>
    param([hashtable] $Preset)
    $new = @{ id = [string]$Preset.Id; name = ConvertTo-PresetName $Preset.Name }
    if (-not $new.name) { throw 'A preset needs a name' }
    foreach ($kind in $PresetKinds) {
        $seen = @{}
        $new[$kind] = @(Get-PresetIds $Preset $kind | Where-Object { (Test-PresetItemId $_) -and -not $seen[$_] } |
            ForEach-Object { $seen[$_] = $true; $_ } | Select-Object -First $PresetIdMost)
    }
    if (-not ($new.apps.Count + $new.tweaks.Count + $new.scripts.Count)) { throw 'A preset needs at least one item' }
    $items = @(Get-OwnPresetsToChange)
    $at = -1
    for ($i = 0; $i -lt $items.Count; $i++) { if ($items[$i].id -ceq $new.id) { $at = $i } }
    if ($at -ge 0) { $items[$at] = $new }
    else {
        if ($items.Count -ge $OwnPresetMost) { throw 'There can be no more than 100 own presets' }
        do { $new.id = 'own.' + [guid]::NewGuid().ToString('N').Substring(0, 8) } while (@($items | Where-Object { $_.id -eq $new.id }).Count)
        $items += $new
    }
    Write-OwnPresets $items
    $new.id
}

function Remove-OwnPreset {
    # Throws when the file could not be written. One that is gone is no error.
    param([string] $Id)
    $items = @(Get-OwnPresetsToChange)
    $left = @($items | Where-Object { $_.id -cne $Id })
    if ($left.Count -lt $items.Count) { Write-OwnPresets $left }
}

function New-PresetEntry {
    # Sorts ids into those the catalog has and Unknown, as "kind:id".
    param([string] $Id, [string] $Name, [bool] $Own, [string] $Icon, $Source)
    $preset = @{ Id = $Id; Name = $Name; Own = $Own; Icon = $Icon; Unknown = @() }
    foreach ($kind in $PresetKinds) {
        $known = @{}
        if ($Toolbox.Manifest) { foreach ($item in @($Toolbox.Manifest[$kind])) { if ($item) { $known[[string]$item.id] = [string]$item.id } } }
        $preset[$kind] = @(foreach ($item in @($Source[$kind] | Where-Object { $_ } | Select-Object -Unique)) {
            if ($known[[string]$item]) { $known[[string]$item] } else { $preset.Unknown += "${kind}:$item" }
        })
    }
    $preset
}

function Get-AllPresets {
    <#  -> @{ Id; Name; Own; Icon; Apps; Tweaks; Scripts; Unknown } of every preset,
        the own ones first. Apps, Tweaks and Scripts are ids the catalog has. #>
    foreach ($entry in (Read-OwnPresets).Items) { New-PresetEntry $entry.id $entry.name $true 'star' $entry }
    if (-not $Toolbox.Manifest) { return }
    foreach ($entry in @($Toolbox.Manifest['presets'] | Where-Object { $_ })) {
        $icon = [string]$entry['icon']
        if (-not $icon -or -not $IconData[$icon]) { $icon = 'box-multiple' }
        New-PresetEntry $entry['id'] (Get-EntryName $entry) $false $icon $entry
    }
}

function Get-PresetIds {
    # Every id of one kind, those the catalog does not have at the end.
    param([hashtable] $Preset, [string] $Kind)
    $Preset[$Kind] | Where-Object { $_ }
    foreach ($entry in $Preset.Unknown) { if ($entry -like "${Kind}:*") { $entry.Substring($Kind.Length + 1) } }
}

function Get-PresetStatus {
    <#  -> @{ Missing; Total; Known; Unknown } of the apps and tweaks. Known is
        $false while the PC is still being read, and when Unknown apps could not
        be told: they are not in place, but not known to be missing. Scripts are not counted: nothing tells whether
        one has run. An id the catalog does not have counts as missing. #>
    param([hashtable] $Preset, [hashtable] $TweakStates = $Ui.TweakStates)
    $catalog = if ($Toolbox.Manifest) { $Toolbox.Manifest } else { @{} }
    $only = @{ apps = $Preset.Apps; tweaks = $Preset.Tweaks; scripts = @() }
    $total = @(Get-PresetIds $Preset 'apps').Count + @(Get-PresetIds $Preset 'tweaks').Count
    $apps = Get-PlanAppIndex @($catalog['apps'])
    $unread = @($Preset.Apps | Where-Object { $apps[$_] -and -not $apps[$_].ContainsKey('installed') -and -not $apps[$_]['update'] }) +
              @($Preset.Tweaks | Where-Object { -not $TweakStates -or -not $TweakStates.ContainsKey($_) })
    $unknown = @($Preset.Apps | Where-Object { $apps[$_] -and (Test-InstalledUnknown $apps[$_]) }).Count
    @{ Missing = $total - (Get-PresetSteps -Preset $only -Manifest $catalog -TweakStates $TweakStates).Skipped
       Total = $total; Known = -not $unread.Count -and -not $unknown; Unknown = $(if ($unread.Count) { 0 } else { $unknown }) }
}

function New-PresetFromPc {
    # -> a preset that is not saved: what is installed here and which tweaks are on.
    param([hashtable] $TweakStates = $Ui.TweakStates)
    $catalog = if ($Toolbox.Manifest) { $Toolbox.Manifest } else { @{} }
    New-PresetEntry '' (ConvertTo-PresetName $env:COMPUTERNAME) $true 'star' @{
        apps = @(Get-ExportableApps $catalog['apps'])
        tweaks = @($catalog['tweaks'] | Where-Object { $_ -and $TweakStates -and $TweakStates[[string]$_.id] -eq 'on' } | ForEach-Object { [string]$_.id })
    }
}
