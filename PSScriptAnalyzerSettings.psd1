@{
    # Règles par défaut de PSScriptAnalyzer, plus la compatibilité de syntaxe.
    # PSUseBOMForUnicodeEncodedFile (règle par défaut) impose le BOM
    # dès qu'un fichier contient des caractères non ASCII (accents).
    IncludeDefaultRules = $true
    Severity            = @('Error', 'Warning')
    ExcludeRules        = @()

    Rules               = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
    }
}
