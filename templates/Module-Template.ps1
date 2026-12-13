# .TOOLKIT
# Name: Modèle de module
# Category: Exemples
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Modèle commenté à copier pour créer un module TechKnife.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Modèle de module TechKnife (PowerShell) : à copier dans modules/<catégorie>/.
.DESCRIPTION
    Pour créer un module :
      1. Copiez ce fichier dans modules/<catégorie>/Verbe-TKNom.ps1 (UTF-8 avec BOM, CRLF).
      2. Adaptez l'en-tête .TOOLKIT ci-dessus (lignes « # », dans les 30 premières lignes) :
         Name, Category et Platform sont obligatoires ; ModifiesSystem: true si le module
         change quoi que ce soit sur la machine (même un fichier).
      3. Remplacez la logique d'exemple dans les fonctions ; gardez le point d'entrée protégé
         en bas du fichier pour que les tests puissent charger le module sans l'exécuter.
    Règles du contrat :
      - paramètres -DryRun, -Force et -Report (Html, Txt, Both, None) ;
      - toute lecture est notée « Consultation » dans le journal d'intervention ;
      - toute modification passe par Invoke-TKAction (simulation, confirmation, journal) ;
      - codes retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant.
.PARAMETER DryRun
    Simulation : rien n'est modifié, les actions prévues sont journalisées.
.PARAMETER Force
    Exécute les actions sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Module-Template.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

# Le module vit dans modules/<catégorie>/ : le socle est deux dossiers plus haut.
$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')
# Nom écrit dans le journal d'intervention (identique au Name de l'en-tête).
$script:TKNomModule = 'Modèle de module'

function Get-TKExempleEtat {
    <#
    .SYNOPSIS
        Exemple de lecture : renvoie une section de rapport et journalise la consultation.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    # Lecture sans effet de bord ; en vrai module : Get-CimInstance, Get-Service, etc.
    $version = $PSVersionTable.PSVersion.ToString()
    Write-TKIntervention -Action 'Lecture de la version de PowerShell' -Cible 'PowerShell' -Type Consultation `
        -Resultat $version -Module $script:TKNomModule
    return @{
        Title   = 'PowerShell'
        Summary = "La machine utilise PowerShell $version."
        Data    = [ordered]@{ 'Version' = $version; 'Édition' = [string] $PSVersionTable.PSEdition }
        Status  = 'OK'
    }
}

function Invoke-TKExemple {
    <#
    .SYNOPSIS
        Point d'entrée du module : lectures, action protégée, rapport.
    .OUTPUTS
        Code retour : 0 OK, 1 erreur, 2 annulé.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )

    try {
        # Reprend la session du launcher (TK_SESSION_ID) et son dossier (TK_ROOT) s'ils existent.
        $racine = $env:TK_ROOT
        if (-not $racine) {
            $racine = $script:TKRacineOutil
        }
        $environnement = Initialize-TKEnvironment -Root $racine
        $sections = @(Get-TKExempleEtat)

        # Exemple de modification : écrire une note dans le dossier des rapports.
        # Invoke-TKAction gère la simulation (-DryRun), la confirmation (-Force) et le journal.
        $note = Join-Path $environnement.ReportDir ('note-' + $environnement.SessionId + '.txt')
        $resultat = Invoke-TKAction -Description 'Écrire une note d''exemple' -Cible $note -DryRun:$DryRun -Force:$Force -ScriptBlock {
            Set-Content -LiteralPath $note -Value 'Note écrite par le modèle de module TechKnife.' -Encoding UTF8
        }
        if (-not $DryRun -and -not $resultat.Executed) {
            return 2
        }
        if ($resultat.Executed -and -not $resultat.Success) {
            return 1
        }

        if ($Report -ne 'None') {
            $null = New-TKReport -Title 'Modèle de module' -Sections $sections -Format $Report
        }
        return 0
    }
    catch {
        Write-TKLog -Level Error -Message "Modèle de module interrompu : $($_.Exception.Message)"
        return 1
    }
}

# Point d'entrée protégé : ne s'exécute pas quand le fichier est chargé par « . » (tests).
if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKExemple -DryRun:$DryRun -Force:$Force -Report $Report)
}
