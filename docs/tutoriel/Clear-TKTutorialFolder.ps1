# region extrait entete
# .TOOLKIT
# Name: Tutoriel : vider le dossier d'exemple
# Category: Correction
# Level: N1
# Platform: All
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Exemple du guide « Créer un module » : supprime les fichiers du dossier TechKnife-tutoriel.
# .ENDTOOLKIT
# endregion extrait

<#
.SYNOPSIS
    Correction d'exemple du guide docs/creer-un-module.md : vide le dossier TechKnife-tutoriel.
.DESCRIPTION
    Supprime les fichiers du dossier d'exemple TechKnife-tutoriel (dans le dossier
    temporaire), et rien d'autre : la suppression passe par Remove-TKOldFile, qui refuse tout
    chemin hors du dossier autorisé, les liens et les jonctions. Le dossier lui-même est
    conservé. Ce fichier est testé par tests/pester/Tutoriel.Tests.ps1.
.PARAMETER Folder
    Dossier à vider ; son nom doit être « TechKnife-tutoriel ». Par défaut, celui du
    dossier temporaire. Sert surtout aux tests.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Clear-TKTutorialFolder.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [string] $Folder = '',

    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

function Get-TKTutoFolderCount {
    <# .SYNOPSIS Nombre de fichiers du dossier (mesure avant / après). #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    return @(Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction SilentlyContinue).Count
}

# region extrait plan
function Get-TKTutorialFolderPlan {
    <# .SYNOPSIS Plan de la correction : prérequis, une étape, mesure, retour en arrière. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Folder
    )
    return @{
        Title        = 'Vider le dossier d''exemple'
        RequireAdmin = $false
        # Prérequis : un texte explique pourquoi la correction ne peut pas s'appliquer (code 2).
        Prerequisite = {
            if ([System.IO.Path]::GetFileName($Folder.TrimEnd('\', '/')) -ne 'TechKnife-tutoriel') {
                'ce module ne vide que le dossier « TechKnife-tutoriel ».'
            }
            elseif (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
                'le dossier d''exemple n''existe pas : rien à vider.'
            }
        }.GetNewClosure()
        Steps        = @(
            @{
                Description = 'Supprimer les fichiers du dossier d''exemple'
                Cible       = $Folder
                Impact      = 'Les fichiers du dossier d''exemple sont supprimés définitivement. Le dossier est conservé.'
                Arguments   = @($Folder)
                # Remove-TKOldFile : seule fonction de suppression autorisée (chemins sûrs, DEC-021).
                Script      = {
                    param($Dossier)
                    Remove-TKOldFile -Path $Dossier -AllowedRoot $Dossier -Days 0 -Confirm:$false
                }
            })
        Measure      = { [ordered]@{ 'Fichiers' = [string] (Get-TKTutoFolderCount -Path $Folder) } }.GetNewClosure()
        Compare      = { param($Avant, $Apres) "$($Avant['Fichiers']) fichier(s) avant, $($Apres['Fichiers']) après." }
        Rollback     = 'impossible : les fichiers supprimés ne sont pas récupérables (ce sont des fichiers d''exemple).'
    }
}
# endregion extrait

# region extrait entree
function Invoke-TKTutorialFolder {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Folder = '',

        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    if (-not $Folder) {
        $Folder = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'TechKnife-tutoriel')
    }
    return (Invoke-TKRemediation -Plan (Get-TKTutorialFolderPlan -Folder $Folder) -Root $script:TKRacineOutil `
            -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTutorialFolder -Folder $Folder -DryRun:$DryRun -Force:$Force -Report $Report)
}
# endregion extrait
