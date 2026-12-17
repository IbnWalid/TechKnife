# .TOOLKIT
# Name: Réappliquer les stratégies de groupe
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Relance gpupdate /force, sans déconnexion ni redémarrage.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Réapplique les stratégies de groupe du domaine (gpupdate /force).
.DESCRIPTION
    Redemande au domaine tous les réglages imposés par l'entreprise (lecteurs, imprimantes,
    sécurité). Aucune déconnexion ni aucun redémarrage n'est déclenché : si un réglage attend
    la prochaine ouverture de session, le module le dit. Réservé aux postes membres d'un domaine.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Update-TKGroupPolicy.ps1 -DryRun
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

function Invoke-TKPolicyUpdate {
    <#
    .SYNOPSIS
        Lance gpupdate /force et interprète son code retour.
    .DESCRIPTION
        gpupdate peut demander s'il faut fermer la session : la réponse envoyée est toujours
        « N » (non). Attente limitée à 5 minutes.
    #>
    [CmdletBinding()]
    param()
    $r = Invoke-TKNativeCommand -FilePath 'gpupdate.exe' -ArgumentList @('/force', '/wait:300') -InputText 'N'
    if ($r.ExitCode -ne 0) {
        throw "gpupdate a renvoyé le code $($r.ExitCode) : vérifier que le poste est sur le réseau de l'entreprise ou le VPN."
    }
    [pscustomobject]@{ Resume = 'stratégies réappliquées' }
}

function Get-TKGroupPolicyPlan {
    <# .SYNOPSIS Plan de la correction : gpupdate /force, sans déconnexion. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        Title        = 'Réappliquer les stratégies de groupe'
        RequireAdmin = $false
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
            elseif (-not (Get-TKDomainMembership).PartOfDomain) { 'ce poste n''est pas membre d''un domaine : il n''a pas de stratégies de groupe à réappliquer.' }
        }
        Steps        = @(
            @{
                Description = 'Réappliquer toutes les stratégies (gpupdate /force)'
                Cible       = 'Stratégies de groupe'
                Impact      = 'Dure jusqu''à quelques minutes. Les lecteurs réseau ou le fond d''écran peuvent se rafraîchir. Ni déconnexion ni redémarrage.'
                Script      = { Invoke-TKPolicyUpdate }
            })
        Measure      = {
            $date = Get-TKLastPolicyDate
            $texte = 'inconnue'
            if ($date) { $texte = ([datetime] $date).ToString('dd/MM/yyyy HH:mm') }
            [ordered]@{ 'Dernière application (ordinateur)' = $texte }
        }
        Compare      = {
            param($Avant, $Apres)
            $cle = 'Dernière application (ordinateur)'
            "dernière application : $($Avant[$cle]) avant, $($Apres[$cle]) après."
        }
        Rollback     = 'inutile : ce sont les réglages décidés par l''entreprise. Les changer se fait sur le domaine (N2).'
        NextStep     = 'si un réglage ne change pas, demander à l''utilisateur de fermer puis rouvrir sa session.'
    }
}

function Invoke-TKGroupPolicy {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKGroupPolicyPlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKGroupPolicy -DryRun:$DryRun -Force:$Force -Report $Report)
}
