<#
    Builds dist\ from src\ + catalog\ + payloads\.

        .\build.ps1                     # normal build
        .\build.ps1 -Serve              # build, then serve dist\ on :8080 for testing
        .\build.ps1 -BaseUrl http://localhost:8080
        .\build.ps1 -Release -Version 1.3.0  # complete unsigned release

    dist\toolbox.ps1   - the single file your one-liner downloads
    dist\manifest.json - every catalog\**\*.json merged together
    dist\payloads\     - the .ps1 files individual entries pull in

    toolbox.ps1 carries the SHA-256 of the manifest and of every payload and
    refuses anything else. With -Release, dist\ also gets RELEASE and SHA256SUMS
    (sign it with tools\sign-release.ps1) and an http(s) build reads its content
    from <base>/r/<version>/.
#>
[CmdletBinding()]
param(
    [string] $BaseUrl,
    [string] $Version,
    [switch] $Release,
    [string] $OutDir,
    [switch] $Serve,
    [int]    $Port = 8080
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

$configPath = Join-Path $root 'toolbox.config.json'
if (-not (Test-Path $configPath)) {
    Write-Host 'No toolbox.config.json yet. Create it from the example:' -ForegroundColor Yellow
    Write-Host '  copy toolbox.config.example.json toolbox.config.json' -ForegroundColor Cyan
    Write-Host 'then set baseUrl to your own domain.' -ForegroundColor Yellow
    exit 1
}
$config = Get-Content $configPath -Raw | ConvertFrom-Json
if (-not $BaseUrl) { $BaseUrl = $config.baseUrl }
if (-not $Version) { $Version = $config.version }
$dist = Join-Path $root 'dist'
if ($OutDir) {
    $dist = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
    # The folder is deleted first, so only ever an empty one or an earlier build.
    if ((Test-Path -LiteralPath $dist) -and @(Get-ChildItem -LiteralPath $dist -Force).Count -and
        -not (Test-Path -LiteralPath (Join-Path $dist 'manifest.json'))) {
        throw "$dist is not empty and not an earlier build"
    }
}

. (Join-Path $root 'src\20-Util.ps1')            # Get-TextHash, as the client computes it
. (Join-Path $root 'tools\release-lib.ps1')
. (Join-Path $root 'src\52-Apps.ps1')            # Assert-Requirements
. (Join-Path $root 'src\69-Icons.ps1')           # $IconData

# Both end up between single quotes in the script, where PowerShell takes
# U+2018 to U+201B for an apostrophe too.
if ("$BaseUrl$Version" -match "['\u2018-\u201B\s]") { throw 'baseUrl and version must not contain quotes or spaces' }
if ($Release) {
    if (-not (Test-ReleaseId $Version)) { throw "'$Version' is not a release id such as 1.3.0 or 1.3.0-rc.1" }
    if ($Serve) { throw '-Serve cannot serve a release: it has no r\<id>\ layout' }
}

Remove-Item $dist -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path $dist -Force | Out-Null

function Write-Utf8NoBom {
    # PS 5.1's -Encoding UTF8 writes a byte-order mark. Invoke-RestMethod hands
    # that BOM straight to iex, which dies on "Unexpected token", and
    # ConvertFrom-Json rejects it as an invalid JSON primitive. Neither shows up
    # when the same files are read off disk, because Get-Content strips it.
    param([string] $Path, [string] $Text)
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

# --- 1. catalog -> manifest.json --------------------------------------------

function Assert-Risk {
    # What the window tells people before they change something is never optional.
    param([string] $File, [string] $Kind, $Item)
    $where = "${File}: '$($Item.id)'"
    if ($Item.risk -cnotin 'low', 'advanced', 'high') { throw "$where needs a 'risk' of low, advanced or high" }
    if ($Item.restart -cnotin 'no', 'explorer', 'signout', 'yes') { throw "$where needs a 'restart' of no, explorer, signout or yes" }
    if ($Kind -eq 'scripts') {
        if ($Item.reversible -cnotin 'no', 'partly', 'unneeded') { throw "$where needs a 'reversible' of no, partly or unneeded" }
        return
    }
    foreach ($states in $Item.states, $(if ($Item.sk) { $Item.sk.states } else { $Item.states })) {
        foreach ($key in 'off', 'on') {
            if (-not $states -or $states.$key -isnot [string] -or -not $states.$key.Trim()) { throw "$where needs the texts 'off' and 'on' in 'states'" }
        }
    }
}

function Read-CatalogDir {
    param([string] $Name)
    $dir = Join-Path $root "catalog\$Name"
    if (-not (Test-Path $dir)) { return @() }
    $items = @()
    foreach ($file in Get-ChildItem $dir -Filter *.json | Sort-Object Name) {
        try {
            # PS 5.1 hands a JSON array to the pipeline as ONE object, so @() would
            # wrap it instead of unrolling it.
            $data   = Get-Content $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $parsed = if ($data -is [Array]) { $data } else { @($data) }
        } catch {
            throw "$($file.Name): invalid JSON - $($_.Exception.Message)"
        }
        foreach ($item in $parsed) {
            if (-not $item.id)   { throw "$($file.Name): an entry is missing 'id'" }
            if (-not $item.name) { throw "$($file.Name): '$($item.id)' is missing 'name'" }
            # the Slovak texts: { "name": ..., "description": ... }, both optional
            if ($item.PSObject.Properties['sk']) {
                if ($item.sk -isnot [Management.Automation.PSCustomObject]) { throw "$($file.Name): '$($item.id)' has an 'sk' that is not an object" }
                foreach ($property in $item.sk.PSObject.Properties) {
                    if ($property.Name -ceq 'states' -and $Name -eq 'tweaks') { continue }   # see Assert-Risk
                    if ($property.Name -notin 'name', 'description') { throw "$($file.Name): '$($item.id)' has an unknown key 'sk.$($property.Name)'" }
                    if ($property.Value -isnot [string] -or -not $property.Value.Trim()) { throw "$($file.Name): '$($item.id)' has an empty or non-string 'sk.$($property.Name)'" }
                }
            }
            if ($Name -in 'tweaks', 'scripts') { Assert-Risk $file.Name $Name $item }
            $items += $item
        }
        Write-Host ("  {0,-24} {1,3} entries" -f $file.Name, @($parsed).Count) -ForegroundColor DarkGray
    }
    $items
}

Write-Host 'Catalog:' -ForegroundColor Cyan
$apps    = Read-CatalogDir 'apps'
$tweaks  = Read-CatalogDir 'tweaks'
$scripts = Read-CatalogDir 'scripts'
$presets = @()
$presetFile = Join-Path $root 'catalog\presets.json'
if (Test-Path $presetFile) {
    $data    = Get-Content $presetFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $presets = if ($data -is [Array]) { $data } else { @($data) }
}

# window texts, one file per language
$texts = [ordered]@{}
foreach ($file in Get-ChildItem (Join-Path $root 'catalog\texts') -Filter *.json -ErrorAction SilentlyContinue | Sort-Object Name) {
    try { $texts[$file.BaseName] = Get-Content $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw "$($file.Name): invalid JSON - $($_.Exception.Message)" }
    # a string is one text; an array is the singular and plural forms for Get-PluralText
    foreach ($property in $texts[$file.BaseName].PSObject.Properties) {
        $value = $property.Value
        if ($value -is [string]) {
            if (-not $value.Trim()) { throw "$($file.Name): '$($property.Name)' is empty" }
        } elseif ($value -is [Array]) {
            if ($property.Name -notmatch '^[^|]+\|[^|]+$') { throw "$($file.Name): '$($property.Name)' is an array, so its key must be 'one|many'" }
            $bad = @($value | Where-Object { $_ -isnot [string] -or -not $_.Trim() })
            if (@($value).Count -ne 3 -or $bad) { throw "$($file.Name): '$($property.Name)' must be exactly three non-empty strings" }
        } else {
            throw "$($file.Name): '$($property.Name)' must be a non-empty string or an array of three strings"
        }
    }
}

# app icons, <app id>.png; the window shows initials for an app without one
$icons = [ordered]@{}
foreach ($file in Get-ChildItem (Join-Path $root 'catalog\icons') -Filter *.png -ErrorAction SilentlyContinue | Sort-Object Name) {
    if ($apps.id -cnotcontains $file.BaseName) { throw "$($file.Name): there is no app with this id" }
    $bytes = [IO.File]::ReadAllBytes($file.FullName)
    if ($bytes.Length -gt 24KB -or [BitConverter]::ToString($bytes, 0, 4) -ne '89-50-4E-47') { throw "$($file.Name): not a PNG of at most 24 KB" }
    $icons[$file.BaseName] = [Convert]::ToBase64String($bytes)
}

# duplicate ids would make presets ambiguous
foreach ($set in @(@{ N = 'apps'; V = $apps }, @{ N = 'tweaks'; V = $tweaks }, @{ N = 'scripts'; V = $scripts })) {
    $dupes = $set.V | Group-Object id | Where-Object Count -gt 1
    if ($dupes) { throw "duplicate $($set.N) id(s): $($dupes.Name -join ', ')" }
}

Assert-Requirements $apps
foreach ($app in $apps) {
    if ($app.PSObject.Properties['fix'] -and $scripts.id -cnotcontains $app.fix) { throw "app '$($app.id)' has a 'fix' that is not a script: '$($app.fix)'" }
}

# presets referencing entries that no longer exist are a warning, not an error
$known = @{ apps = $apps.id; tweaks = $tweaks.id; scripts = $scripts.id }
foreach ($preset in $presets) {
    if ($preset.PSObject.Properties['icon'] -and ($preset.icon -isnot [string] -or $IconData.Keys -cnotcontains $preset.icon)) {
        throw "preset '$($preset.id)' has an 'icon' that is not in src\69-Icons.ps1: '$($preset.icon)'"
    }
    foreach ($kind in 'apps', 'tweaks', 'scripts') {
        foreach ($id in @($preset.$kind)) {
            if ($id -and $known[$kind] -notcontains $id) {
                Write-Host "  ! preset '$($preset.name)' references unknown $kind id '$id'" -ForegroundColor Yellow
            }
        }
    }
}

$manifestJson = [ordered]@{
    generated = (Get-Date -Format 'o')
    version   = $Version
    apps      = $apps
    tweaks    = $tweaks
    scripts   = $scripts
    presets   = $presets
    texts     = $texts
    icons     = $icons
} | ConvertTo-Json -Depth 12
# Plain ASCII, so that no server, proxy or editor can damage an accent.
$manifestJson = [regex]::Replace($manifestJson, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
Write-Utf8NoBom -Path (Join-Path $dist 'manifest.json') -Text $manifestJson

# --- 2. payloads -------------------------------------------------------------

Copy-Item (Join-Path $root 'payloads') (Join-Path $dist 'payloads') -Recurse -Force

$hashed = @(@{ Name = 'manifest.json'; Path = (Join-Path $dist 'manifest.json') })
if (Get-ChildItem (Join-Path $dist 'payloads') -Directory) { throw 'payloads\ must not contain folders' }
foreach ($file in Get-ChildItem (Join-Path $dist 'payloads') -File | Sort-Object Name) {
    $name = 'payloads/' + $file.Name
    if ($name -cnotmatch $ReleaseFilePattern) { throw "unsupported payload name: $name" }
    $hashed += @{ Name = $name; Path = $file.FullName }
}
$fileHashes = @($hashed | ForEach-Object {
    "    '{0}' = '{1}'" -f $_.Name, (Get-TextHash ([IO.File]::ReadAllText($_.Path)))
}) -join "`n"

# --- 3. src -> toolbox.ps1 ---------------------------------------------------

Write-Host 'Source:' -ForegroundColor Cyan
$parts = Get-ChildItem (Join-Path $root 'src') -Filter *.ps1 | Sort-Object Name
$sb    = New-Object Text.StringBuilder
[void]$sb.AppendLine("# Toolbox $Version - built $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
[void]$sb.AppendLine("# Generated by build.ps1 - edit src\*.ps1 instead.")
foreach ($part in $parts) {
    [void]$sb.AppendLine("`n#region $($part.Name)")
    [void]$sb.AppendLine((Get-Content $part.FullName -Raw))
    [void]$sb.AppendLine("#endregion")
    Write-Host ("  {0,-24} {1,4} lines" -f $part.Name, (Get-Content $part.FullName).Count) -ForegroundColor DarkGray
}

$code = $sb.ToString()
foreach ($placeholder in '#{{FILE_HASHES}}', '{{SELF_HASH}}', '{{RELEASE_ID}}') {
    if ([regex]::Matches($code, [regex]::Escape($placeholder)).Count -ne 1) {
        throw "src must contain $placeholder exactly once"
    }
}
$code = $code.
    Replace('{{BASE_URL}}',   $BaseUrl.TrimEnd('/')).
    Replace('{{VERSION}}',    $Version).
    Replace('{{BUILD_DATE}}', (Get-Date -Format 'yyyy-MM-dd')).
    Replace('{{RELEASE_ID}}', $(if ($Release) { $Version } else { '' })).
    Replace('#{{FILE_HASHES}}', $fileHashes.TrimStart())
# Last: the script's own hash is taken with this placeholder still in place.
$code = $code.Replace('{{SELF_HASH}}', (Get-TextHash $code))

$errors = $null
[void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$null, [ref]$errors)
if ($errors) {
    $errors | ForEach-Object { Write-Host "  $($_)" -ForegroundColor Red }
    throw 'the bundled script does not parse - fix the errors above'
}

Write-Utf8NoBom -Path (Join-Path $dist 'toolbox.ps1') -Text $code

# --- 4. preset shortcuts ------------------------------------------------------
# Caddy tries `{path}/toolbox.ps1` before falling back to `{path}` (see
# server/Caddyfile), so dist\<preset-id>\toolbox.ps1 makes
# `irm $BaseUrl/<preset-id> | iex` install that preset headless, no env var
# or GUI needed.

foreach ($preset in $presets) {
    # A folder name next to r\ and payloads\ on the server.
    if ($preset.id -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_-]*\z' -or $preset.id -in 'r', 'payloads') {
        throw "preset id '$($preset.id)' cannot be used as a folder name"
    }
    $presetDir = Join-Path $dist $preset.id
    New-Item -ItemType Directory -Path $presetDir -Force | Out-Null
    $presetCode = "`$env:TOOLBOX_PRESET = '$($preset.id)'`n" + $code
    Write-Utf8NoBom -Path (Join-Path $presetDir 'toolbox.ps1') -Text $presetCode
}

# --- 5. release metadata -------------------------------------------------------

if ($Release) {
    Write-Utf8NoBom -Path (Join-Path $dist 'RELEASE') -Text $Version
    Write-ReleaseSums $dist
    [void](Assert-ReleaseContent -Path $dist -Expect $Version)
}

$size = [Math]::Round((Get-Item (Join-Path $dist 'toolbox.ps1')).Length / 1KB, 1)
Write-Host ''
$what = if ($Release) { "release $Version (unsigned)" } else { $Version }
Write-Host "Built $dist\toolbox.ps1, $what ($size KB) for $BaseUrl" -ForegroundColor Green
Write-Host "  $(@($apps).Count) apps  $(@($tweaks).Count) tweaks  $(@($scripts).Count) scripts  $(@($presets).Count) presets" -ForegroundColor DarkGray
Write-Host ''
Write-Host "One-liner:  irm $BaseUrl | iex" -ForegroundColor Cyan
if ($presets) {
    Write-Host 'Preset shortcuts:' -ForegroundColor Cyan
    foreach ($preset in $presets) {
        Write-Host "  irm $BaseUrl/$($preset.id) | iex   ($($preset.name))" -ForegroundColor DarkGray
    }
}

if ($Serve) { & (Join-Path $root 'tools\serve.ps1') -Port $Port }
