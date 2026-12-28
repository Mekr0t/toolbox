# Settings, translations and icons. Part of smoke-test.ps1, group 'texts'.

Check 'texts: the manifest carries the Slovak table' {
    $Toolbox.Manifest.texts.sk -is [hashtable] -and @($Toolbox.Manifest.texts.sk['app|apps']).Count -eq 3
}
