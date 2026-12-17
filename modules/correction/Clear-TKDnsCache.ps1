# .TOOLKIT
# Name: Vider le cache DNS
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Oublie les adresses mémorisées, puis teste une résolution de nom.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Vide le cache DNS du poste et teste la résolution de nom avant et après.
.DESCRIPTION
    Windows mémorise les adresses des sites et serveurs déjà visités. Après un changement de
    serveur ou de réseau, une adresse périmée empêche l'accès. Vider le cache force Windows à
    redemander ces adresses. Aucun réglage n'est modifié.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Clear-TKDnsCache.ps1 -DryRun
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

function Get-TKDnsCacheCount {
    <# .SYNOPSIS Nombre d'entrées du cache DNS. #>
    [CmdletBinding()]
    [OutputType([int])]
    param()
    return @(Get-DnsClientCache -ErrorAction SilentlyContinue).Count
}

function Test-TKDnsCacheResolution {
    <# .SYNOPSIS Résout un nom public et renvoie une phrase : réussie avec le temps, ou échec. #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name
    )
    $chrono = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        $null = [System.Net.Dns]::GetHostAddresses($Name)
        return "réussie en $($chrono.ElapsedMilliseconds) ms"
    }
    catch {
        return 'échec'
    }
}

function Get-TKDnsCachePlan {
    <# .SYNOPSIS Plan de la correction : vider le cache, tester une résolution. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        Title        = 'Vider le cache DNS'
        RequireAdmin = $false
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
            elseif (-not (Get-Command -Name Clear-DnsClientCache -ErrorAction SilentlyContinue)) { 'la commande Clear-DnsClientCache est absente de cette version de Windows.' }
        }
        Steps        = @(
            @{
                Description = 'Vider le cache DNS'
                Cible       = 'Client DNS'
                Impact      = 'Aucune coupure. La première ouverture de chaque site sera un peu plus lente.'
                Script      = { Clear-DnsClientCache -ErrorAction Stop }
            })
        Measure      = {
            [ordered]@{
                'Entrées dans le cache'     = [string] (Get-TKDnsCacheCount)
                'Résolution de example.com' = (Test-TKDnsCacheResolution -Name 'example.com')
            }
        }
        Compare      = {
            param($Avant, $Apres)
            $cle = 'Résolution de example.com'
            if ($Apres[$cle] -eq 'échec') {
                'la résolution de nom échoue toujours : le problème vient du réseau ou du serveur DNS (module « Réseau approfondi »).'
            }
            elseif ($Avant[$cle] -eq 'échec') { "la résolution de nom fonctionne à nouveau ($($Apres[$cle]))." }
            else { "cache vidé, résolution de nom $($Apres[$cle])." }
        }
        Rollback     = 'inutile : le cache se remplit à nouveau tout seul.'
    }
}

function Invoke-TKDnsCache {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKDnsCachePlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKDnsCache -DryRun:$DryRun -Force:$Force -Report $Report)
}
