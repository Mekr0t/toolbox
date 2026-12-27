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

    $list = @{ Name = [string]$data.name -replace '[\x00-\x1f]', ' '; Unknown = @() }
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
        $list[$kind] = @(foreach ($id in $values) {
            if ($id -isnot [string]) { throw "`"$kind`" must be a list of ids" }
            if ($seen.ContainsKey($id)) { continue }
            $seen[$id] = $true
            if ($known.ContainsKey($id)) { $known[$id]; continue }
            $shown = $id -replace '[\x00-\x1f]', ' '
            if ($shown.Length -gt 60) { $shown = $shown.Substring(0, 60) + '...' }
            $list.Unknown += "${kind}:$shown"
        })
    }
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
