# region extrait entete
# .TOOLKIT
# Name: Tutoriel : exemple de diagnostic
# Category: Diagnostic
# Level: N1
# Platform: All
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Exemple du guide « Créer un module » : version de PowerShell et dossier d'exemple.
# .ENDTOOLKIT
# endregion extrait

<#
.SYNOPSIS
    Diagnostic d'exemple du guide docs/creer-un-module.md (lecture seule, inoffensif).
.DESCRIPTION
    Deux vérifications :
    - la version de PowerShell (5.1 au minimum) ;
    - le nombre de fichiers du dossier d'exemple TechKnife-tutoriel, dans le dossier
      temporaire. Au-delà de 20 fichiers, le point est « à surveiller » et propose la
      correction d'exemple « Clear-TKTutorialFolder ».
    Ce fichier est testé par tests/pester/Tutoriel.Tests.ps1 : le guide en reprend des extraits.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKTutorialDiagnostic.ps1 -Report Txt
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DryRun',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# region extrait lectures
# --- Lectures : petites fonctions qui lisent le système, remplacées par des Mock dans les tests.

function Get-TKTutoFolder {
    <# .SYNOPSIS Chemin du dossier d'exemple, dans le dossier temporaire de l'utilisateur. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'TechKnife-tutoriel')
}

function Get-TKTutoFileCount {
    <# .SYNOPSIS Nombre de fichiers du dossier ; -1 s'il n'existe pas. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return -1
    }
    return @(Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction Stop).Count
}
# endregion extrait

# region extrait evaluation
# --- Évaluations : reçoivent les valeurs lues et renvoient une vérification (New-TKCheck).

function Get-TKTutoPowerShellCheck {
    <# .SYNOPSIS Version de PowerShell : 5.1 au minimum. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [version] $Version
    )
    if ($Version -ge [version] '5.1') {
        return New-TKCheck -Id 'tutoriel-powershell' -Category 'Exemple' -Name 'Version de PowerShell' -Status OK `
            -Finding "PowerShell $Version."
    }
    return New-TKCheck -Id 'tutoriel-powershell' -Category 'Exemple' -Name 'Version de PowerShell' -Status Critique `
        -Finding "PowerShell $Version : trop ancien pour TechKnife." `
        -Explanation 'TechKnife a besoin de Windows PowerShell 5.1 ou de PowerShell 7.' `
        -Advice @('Installer Windows Management Framework 5.1 (Windows 7, Server 2012 R2)', 'Ou installer PowerShell 7')
}

function Get-TKTutoFolderCheck {
    <# .SYNOPSIS Dossier d'exemple : à surveiller au-delà de 20 fichiers, avec la correction d'exemple. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Count
    )
    if ($Count -lt 0) {
        return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status OK `
            -Finding 'Dossier d''exemple absent : rien à ranger.'
    }
    if ($Count -le 20) {
        return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status OK `
            -Finding "$Count fichier(s) dans le dossier d'exemple."
    }
    return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status Attention `
        -Finding "$Count fichiers dans le dossier d'exemple (plus de 20)." `
        -Explanation 'Exemple de constat « à surveiller » : le dossier grossit sans que personne le vide.' `
        -Advice @('Lancer la correction d''exemple « Vider le dossier d''exemple » (touche C)') `
        -Remediation 'Clear-TKTutorialFolder'
}
# endregion extrait

# region extrait definitions
function Get-TKTutorialChecks {
    <# .SYNOPSIS Définitions des vérifications du module (lues aussi par le catalogue). #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'tutoriel-powershell'; Category = 'Exemple'; Name = 'Version de PowerShell'; Script = {
                Get-TKTutoPowerShellCheck -Version $PSVersionTable.PSVersion }
        },
        @{ Id = 'tutoriel-dossier'; Category = 'Exemple'; Name = 'Dossier d''exemple'; Remediation = 'Clear-TKTutorialFolder'; Script = {
                Get-TKTutoFolderCheck -Count (Get-TKTutoFileCount -Path (Get-TKTutoFolder)) }
        }
    )
}
# endregion extrait

# region extrait entree
function Invoke-TKTutorialDiagnostic {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Report = 'Html'
    )
    return (Invoke-TKDiagnostic -Title 'Tutoriel : exemple de diagnostic' -ModuleId 'Get-TKTutorialDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKTutorialChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTutorialDiagnostic -Report $Report)
}
# endregion extrait
