# .TOOLKIT
# Name: Synchroniser l'heure
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Remet l'horloge à l'heure depuis la source configurée.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Synchronise l'horloge du poste avec sa source de temps et mesure l'écart avant et après.
.DESCRIPTION
    Démarre le service Temps Windows s'il est arrêté, puis demande une synchronisation
    (w32tm /resync). La source de temps configurée (domaine ou serveur NTP) n'est pas modifiée.
    Une horloge fausse de plus de 5 minutes empêche l'ouverture de session sur un domaine.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Sync-TKTime.ps1 -DryRun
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

function Get-TKTimeService {
    <# .SYNOPSIS Service Temps Windows (Win32_Service). #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_Service -Filter "Name='W32Time'" -ErrorAction Stop
}

function Get-TKTimeText {
    <# .SYNOPSIS Écart d'heure mesuré, sous forme de texte. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $ecart = Get-TKTimeOffset -Source (Get-TKTimeSource) -Membership (Get-TKDomainMembership)
    if ($null -eq $ecart) {
        return 'non mesuré (source de temps injoignable)'
    }
    $valeur = [math]::Round([math]::Abs([double] $ecart), 1).ToString([System.Globalization.CultureInfo]::InvariantCulture)
    return ($valeur.Replace('.', ',') + ' s')
}

function Invoke-TKTimeResync {
    <# .SYNOPSIS Demande la synchronisation (w32tm /resync) ; erreur claire si elle échoue. #>
    [CmdletBinding()]
    param()
    $r = Invoke-TKNativeCommand -FilePath 'w32tm.exe' -ArgumentList @('/resync')
    if ($r.ExitCode -ne 0) {
        throw "w32tm a renvoyé le code $($r.ExitCode) : $(@($r.Lines)[-1])"
    }
    [pscustomobject]@{ Resume = 'heure synchronisée' }
}

function Get-TKTimePlan {
    <# .SYNOPSIS Plan de la correction : service, synchronisation. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        Title        = 'Synchroniser l''heure'
        RequireAdmin = $true
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.'; return }
            $service = Get-TKTimeService
            if (-not $service) { 'le service Temps Windows est absent de cette machine.' }
            elseif ([string] $service.StartMode -eq 'Disabled') { 'le service Temps Windows est désactivé : escalader en N2.' }
            elseif ((Get-TKTimeSource) -eq 'aucune') { 'aucune source de temps n''est configurée sur ce poste : escalader en N2.' }
        }
        Steps        = @(
            @{
                Description = 'Démarrer le service Temps Windows'
                Cible       = 'Service W32Time'
                Skip        = { if ([string] (Get-TKTimeService).State -eq 'Running') { 'service déjà démarré' } }
                Script      = { Start-Service -Name W32Time -ErrorAction Stop }
            },
            @{
                Description = 'Synchroniser l''horloge avec la source de temps configurée'
                Cible       = 'Horloge du poste'
                Impact      = 'L''heure affichée peut changer d''un coup ; un logiciel de pointage ou de caisse ouvert peut le signaler.'
                Script      = { Invoke-TKTimeResync }
            })
        Measure      = { [ordered]@{ 'Écart avec la source de temps' = Get-TKTimeText } }
        Compare      = {
            param($Avant, $Apres)
            $cle = 'Écart avec la source de temps'
            "écart d'heure : $($Avant[$cle]) avant, $($Apres[$cle]) après."
        }
        Rollback     = 'inutile en général ; l''heure peut être réglée à la main dans Paramètres > Heure et langue.'
    }
}

function Invoke-TKTime {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKTimePlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTime -DryRun:$DryRun -Force:$Force -Report $Report)
}
