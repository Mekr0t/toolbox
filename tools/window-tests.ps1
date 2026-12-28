# The window: navigation, themes, languages, settings page. Part of
# smoke-test.ps1, group 'window'.

Check 'window: icons are valid path data' {
    Add-Type -AssemblyName PresentationCore, WindowsBase
    foreach ($name in $IconData.Keys) { [void][Windows.Media.Geometry]::Parse($IconData[$name]) }
    foreach ($name in $LogoData.Keys) { [void][Windows.Media.Geometry]::Parse($LogoData[$name]) }
    $true
}
