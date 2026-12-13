@{
    # Règles par défaut de PSScriptAnalyzer, plus la compatibilité de syntaxe.
    # PSUseBOMForUnicodeEncodedFile (règle par défaut) impose le BOM
    # dès qu'un fichier contient des caractères non ASCII (accents).
    IncludeDefaultRules = $true
    # ParseError : un fichier que PowerShell ne sait pas lire doit être signalé.
    Severity            = @('Error', 'Warning', 'ParseError')
    ExcludeRules        = @()

    Rules               = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1', '7.0')
        }
    }
}
