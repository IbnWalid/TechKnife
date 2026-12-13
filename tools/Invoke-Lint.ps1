<#
.SYNOPSIS
    Lance PSScriptAnalyzer sur les fichiers PowerShell du dépôt.
.DESCRIPTION
    Analyse les fichiers .ps1, .psm1 et .psd1 avec PSScriptAnalyzerSettings.psd1.
    Le dossier tests/fixtures (fichiers volontairement fautifs) est ignoré.
    Bloquants : Warning, Error et ParseError (fichier illisible pour PowerShell).
    Code retour : 0 si aucun problème bloquant, 1 sinon, 2 si PSScriptAnalyzer manque.
.PARAMETER Path
    Dossier à analyser. Par défaut : la racine du dépôt.
.EXAMPLE
    pwsh -NoProfile -File tools/Invoke-Lint.ps1
#>
[CmdletBinding()]
param(
    [string] $Path
)

$ErrorActionPreference = 'Stop'

# $PSScriptRoot est vide dans les valeurs par défaut de param en Windows PowerShell 5.1.
if (-not $Path) {
    $Path = Split-Path -Parent $PSScriptRoot
}

if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
    Write-Error -Message 'PSScriptAnalyzer est introuvable. Installez-le : Install-Module PSScriptAnalyzer -Scope CurrentUser' -ErrorAction Continue
    exit 2
}
Import-Module PSScriptAnalyzer

$racineDepot = Split-Path -Parent $PSScriptRoot
$reglages = Join-Path $racineDepot 'PSScriptAnalyzerSettings.psd1'
$racine = (Resolve-Path -LiteralPath $Path).ProviderPath
$separateur = [System.IO.Path]::DirectorySeparatorChar
$exclus = @(
    ($separateur + '.git' + $separateur),
    ($separateur + 'tests' + $separateur + 'fixtures' + $separateur)
)

$fichiers = Get-ChildItem -LiteralPath $racine -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
    Where-Object {
        $chemin = $_.FullName
        -not ($exclus | Where-Object { $chemin.Contains($_) })
    }

# Sévérités imposées ici, quels que soient les réglages : sans ParseError, un fichier
# syntaxiquement invalide (ex. syntaxe PowerShell 7 lue par 5.1) passerait sans erreur.
$severitesBloquantes = @('Error', 'Warning', 'ParseError')

$resultats = @()
foreach ($fichier in $fichiers) {
    $resultats += Invoke-ScriptAnalyzer -Path $fichier.FullName -Settings $reglages -Severity $severitesBloquantes
}

$nbFichiers = @($fichiers).Count
if ($resultats.Count -eq 0) {
    Write-Output "Lint OK : $nbFichiers fichier(s) analysé(s), aucun problème."
    exit 0
}

$resultats |
    Sort-Object -Property ScriptPath, Line |
    Format-Table -AutoSize -Property Severity, RuleName, ScriptName, Line, Message |
    Out-String -Width 200 |
    Write-Output
Write-Output "Lint en échec : $($resultats.Count) problème(s) dans $nbFichiers fichier(s) analysé(s)."
exit 1
