<#
.SYNOPSIS
    Lance les tests Pester du dépôt (Pester 6 minimum).
.DESCRIPTION
    Importe Pester avec -MinimumVersion 6.0 pour ne jamais charger le Pester 3.4
    livré avec Windows, puis exécute tests/pester via New-PesterConfiguration.
    Code retour : 0 si tout passe, 1 en cas d'échec, 2 si Pester 6 manque.
.PARAMETER Path
    Dossier ou fichier de tests. Par défaut : tests/pester.
.EXAMPLE
    pwsh -NoProfile -File tools/Invoke-Tests.ps1
#>
[CmdletBinding()]
param(
    [string] $Path
)

$ErrorActionPreference = 'Stop'

# $PSScriptRoot est vide dans les valeurs par défaut de param en Windows PowerShell 5.1.
if (-not $Path) {
    $Path = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'tests') 'pester'
}

try {
    Import-Module -Name Pester -MinimumVersion 6.0 -ErrorAction Stop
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
