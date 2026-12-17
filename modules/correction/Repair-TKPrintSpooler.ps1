# .TOOLKIT
# Name: Débloquer l'impression
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Arrête le spouleur, purge les documents bloqués, le relance.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Débloque l'impression : arrêt du spouleur, purge de la file, redémarrage, contrôle.
.DESCRIPTION
    Un document bloqué en tête de file empêche tous les suivants de s'imprimer. La correction
    arrête le service Spouleur d'impression, supprime les documents en attente (uniquement
    dans C:\Windows\System32\spool\PRINTERS), puis relance le service et vérifie son état.
    Le service est relancé même si la purge échoue. Les imprimantes installées sont conservées.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Repair-TKPrintSpooler.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

function Get-TKSpoolService {
    <# .SYNOPSIS Service Spouleur (Win32_Service), ou $null s'il n'existe pas. #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_Service -Filter "Name='Spooler'" -ErrorAction Stop
}

function Get-TKSpoolFolder {
    <# .SYNOPSIS Dossier des documents en attente : le seul où la purge est autorisée. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return [System.IO.Path]::Combine([string] $env:SystemRoot, 'System32', 'spool', 'PRINTERS')
}

function Get-TKSpoolJobCount {
    <# .SYNOPSIS Nombre de documents en attente (fichiers .SPL), ou « inconnu » sans les droits. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    if (-not (Test-TKAdmin)) {
        return 'inconnu sans les droits administrateur'
    }
    return [string] @((Get-TKOldFile -Path (Get-TKSpoolFolder) -Days 0).Files | Where-Object { $_.Extension -eq '.SPL' }).Count
}

function Start-TKSpoolService {
    <# .SYNOPSIS Démarre le spouleur et vérifie qu'il tourne encore quelques secondes après. #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()
    if ($PSCmdlet.ShouldProcess('Spooler', 'Démarrer')) {
        Start-Service -Name Spooler -ErrorAction Stop
        # Un pilote défectueux fait souvent retomber le service juste après son démarrage.
        Start-Sleep -Seconds 3
        $etat = [string] (Get-TKSpoolService).State
        if ($etat -ne 'Running') {
            throw "le spouleur s'est arrêté à nouveau (état : $etat) : pilote d'imprimante défectueux probable, escalader en N2."
        }
        [pscustomobject]@{ Resume = 'le spouleur fonctionne' }
    }
}

function Get-TKPrintSpoolerPlan {
    <# .SYNOPSIS Plan de la correction : arrêt, purge, redémarrage contrôlé. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $dossier = Get-TKSpoolFolder
    return @{
        Title        = 'Débloquer l''impression'
        RequireAdmin = $true
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.'; return }
            $service = Get-TKSpoolService
            if (-not $service) { 'le service Spouleur d''impression est absent de cette machine.' }
            elseif ([string] $service.StartMode -eq 'Disabled') {
                'le service Spouleur d''impression est désactivé, peut-être volontairement : à voir avec le responsable informatique.'
            }
        }
        Steps        = @(
            @{
                Description = 'Arrêter le service Spouleur d''impression'
                Cible       = 'Service Spooler'
                Impact      = 'Plus aucune impression pendant environ 15 secondes.'
                Skip        = { if ([string] (Get-TKSpoolService).State -eq 'Stopped') { 'service déjà arrêté' } }
                Script      = { Stop-Service -Name Spooler -Force -ErrorAction Stop }
            },
            @{
                Description = 'Supprimer les documents en attente d''impression'
                Cible       = $dossier
                Impact      = 'Tous les documents en attente sont perdus, pour toutes les imprimantes : il faudra relancer leur impression.'
                Arguments   = @($dossier)
                Preview     = { "Aperçu : documents en attente : $(Get-TKSpoolJobCount)" }
                Script      = {
                    param($Dossier)
                    Remove-TKOldFile -Path $Dossier -AllowedRoot $Dossier -Days 0 -Confirm:$false
                }
            },
            @{
                Description = 'Redémarrer le service et vérifier qu''il reste en marche'
                Cible       = 'Service Spooler'
                Always      = $true
                Script      = { Start-TKSpoolService -Confirm:$false }
            })
        Measure      = {
            [ordered]@{
                'État du spouleur'     = [string] (Get-TKSpoolService).State
                'Documents en attente' = Get-TKSpoolJobCount
            }
        }
        Compare      = {
            param($Avant, $Apres)
            "spouleur : $($Avant['État du spouleur']) puis $($Apres['État du spouleur']) ; documents en attente : $($Avant['Documents en attente']) puis $($Apres['Documents en attente'])."
        }
        Rollback     = 'impossible pour les documents en attente (à réimprimer). Les imprimantes et leurs pilotes ne sont pas modifiés.'
        NextStep     = 'imprimer une page de test avec l''utilisateur.'
    }
}

function Invoke-TKPrintSpooler {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKPrintSpoolerPlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKPrintSpooler -DryRun:$DryRun -Force:$Force -Report $Report)
}
