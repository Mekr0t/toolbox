function Save-ReapplySnapshot {
    param([string] $Folder, [string] $Preset)
    # Snapshot the approved release once. The task never fetches new Toolbox code.
    $manifest = Get-RemoteText 'manifest.json'
    $catalog = $manifest | ConvertFrom-Json
    $selected = @($catalog.presets | Where-Object id -eq $Preset)
    if ($catalog.version -ne $Toolbox.Version -or $selected.Count -ne 1) {
        throw 'Reload Toolbox before scheduling this preset.'
    }
    $files = @('toolbox.ps1','manifest.json','payloads/reapply-local.ps1')
    foreach ($item in @($catalog.tweaks) + @($catalog.scripts) + @($catalog.apps)) {
        foreach ($path in @($item.apply,$item.undo,$item.run) + @($item.install.path) + @($item.uninstall.path)) {
            if (-not $path) { continue }
            if ($path -notmatch '^payloads/[\w-]+\.ps1$') { throw "Unsupported scheduled payload: $path" }
            $files += $path
        }
    }
    New-Item -ItemType Directory -Path (Join-Path $folder 'payloads') -Force | Out-Null
    $hashes = @{}
    foreach ($file in ($files | Sort-Object -Unique)) {
        $text = if ($file -eq 'manifest.json') { $manifest } else { Get-RemoteText $file }
        if (-not $text) { throw "Missing $file" }
        $dest = Join-Path $folder $file
        Set-Content -LiteralPath $dest -Value $text -Encoding UTF8
        $hashes[$file] = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash
    }
    $hashes | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $folder 'hashes.json') -Encoding UTF8
}
