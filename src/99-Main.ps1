# =============================================================================
#  Toolbox :: entry point
# =============================================================================
$exitCode = 0

try {
    switch ($Toolbox.Mode) {
        'list'     { $exitCode = Show-ToolboxCatalog }
        'headless' { $exitCode = Invoke-ToolboxHeadless }
        'history'  { $exitCode = Show-ToolboxHistory }
        'restore'  { $exitCode = Invoke-ToolboxRestore }
        'retry'    { $exitCode = Invoke-ToolboxRetry }
        'updates'  { $exitCode = Show-ToolboxUpdates }
        'export'   { $exitCode = Export-ToolboxList }
        default    { Show-Toolbox }
    }
} catch {
    Write-Host ''
    Write-Host "Toolbox failed: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray
    Write-Host ''
    Write-Host 'Check that the catalog URL is reachable:' -ForegroundColor Yellow
    Write-Host "  $($Toolbox.ContentBase)/manifest.json" -ForegroundColor Yellow
    $exitCode = 1
    # Only interactive elevated relaunches request a pause.
}

# A relaunched run owns its console window; without this it closes on exit and
# takes the output with it.
if ($Toolbox.KeepOpen) {
    Write-Host ''
    [void](Read-Host 'Press Enter to close')
}

Exit-Toolbox $exitCode
