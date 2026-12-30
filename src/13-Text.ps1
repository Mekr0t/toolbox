# =============================================================================
#  Toolbox :: window texts
# =============================================================================
# The window is written in English and the English text is the key: a text
# without a translation simply stays English. Translations are in
# catalog\texts\<language>.json and reach the window inside the manifest. Two
# keys must not differ only in upper and lower case.
#
#   Get-Text 'Installed {0}' $version
#   Get-PluralText $n 'app' 'apps'            -> "3 aplikacie", with the accents
#   Get-ItemText $app 'description'           -> the "sk" block of a catalog entry
#
# The log, the console and the history files stay English in every language.

$TextState = @{ Language = 'en'; Table = @{} }

function Resolve-Language {
    param([string] $Setting)
    if ($Setting -in 'en', 'sk') { return $Setting }
    if ((Get-UICulture).TwoLetterISOLanguageName -in 'sk', 'cs') { 'sk' } else { 'en' }
}

function Set-TextLanguage {
    param([string] $Setting)
    # Without a catalog there are no translations, and dates follow the texts.
    $language = if ($Toolbox.NoCatalog) { 'en' } else { Resolve-Language $Setting }
    $texts = if ($Toolbox.Manifest) { Get-ItemProp $Toolbox.Manifest 'texts' $null }
    $table = if ($texts -is [hashtable]) { $texts[$language] }
    $TextState.Language = $language
    $TextState.Table = if ($table -is [hashtable]) { $table } else { @{} }
}

function Get-Text {
    param([string] $Key, [Parameter(ValueFromRemainingArguments)][object[]] $Values)
    $found = $TextState.Table[$Key]
    if ($found -isnot [string] -or -not $found) { $found = $Key }
    # A single 0 or empty value is a value too.
    if ($null -ne $Values) { $found -f $Values } else { $found }
}

function Get-PluralText {
    # The table holds "app|apps": [one, two to four, five and more]. The count
    # goes in front, or where a text has its {0}.
    param([int] $Count, [string] $One, [string] $Many)
    $forms = @($TextState.Table["$One|$Many"])
    $word = if ($forms.Count -ne 3) { if ($Count -eq 1) { $One } else { $Many } }
            elseif ($Count -eq 1) { $forms[0] }
            elseif ($Count -ge 2 -and $Count -le 4) { $forms[1] }
            else { $forms[2] }
    if ("$One$Many".Contains('{0}')) { $word -f $Count } else { "$Count $word" }
}

function Get-ItemText {
    param([hashtable] $Item, [string] $Name)
    if ($TextState.Language -ne 'en') {
        $block = Get-ItemProp $Item $TextState.Language $null
        if ($block -is [hashtable] -and $block[$Name]) { return [string]$block[$Name] }
    }
    [string](Get-ItemProp $Item $Name '')
}
