# .TOOLKIT
# Name: Mises à jour Windows
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Date du dernier correctif installé, redémarrage en attente, services Windows Update et BITS.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Vérifie que le poste reçoit bien ses mises à jour Windows (lecture seule).
.DESCRIPTION
    Vérifications : date du dernier correctif installé (Win32_QuickFixEngineering),
    redémarrage en attente (composants Windows, Windows Update, fichiers à remplacer,
    client SCCM) et état des services Windows Update (wuauserv) et BITS.
    Rien n'est installé ni redémarré.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKUpdateDiagnostic.ps1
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

# Libellés des sources de redémarrage renvoyées par Get-TKPendingReboot.
$script:TKMajSources = @{
    CBS           = 'installation de composants Windows'
    WindowsUpdate = 'Windows Update'
    FileRename    = 'fichiers à remplacer au démarrage'
    SCCM          = 'client de déploiement SCCM'
}

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKMajHotfix {
    <# .SYNOPSIS Correctifs installés (Win32_QuickFixEngineering) : Id, Description, Date. #>
    [CmdletBinding()]
    param()
    foreach ($h in @(Get-CimInstance -ClassName Win32_QuickFixEngineering -ErrorAction Stop)) {
        [pscustomobject]@{ Id = [string] $h.HotFixID; Description = [string] $h.Description; Date = $h.InstalledOn }
    }
}

function Get-TKMajService {
    <# .SYNOPSIS Services wuauserv et BITS (Win32_Service). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_Service -Filter "Name='wuauserv' OR Name='BITS'" -ErrorAction Stop)
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKMajLastHotfixCheck {
    <# .SYNOPSIS Ancienneté du dernier correctif installé. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Hotfixes = @()
    )
    $dates = @($Hotfixes | Where-Object { $_.Date } | Sort-Object -Property { [datetime] $_.Date } -Descending)
    if ($dates.Count -eq 0) {
        return New-TKCheck -Id 'maj-dernier-correctif' -Category 'Mises à jour' -Name 'Dernier correctif installé' -Status NonVerifie `
            -Finding 'Aucune date d''installation de correctif lisible.' `
            -Advice @('Consulter l''historique dans Paramètres > Windows Update > Historique des mises à jour.')
    }
    $dernier = $dates[0]
    $date = ([datetime] $dernier.Date).Date
    $jours = [int] ((Get-Date).Date - $date).TotalDays
    $donnees = @($dates | Select-Object -First 5 | ForEach-Object {
            [pscustomobject]@{ 'Correctif' = $_.Id; 'Type' = $_.Description; 'Installé le' = ([datetime] $_.Date).ToString('dd/MM/yyyy') }
        })
    $constat = "Dernier correctif ($($dernier.Id)) installé le $($date.ToString('dd/MM/yyyy')), il y a $jours jour(s)."
    $attention = Get-TKThreshold -Name 'MiseAJourAttentionJours'
    $critique = Get-TKThreshold -Name 'MiseAJourCritiqueJours'
    if ($jours -lt $attention) {
        return New-TKCheck -Id 'maj-dernier-correctif' -Category 'Mises à jour' -Name 'Dernier correctif installé' -Status OK -Finding $constat -Data $donnees
    }
    $statut = 'Attention'
    if ($jours -ge $critique) {
        $statut = 'Critique'
    }
    return New-TKCheck -Id 'maj-dernier-correctif' -Category 'Mises à jour' -Name 'Dernier correctif installé' -Status $statut -Finding $constat -Remediation 'Repair-TKWindowsUpdate' `
        -Explanation "Microsoft publie des correctifs de sécurité chaque mois (le deuxième mardi). Sans correctif depuis plus de $attention jours, le poste a probablement manqué au moins une mise à jour mensuelle et reste exposé à des failles connues." `
        -Advice @('Ouvrir Paramètres > Windows Update et lancer la recherche de mises à jour.',
            'Si une erreur s''affiche, noter son code et lancer le module « Événements critiques expliqués » (échecs de mise à jour).',
            'Sur un parc géré (WSUS, Intune, SCCM), signaler le poste au N2 : il ne reçoit peut-être plus ses mises à jour.') -Data $donnees
}

function Get-TKMajRebootCheck {
    <# .SYNOPSIS Redémarrage en attente. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Sources = @()
    )
    if ($Sources.Count -eq 0) {
        return New-TKCheck -Id 'maj-redemarrage-attente' -Category 'Redémarrage' -Name 'Redémarrage en attente' -Status OK `
            -Finding 'Aucun redémarrage en attente.'
    }
    $libelles = ($Sources | ForEach-Object { $l = $script:TKMajSources[$_]; if (-not $l) { $l = $_ }; $l }) -join ', '
    # Les renommages de fichiers seuls viennent souvent d'un simple logiciel : information.
    $statut = 'Attention'
    if (@($Sources | Where-Object { $_ -ne 'FileRename' }).Count -eq 0) {
        $statut = 'Info'
    }
    return New-TKCheck -Id 'maj-redemarrage-attente' -Category 'Redémarrage' -Name 'Redémarrage en attente' -Status $statut `
        -Finding "Redémarrage en attente : $libelles." `
        -Explanation 'Des mises à jour ou des installations ne seront terminées qu''au prochain redémarrage. En attendant, les correctifs ne protègent pas encore le poste, et certaines installations peuvent échouer.' `
        -Advice @('Convenir avec l''utilisateur d''un moment pour redémarrer (enregistrer le travail en cours avant).',
            'Choisir « Redémarrer » et non « Arrêter » : avec le démarrage rapide, un arrêt ne termine pas les mises à jour.')
}

function Get-TKMajServiceCheck {
    <# .SYNOPSIS Services Windows Update et BITS : ne doivent pas être désactivés. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Services = @()
    )
    $donnees = @($Services | ForEach-Object {
            [pscustomobject]@{ 'Service' = [string] $_.Name; 'Nom affiché' = [string] $_.DisplayName; 'Démarrage' = [string] $_.StartMode; 'État' = [string] $_.State }
        })
    $absents = @('wuauserv', 'BITS' | Where-Object { $n = $_; @($Services | Where-Object { [string] $_.Name -eq $n }).Count -eq 0 })
    $desactives = @($Services | Where-Object { [string] $_.StartMode -eq 'Disabled' })
    if ($absents.Count -eq 0 -and $desactives.Count -eq 0) {
        return New-TKCheck -Id 'maj-services' -Category 'Services' -Name 'Services Windows Update et BITS' -Status OK `
            -Finding 'Les services Windows Update et BITS sont présents et ne sont pas désactivés (un arrêt entre deux recherches est normal).' -Data $donnees
    }
    $statut = 'Attention'
    if (@($desactives | Where-Object { [string] $_.Name -eq 'wuauserv' }).Count -gt 0 -or $absents -contains 'wuauserv') {
        $statut = 'Critique'
    }
    $problemes = @($desactives | ForEach-Object { "$($_.Name) désactivé" }) + @($absents | ForEach-Object { "$_ introuvable" })
    return New-TKCheck -Id 'maj-services' -Category 'Services' -Name 'Services Windows Update et BITS' -Status $statut `
        -Finding "Service(s) de mise à jour bloqué(s) : $($problemes -join ', ')." `
        -Explanation 'Windows Update (wuauserv) recherche et installe les mises à jour ; BITS les télécharge en arrière-plan. Désactivés, ils empêchent le poste de se mettre à jour. Certains outils « d''optimisation » les désactivent sans prévenir.' `
        -Advice @('Demander si quelqu''un a volontairement désactivé ces services (outil d''optimisation, ancien technicien).',
            'Sur un parc géré, vérifier avec le N2 qu''aucune stratégie ne l''impose.',
            'Escalader en N2 pour rétablir leur démarrage : TechKnife ne change pas un réglage peut-être voulu.') -Data $donnees
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKUpdateChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'maj-dernier-correctif'; Category = 'Mises à jour'; Name = 'Dernier correctif installé'; Remediation = 'Repair-TKWindowsUpdate'; Script = {
                Get-TKMajLastHotfixCheck -Hotfixes @(Get-TKMajHotfix) }
        },
        @{ Id = 'maj-redemarrage-attente'; Category = 'Redémarrage'; Name = 'Redémarrage en attente'; Script = {
                Get-TKMajRebootCheck -Sources @(Get-TKPendingReboot) }
        },
        @{ Id = 'maj-services'; Category = 'Services'; Name = 'Services Windows Update et BITS'; Script = {
                Get-TKMajServiceCheck -Services @(Get-TKMajService) }
        }
    )
}

function Invoke-TKUpdateDiagnostic {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 hors Windows. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Report = 'Html'
    )
    if (-not (Test-TKIsWindows)) {
        Write-TKLog -Level Warning -Message 'Ce module ne fonctionne que sous Windows.'
        return 2
    }
    return (Invoke-TKDiagnostic -Title 'Mises à jour Windows' -ModuleId 'Get-TKUpdateDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKUpdateChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKUpdateDiagnostic -Report $Report)
}
