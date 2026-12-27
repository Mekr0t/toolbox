# Return only known, previously published Toolbox files absent from this build.
function Get-ObsoleteToolboxFiles {
    param($Previous, [string] $Dist)
    $known = @()
    foreach ($preset in $Previous.presets) {
        if ($preset.id -cmatch '^[a-zA-Z0-9_-]+\z') { $known += "$($preset.id)/toolbox.ps1" }
    }
    foreach ($item in @($Previous.apps) + @($Previous.tweaks) + @($Previous.scripts)) {
        foreach ($path in @($item.apply,$item.undo,$item.run) + @($item.install.path) + @($item.uninstall.path)) {
            if ($path -cmatch '^payloads/[a-zA-Z0-9_-]+\.ps1\z') { $known += $path }
        }
    }
    foreach ($path in ($known | Sort-Object -Unique)) {
        if (-not (Test-Path -LiteralPath (Join-Path $Dist $path))) { $path }
    }
}
