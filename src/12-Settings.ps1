# =============================================================================
#  Toolbox :: window settings
# =============================================================================
# One small file per Windows account in the data folder. That folder is locked
# down to administrators before the window opens, so nothing without elevation
# can plant a file or a link there. Only the values listed here are ever used,
# whatever the file says.

$SettingRules = [ordered]@{
    theme     = @{ Default = 'system'; Allowed = 'system', 'dark', 'light' }
    language  = @{ Default = 'system'; Allowed = 'system', 'en', 'sk' }
    start     = @{ Default = 'home';   Allowed = 'home', 'apps', 'updates', 'tweaks', 'scripts', 'presets', 'history', 'backups' }
    compact   = @{ Default = $false }
    navOpen   = @{ Default = $true }
    maximized = @{ Default = $false }
    restorePoint = @{ Default = $true }
    confirmRisk  = @{ Default = $true }
    manager      = @{ Default = 'winget'; Allowed = 'winget', 'choco' }   # which of the two is tried first
    addNeeds     = @{ Default = $true }
    skipInstalled = @{ Default = $true }
    retries      = @{ Default = 1; Min = 0; Max = 2 }
    keepHistory  = @{ Default = 'all'; Allowed = 'all', '365', '90' }     # days
    diagnostic   = @{ Default = $false }
    width     = @{ Default = 1280; Min = 960; Max = 10000 }
    height    = @{ Default = 800;  Min = 640; Max = 10000 }
    # A list: ids of the favourite apps.
    favourites = @{ Default = @(); Pattern = '\A[a-z0-9][a-z0-9-]{0,63}\z'; Max = 200 }
}
$Settings = @{}

function Get-SettingsPath {
    if ($Toolbox.SettingsFile) { return $Toolbox.SettingsFile }
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Join-Path $Toolbox.DataDir "settings-$sid.json"
}

function ConvertTo-SettingValue {
    # -> the value in the type of its default, or nothing when it is not allowed.
    param([string] $Name, $Value)
    $rule = $SettingRules[$Name]
    if (-not $rule) { return }
    if ($rule.Pattern) {
        if ($Value -isnot [Array]) { return }
        # Anything that is not an id is ignored; so are repeats and the excess.
        $seen = New-Object 'System.Collections.Generic.HashSet[string]'
        $list = @(foreach ($entry in $Value) {
            if ($entry -is [string] -and $entry -cmatch $rule.Pattern -and $seen.Count -lt $rule.Max -and $seen.Add($entry)) { $entry }
        })
        return , ([object[]]$list)
    }
    if ($rule.Default -is [bool]) { if ($Value -is [bool]) { return $Value }; return }
    if ($rule.Default -is [int]) {
        if (($Value -is [int] -or $Value -is [long] -or $Value -is [double]) -and $Value -ge $rule.Min -and $Value -le $rule.Max) { return [int]$Value }
        return
    }
    if ($Value -is [string]) { $rule.Allowed | Where-Object { $_ -ceq $Value } }
}

function Read-Settings {
    # Fills $Settings. A missing, damaged or foreign file means the defaults.
    $data = $null
    try {
        $file = New-Object IO.FileInfo((Get-SettingsPath))
        if ($file.Exists -and $file.Length -le 64KB) { $data = ConvertFrom-Json ([IO.File]::ReadAllText($file.FullName)) }
    } catch { }
    foreach ($name in $SettingRules.Keys) {
        $value = $null
        $property = if ($data -is [Management.Automation.PSCustomObject]) { $data.PSObject.Properties[$name] }
        if ($property) { $value = ConvertTo-SettingValue $name $property.Value }
        $Settings[$name] = if ($null -eq $value) { $SettingRules[$name].Default } else { $value }
        if ($SettingRules[$name].Pattern) { $Settings[$name] = [object[]]@($Settings[$name] | Where-Object { $_ }) }
    }
}

function Set-Setting {
    # Changes one setting and saves the file. -> $false when it was not saved.
    param([string] $Name, $Value)
    $checked = ConvertTo-SettingValue $Name $Value
    if ($null -eq $checked) { throw "setting '$Name' cannot be '$Value'" }
    $same = if ($SettingRules[$Name].Pattern) { ($Settings[$Name] -join ',') -ceq ($checked -join ',') } else { $Settings[$Name] -ceq $checked }
    if ($same) { return $true }
    $Settings[$Name] = $checked
    $out = [ordered]@{ schema = 1 }
    foreach ($key in $SettingRules.Keys) { $out[$key] = $Settings[$key] }
    try { Write-AtomicFile -Path (Get-SettingsPath) -Text (ConvertTo-Json -InputObject $out); $true }
    catch { Write-Log "The settings were not saved: $($_.Exception.Message)" 'warn'; $false }
}
