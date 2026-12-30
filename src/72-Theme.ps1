# =============================================================================
#  Toolbox :: window colours
# =============================================================================

$Palettes = @{
    dark = @{
        Bg = '#111317'; Side = '#171A20'; Card = '#1C2027'; Hov = '#252B35'; Line = '#303640'; Fg = '#F1F5F9'
        Muted = '#A1AAB8'; Primary = '#2563EB'; OnBtn = '#FFFFFF'; Acc = '#83B4FF'; Amber = '#FBBF24'; Ok = '#4ADE80'
        Red = '#F87171'; Sel = '#1D2A44'; Logo = '#2F6FF0'; Logo2 = '#83B4FF'; CloseHover = '#C42B1C'
    }
    light = @{
        Bg = '#F7F8FA'; Side = '#ECEFF3'; Card = '#FFFFFF'; Hov = '#DFE5ED'; Line = '#D8DDE5'; Fg = '#161A20'
        Muted = '#566070'; Primary = '#2563EB'; OnBtn = '#FFFFFF'; Acc = '#1D4ED8'; Amber = '#8A5300'; Ok = '#15703A'
        Red = '#B42318'; Sel = '#DEE8FC'; Logo = '#2563EB'; Logo2 = '#174AB8'; CloseHover = '#C42B1C'
    }
}

function Get-SystemTheme {
    $value = try {
        (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -ErrorAction Stop).AppsUseLightTheme
    } catch { $null }
    if ($value -eq 0) { 'dark' } else { 'light' }
}

function Resolve-Theme {
    param([string] $Setting)
    if ($Setting -in 'dark', 'light') { return $Setting }
    Get-SystemTheme
}

function New-ColourBrush {
    param([string] $Hex)
    $brush = New-Object Windows.Media.SolidColorBrush([Windows.Media.ColorConverter]::ConvertFromString($Hex))
    $brush.Freeze()
    $brush
}

function Set-WindowTheme {
    # One merged dictionary, so that a change repaints the window once.
    param([string] $Setting)
    $dictionary = New-Object Windows.ResourceDictionary
    $palette = $Palettes[(Resolve-Theme $Setting)]
    foreach ($name in $palette.Keys) { $dictionary.Add($name, (New-ColourBrush $palette[$name])) }
    $merged = $Ui.Window.Resources.MergedDictionaries
    if ($merged.Count) { $merged[0] = $dictionary } else { $merged.Add($dictionary) }
}

function Set-ColourKey {
    # Ties a text to a colour of the theme, so it follows a later change.
    param($Element, [string] $Key)
    $property = if ($Element -is [Windows.Documents.TextElement]) { [Windows.Documents.TextElement]::ForegroundProperty }
                else { [Windows.Controls.TextBlock]::ForegroundProperty }
    $Element.SetResourceReference($property, $Key)
}

function Set-TaskbarIdentity {
    # Windows groups the window with the console it was started from and shows
    # the icon of that. An identity of its own has to be set before the first
    # window. WPF has the call, but not in public.
    try {
        [void][Windows.Window].Assembly.GetType('Standard.NativeMethods').
            GetMethod('SetCurrentProcessExplicitAppUserModelID', [Reflection.BindingFlags]'Static, NonPublic, Public').
            Invoke($null, @('Toolbox.Window'))
    } catch { }   # only the icon is at stake
}

function New-WindowIcon {
    # The mark as a bitmap, so that the taskbar shows it.
    param([string] $Theme)
    $palette = $Palettes[$Theme]
    $visual = New-Object Windows.Media.DrawingVisual
    $drawing = $visual.RenderOpen()
    $drawing.PushTransform((New-Object Windows.Media.ScaleTransform(2, 2)))
    $pen = New-Object Windows.Media.Pen((New-ColourBrush $palette.Logo2), 3)
    $drawing.DrawGeometry($null, $pen, [Windows.Media.Geometry]::Parse($LogoData.Handle))
    $drawing.DrawGeometry((New-ColourBrush $palette.Logo2), $null, [Windows.Media.Geometry]::Parse($LogoData.Lid))
    $drawing.DrawGeometry((New-ColourBrush $palette.Logo), $null, [Windows.Media.Geometry]::Parse($LogoData.Body))
    $drawing.Close()
    $bitmap = New-Object Windows.Media.Imaging.RenderTargetBitmap(64, 64, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($visual)
    $bitmap.Freeze()
    $bitmap
}
