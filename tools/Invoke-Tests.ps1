<#
.SYNOPSIS
    Lance les tests Pester du dépôt (Pester 6 minimum).
.DESCRIPTION
    Importe Pester avec -MinimumVersion 6.0 pour ne jamais charger le Pester 3.4
    livré avec Windows, puis exécute tests/pester via New-PesterConfiguration.
    Code retour : 0 si tout passe, 1 en cas d'échec, 2 si Pester 6 manque.
.PARAMETER Path
    Dossier ou fichier de tests. Par défaut : tests/pester.
.PARAMETER ResultPath
    Fichier de résultats NUnit XML à écrire (ex. TestResults/pester.xml). Facultatif.
.PARAMETER PesterPath
    Dossier d'un module Pester 6 à charger s'il n'est pas dans PSModulePath. Facultatif.
    Transmis aux processus enfants (tests de l'outillage) par la variable TK_PESTER_PATH.
.EXAMPLE
    pwsh -NoProfile -File tools/Invoke-Tests.ps1
#>
[CmdletBinding()]
param(
    [string] $Path,

    [string] $ResultPath,

    [string] $PesterPath
)

$ErrorActionPreference = 'Stop'

# $PSScriptRoot est vide dans les valeurs par défaut de param en Windows PowerShell 5.1.
if (-not $Path) {
    $Path = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'tests') 'pester'
}

try {
    $module = 'Pester'
    if (-not $PesterPath) {
        $PesterPath = $env:TK_PESTER_PATH
    }
    if ($PesterPath) {
        $env:TK_PESTER_PATH = $PesterPath
        $module = Join-Path $PesterPath 'Pester.psd1'
    }
    Import-Module -Name $module -MinimumVersion 6.0 -ErrorAction Stop
}
catch {
    Write-Error -Message "Pester 6 ou plus est introuvable : $($_.Exception.Message)" -ErrorAction Continue
    exit 2
}

$versionPester = (Get-Module -Name Pester).Version
Write-Output "PowerShell $($PSVersionTable.PSVersion) - Pester $versionPester"

$configuration = New-PesterConfiguration
$configuration.Run.Path = $Path
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Detailed'
if ($ResultPath) {
    $dossierResultats = Split-Path -Parent $ResultPath
    if ($dossierResultats -and -not (Test-Path -LiteralPath $dossierResultats)) {
        $null = New-Item -ItemType Directory -Path $dossierResultats -Force
    }
    $configuration.TestResult.Enabled = $true
    $configuration.TestResult.OutputFormat = 'NUnitXml'
    $configuration.TestResult.OutputPath = $ResultPath
}

$resultat = Invoke-Pester -Configuration $configuration

if ($null -eq $resultat) {
    Write-Output 'Tests en échec : Pester n''a produit aucun résultat.'
    exit 1
}
if ($resultat.Result -ne 'Passed' -or $resultat.FailedCount -gt 0) {
    Write-Output "Tests en échec : $($resultat.FailedCount) échec(s), $($resultat.PassedCount) réussi(s)."
    exit 1
}
Write-Output "Tests OK : $($resultat.PassedCount) réussi(s), $($resultat.SkippedCount) ignoré(s)."
exit 0
