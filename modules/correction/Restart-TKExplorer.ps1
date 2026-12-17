# .TOOLKIT
# Name: Redémarrer l'Explorateur Windows
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Pour une barre des tâches ou un bureau figé.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Redémarre l'Explorateur Windows de la session (barre des tâches, bureau, fenêtres de dossiers).
.DESCRIPTION
    À utiliser quand la barre des tâches, le menu Démarrer ou le bureau ne répondent plus.
    Seul l'Explorateur de la session en cours est fermé ; Windows le relance de lui-même. Les
    fenêtres de dossiers se ferment, les autres programmes et leurs documents restent ouverts.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Restart-TKExplorer.ps1 -DryRun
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

function Get-TKExplorerProcess {
    <# .SYNOPSIS Processus explorer.exe de la session Windows en cours. #>
    [CmdletBinding()]
    param()
    $session = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
    @(Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $session })
}

function Get-TKExplorerWindowCount {
    <# .SYNOPSIS Nombre de fenêtres de dossiers ouvertes. #>
    [CmdletBinding()]
    [OutputType([int])]
    param()
    $coquille = New-Object -ComObject Shell.Application
    return @($coquille.Windows()).Count
}

function Test-TKExplorerDesktop {
    <# .SYNOPSIS $true si TechKnife tourne dans une session avec un bureau (pas un service ni SSH). #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    return ([System.Diagnostics.Process]::GetCurrentProcess().SessionId -ne 0)
}

function Wait-TKExplorer {
    <#
    .SYNOPSIS
        Attend que Windows relance l'Explorateur ; le lance sinon.
    .DESCRIPTION
        Lancé depuis une session administrateur, l'Explorateur aurait lui aussi ces droits,
        ce qui n'est pas souhaitable : dans ce cas, le module explique comment le relancer.
    #>
    [CmdletBinding()]
    param(
        [int] $Seconds = 10
    )
    for ($i = 0; $i -lt $Seconds; $i++) {
        if (@(Get-TKExplorerProcess).Count -gt 0) {
            return [pscustomobject]@{ Resume = 'l''Explorateur est relancé' }
        }
        Start-Sleep -Seconds 1
    }
    if (Test-TKAdmin) {
        throw 'l''Explorateur n''est pas revenu : Ctrl+Maj+Échap, « Exécuter une nouvelle tâche », taper explorer.exe, sans cocher les droits administrateur.'
    }
    explorer.exe
    Start-Sleep -Seconds 2
    if (@(Get-TKExplorerProcess).Count -eq 0) {
        throw 'l''Explorateur ne démarre pas : redémarrer le poste, puis escalader en N2.'
    }
    return [pscustomobject]@{ Resume = 'l''Explorateur est relancé' }
}

function Get-TKExplorerPlan {
    <# .SYNOPSIS Plan de la correction : fermer l'Explorateur, vérifier son retour. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        Title        = 'Redémarrer l''Explorateur Windows'
        RequireAdmin = $false
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
            elseif (-not (Test-TKExplorerDesktop)) { 'cette session n''a pas de bureau (service ou connexion en ligne de commande).' }
        }
        Steps        = @(
            @{
                Description = 'Fermer l''Explorateur de la session en cours'
                Cible       = 'explorer.exe'
                Impact      = 'Les fenêtres de dossiers vont se fermer et la barre des tâches disparaît quelques secondes. Une copie de fichiers en cours sera interrompue : attendre qu''elle se termine.'
                Preview     = { "Aperçu : $(Get-TKExplorerWindowCount) fenêtre(s) de dossier ouverte(s)" }
                Skip        = { if (@(Get-TKExplorerProcess).Count -eq 0) { 'l''Explorateur n''est pas en cours d''exécution' } }
                Script      = { Get-TKExplorerProcess | Stop-Process -Force -ErrorAction Stop }
            },
            @{
                Description = 'Attendre que l''Explorateur revienne, le relancer sinon'
                Cible       = 'explorer.exe'
                Always      = $true
                Script      = { Wait-TKExplorer }
            })
        Rollback     = 'rien à annuler. Les dossiers fermés peuvent être rouverts normalement.'
    }
}

function Invoke-TKExplorer {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKExplorerPlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKExplorer -DryRun:$DryRun -Force:$Force -Report $Report)
}
