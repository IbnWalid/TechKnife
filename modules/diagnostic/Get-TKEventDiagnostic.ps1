# .TOOLKIT
# Name: Événements critiques expliqués
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Écrans bleus, arrêts inattendus, erreurs disque et matériel, plantages, échecs de mise à jour et de stratégie, expliqués.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Recherche les événements Windows importants des derniers jours et les explique.
.DESCRIPTION
    Lecture seule des journaux Système et Application (aucun droit administrateur requis).
    Pour chaque type d'événement : constat (combien, quand), explication en français
    et conseils pour un technicien N1, avec escalade N2 si besoin.
    L'absence d'événement est un bon résultat, pas une erreur. Un journal illisible
    donne une vérification « non vérifiée » avec la raison.
    Types recherchés : écrans bleus (BugCheck 1001), arrêts inattendus (Kernel-Power 41,
    EventLog 6008), erreurs disque (disk 7, 51, 153 ; Ntfs 55), erreurs matérielles
    (WHEA-Logger), plantages d'applications (1000, 1002), échecs de mise à jour
    (WindowsUpdateClient 20), échecs de stratégie de groupe (GroupPolicy 1129, 1055),
    délais DNS dépassés (DNS Client 1014), profils temporaires (User Profile Service 1511, 1515).
.PARAMETER Days
    Nombre de jours analysés (par défaut : EvenementsJours dans config/seuils.psd1).
.PARAMETER DryRun
    Sans effet : le module ne fait que lire (accepté pour respecter le contrat).
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKEventDiagnostic.ps1 -Days 14
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DryRun',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[CmdletBinding()]
param(
    [ValidateRange(1, 90)]
    [int] $Days,

    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

function Get-TKEvtEvents {
    <#
    .SYNOPSIS
        Lit les événements d'un journal (lecture seule). Aucun événement : liste vide.
    .DESCRIPTION
        Get-WinEvent lève une erreur quand rien ne correspond, ou quand le fournisseur
        n'existe pas sur la machine : ces deux cas signifient « aucun événement ».
        Toute autre erreur (journal illisible) est propagée et devient « non vérifiée ».
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie une liste d''événements.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $LogName,

        [string[]] $ProviderName,

        [int[]] $Id,

        [Parameter(Mandatory = $true)]
        [int] $Days,

        [int] $MaxEvents = 500
    )

    $filtre = @{ LogName = $LogName; StartTime = (Get-Date).AddDays(-$Days) }
    if ($ProviderName) {
        $filtre.ProviderName = $ProviderName
    }
    if ($Id) {
        $filtre.Id = $Id
    }
    try {
        return @(Get-WinEvent -FilterHashtable $filtre -MaxEvents $MaxEvents -ErrorAction Stop)
    }
    catch {
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*' -or $_.FullyQualifiedErrorId -like 'NoMatchingProvidersFound*') {
            return @()
        }
        throw
    }
}

function Format-TKEvtTable {
    <#
    .SYNOPSIS
        Tableau des derniers événements pour le rapport (date, numéro, message abrégé).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Events = @(),

        [int] $Max = 10
    )

    $Events | Sort-Object -Property TimeCreated -Descending | Select-Object -First $Max | ForEach-Object {
        $message = ([string] $_.Message -split "`r?`n")[0]
        if ($message.Length -gt 160) {
            $message = $message.Substring(0, 157) + '...'
        }
        [pscustomobject]@{
            'Date'      = ([datetime] $_.TimeCreated).ToString('dd/MM/yyyy HH:mm')
            'Événement' = [string] $_.Id
            'Source'    = [string] $_.ProviderName
            'Message'   = $message
        }
    }
}

function Get-TKEvtLastDate {
    <#
    .SYNOPSIS
        Date du dernier événement, au format jj/mm/aaaa hh:mm.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Events
    )

    $dernier = $Events | Sort-Object -Property TimeCreated -Descending | Select-Object -First 1
    return ([datetime] $dernier.TimeCreated).ToString('dd/MM/yyyy HH:mm')
}

# Règles : une par type d'événement. Statut quand des événements existent :
#   Statut (fixe) ou CritiqueIds (critique si l'un de ces numéros apparaît, sinon Attention ;
#   avec RepeteIds : Attention seulement si ces numéros se répètent, sinon Info)
#   ou CritiqueSiAuMoins (critique à partir de N événements, sinon Attention).
# Remediation (facultatif) : module de correction proposé par le launcher (touche C).
$script:TKEvtRegles = @(
    @{
        Id          = 'evenements-ecrans-bleus'
        Remediation = 'Repair-TKSystemFiles'
        Name        = 'Écrans bleus'
        LogName     = 'System'
        Providers   = @('Microsoft-Windows-WER-SystemErrorReporting')
        Ids         = @(1001)
        Statut      = 'Critique'
        Quoi        = 'écran(s) bleu(s) (arrêt brutal de Windows, BugCheck 1001)'
        OK          = 'Aucun écran bleu'
        Explanation = 'Un écran bleu est un arrêt d''urgence de Windows, le plus souvent causé par un pilote défectueux, la mémoire vive ou un disque. Les données non enregistrées sont perdues.'
        Advice      = @(
            'Noter le code d''arrêt affiché dans le détail de l''événement (ex. 0x0000009f) et la date.',
            'Mettre à jour les pilotes récents (carte graphique, réseau, stockage) depuis le site du constructeur.',
            'Lancer la correction « Vérifier l''intégrité de Windows » (N2, longue).',
            'Si les écrans bleus se répètent, lancer un test de la mémoire (Diagnostic de mémoire Windows) en dehors des heures de travail.',
            'Escalader en N2 avec le code d''arrêt et le fichier de vidage (C:\Windows\Minidump) si le problème persiste.')
    },
    @{
        Id                = 'evenements-arrets-inattendus'
        Name              = 'Arrêts inattendus'
        LogName           = 'System'
        Providers         = @('Microsoft-Windows-Kernel-Power', 'EventLog')
        Ids               = @(41, 6008)
        CritiqueSiAuMoins = 3
        Quoi              = 'arrêt(s) inattendu(s) (Kernel-Power 41 ou EventLog 6008)'
        OK                = 'Aucun arrêt inattendu'
        Explanation       = 'Windows a redémarré sans s''arrêter proprement : coupure de courant, bouton d''alimentation maintenu, écran bleu ou problème d''alimentation électrique. Des fichiers ouverts peuvent être abîmés.'
        Advice            = @(
            'Demander à l''utilisateur s''il y a eu une coupure de courant ou un arrêt forcé à ces dates.',
            'Vérifier le branchement, la multiprise ou l''onduleur ; sur un portable, l''état de la batterie.',
            'Si les arrêts se répètent sans raison connue, escalader en N2 (alimentation, température, carte mère).')
    },
    @{
        Id          = 'evenements-erreurs-disque'
        Name        = 'Erreurs disque'
        LogName     = 'System'
        Providers   = @('disk', 'Ntfs', 'Microsoft-Windows-Ntfs')
        Ids         = @(7, 51, 153, 55)
        CritiqueIds = @(7, 51, 55)
        Quoi        = 'erreur(s) disque (disk 7, 51, 153 ou Ntfs 55)'
        OK          = 'Aucune erreur disque'
        Explanation = 'Windows a eu du mal à lire ou écrire sur un disque : secteurs défectueux (7), erreur pendant une lecture (51), opération répétée (153) ou structure de fichiers abîmée (55). Un disque qui faiblit peut entraîner une perte de données.'
        Advice      = @(
            'Vérifier qu''une sauvegarde récente des données existe, avant toute autre action.',
            'Lancer le module « Stockage et santé des disques » pour voir l''état du disque physique.',
            'Escalader en N2 : vérification du système de fichiers (chkdsk) et remplacement éventuel du disque.')
    },
    @{
        Id          = 'evenements-materiel'
        Name        = 'Erreurs matérielles (WHEA)'
        LogName     = 'System'
        Providers   = @('Microsoft-Windows-WHEA-Logger')
        Ids         = @()
        # Barème prudent : 18 (fatale) critique ; 17, 19 et 47 (corrigées) à surveiller si elles
        # se répètent sur la période ; tout autre numéro reste une information.
        CritiqueIds = @(18)
        RepeteIds   = @(17, 19, 47)
        Quoi        = 'erreur(s) matérielle(s) signalée(s) par le processeur ou la carte mère (WHEA-Logger)'
        OK          = 'Aucune erreur matérielle signalée'
        Explanation = 'Windows a reçu un signalement du matériel (processeur, mémoire, bus PCI Express). L''événement 18 indique en général une erreur fatale, qui a pu arrêter la machine. Les événements 17, 19 et 47 indiquent en général une erreur corrigée, sans conséquence immédiate ; leur répétition peut annoncer une panne.'
        Advice      = @(
            'Noter le composant cité dans le message (processeur, mémoire, PCI Express).',
            'Vérifier les mises à jour du BIOS et des pilotes de chipset chez le constructeur.',
            'Escalader en N2 : diagnostic matériel du constructeur, garantie si elle s''applique.')
    },
    @{
        Id          = 'evenements-mises-a-jour'
        Remediation = 'Repair-TKWindowsUpdate'
        Name        = 'Échecs de mise à jour'
        LogName     = 'System'
        Providers   = @('Microsoft-Windows-WindowsUpdateClient')
        Ids         = @(20)
        Statut      = 'Attention'
        Quoi        = 'échec(s) d''installation de mise à jour (WindowsUpdateClient 20)'
        OK          = 'Aucun échec d''installation de mise à jour'
        Explanation = 'Une mise à jour Windows n''a pas pu s''installer. Le poste peut rester exposé à des failles corrigées par cette mise à jour.'
        Advice      = @(
            'Noter le numéro KB et le code d''erreur cités dans le message.',
            'Redémarrer la machine puis relancer Windows Update.',
            'Vérifier l''espace libre sur C: (module « Stockage et santé des disques »).',
            'Si l''échec se répète, lancer la correction « Réparer Windows Update » (N2), avec le KB et le code d''erreur notés.')
    },
    @{
        Id          = 'evenements-strategies'
        Remediation = 'Update-TKGroupPolicy'
        Name        = 'Échecs de stratégie de groupe'
        LogName     = 'System'
        Providers   = @('Microsoft-Windows-GroupPolicy')
        Ids         = @(1129, 1055)
        Statut      = 'Attention'
        Quoi        = 'échec(s) d''application des stratégies de groupe (GroupPolicy 1129 ou 1055)'
        OK          = 'Aucun échec de stratégie de groupe'
        Explanation = 'Le poste n''a pas pu joindre un contrôleur de domaine (1129) ou résoudre le nom de l''ordinateur (1055) pour appliquer les stratégies de l''entreprise. Les réglages imposés (lecteurs, imprimantes, sécurité) peuvent ne pas être à jour.'
        Advice      = @(
            'Vérifier que le poste est bien connecté au réseau de l''entreprise (ou au VPN).',
            'Lancer le module « Réseau approfondi » pour tester la passerelle et les DNS.',
            'Si le poste est au bureau et que l''échec persiste, escalader en N2 (DNS, contrôleur de domaine).')
    },
    @{
        Id          = 'evenements-delais-dns'
        Remediation = 'Clear-TKDnsCache'
        Name        = 'Délais DNS dépassés'
        LogName     = 'System'
        Providers   = @('Microsoft-Windows-DNS-Client')
        Ids         = @(1014)
        SeuilInfo   = 'DnsDelaisAttention'
        Quoi        = 'délai(s) de résolution de nom dépassé(s) (DNS Client 1014)'
        OK          = 'Aucun délai DNS dépassé'
        Explanation = 'Aucun serveur DNS n''a répondu à temps pour traduire un nom (site web, serveur) en adresse. Quelques cas isolés après un changement de réseau sont fréquents ; beaucoup de cas rendent la navigation lente ou impossible.'
        Advice      = @(
            'Lancer le module « Réseau approfondi » pour tester les serveurs DNS configurés.',
            'Vérifier la box ou le routeur si tous les postes sont touchés.',
            'Escalader en N2 si le problème persiste sur un réseau d''entreprise.')
    },
    @{
        Id          = 'evenements-profils-temporaires'
        Name        = 'Profils temporaires'
        LogName     = 'Application'
        Providers   = @('Microsoft-Windows-User Profiles Service')
        Ids         = @(1511, 1515)
        Statut      = 'Critique'
        Quoi        = 'ouverture(s) de session avec un profil temporaire ou de secours (User Profile Service 1511 ou 1515)'
        OK          = 'Aucune ouverture de session avec un profil temporaire'
        Explanation = 'Windows n''a pas pu charger le profil habituel de l''utilisateur et lui a donné un profil temporaire (1511) ou une copie de secours (1515) : son bureau et ses documents semblent avoir disparu, et tout ce qu''il fait est perdu à la fermeture de session.'
        Advice      = @(
            'Demander à l''utilisateur de ne rien enregistrer sur le bureau ou dans Documents pour l''instant.',
            'Redémarrer la machine : le profil se recharge parfois normalement.',
            'Si le profil reste temporaire, escalader en N2 (réparation du profil, sans supprimer de données).')
    }
)

function Get-TKEvtRuleCheck {
    <#
    .SYNOPSIS
        Évalue une règle sur une liste d'événements et renvoie la vérification.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable] $Rule,

        [AllowEmptyCollection()]
        [object[]] $Events = @(),

        [Parameter(Mandatory = $true)]
        [int] $Days
    )

    $nombre = $Events.Count
    if ($nombre -eq 0) {
        return New-TKCheck -Id $Rule.Id -Category 'Événements' -Name $Rule.Name -Status OK `
            -Finding "$($Rule.OK) sur les $Days derniers jours."
    }
    $statut = 'Attention'
    $conseils = @($Rule.Advice)
    if ($Rule.Statut) {
        $statut = $Rule.Statut
    }
    elseif ($Rule.CritiqueIds) {
        if (@($Events | Where-Object { $Rule.CritiqueIds -contains [int] $_.Id }).Count -gt 0) {
            $statut = 'Critique'
        }
        elseif ($Rule.RepeteIds) {
            # À surveiller seulement si les numéros connus se répètent sur la période.
            if (@($Events | Where-Object { $Rule.RepeteIds -contains [int] $_.Id }).Count -lt 2) {
                $statut = 'Info'
            }
            $autres = @($Events | Where-Object { $Rule.RepeteIds -notcontains [int] $_.Id } |
                    ForEach-Object { [int] $_.Id } | Sort-Object -Unique)
            if ($statut -ne 'Critique' -and $autres.Count -gt 0) {
                $conseils = @("Relever l'identifiant ($($autres -join ', ')) et son message ; s'il se répète, escalader en N2.") + $conseils
            }
        }
    }
    elseif ($Rule.CritiqueSiAuMoins -and $nombre -ge $Rule.CritiqueSiAuMoins) {
        $statut = 'Critique'
    }
    elseif ($Rule.SeuilInfo -and $nombre -lt (Get-TKThreshold -Name $Rule.SeuilInfo)) {
        $statut = 'Info'
    }
    return New-TKCheck -Id $Rule.Id -Category 'Événements' -Name $Rule.Name -Status $statut `
        -Finding "$nombre $($Rule.Quoi) en $Days jours, le dernier le $(Get-TKEvtLastDate -Events $Events)." `
        -Explanation $Rule.Explanation -Advice $conseils -Remediation ([string] $Rule.Remediation) -Data @(Format-TKEvtTable -Events $Events)
}

function Get-TKEvtAppCrashCheck {
    <#
    .SYNOPSIS
        Plantages (1000) et blocages (1002) d'applications, regroupés par application.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Events = @(),

        [Parameter(Mandatory = $true)]
        [int] $Days
    )

    if ($Events.Count -eq 0) {
        return New-TKCheck -Id 'evenements-plantages-applications' -Category 'Événements' -Name 'Plantages d''applications' `
            -Status OK -Finding "Aucun plantage d'application sur les $Days derniers jours."
    }
    # Premier paramètre de l'événement : nom de l'application (1000 et 1002).
    $groupes = $Events | Group-Object -Property {
        $nom = $null
        if ($_.Properties -and $_.Properties.Count -gt 0) {
            $nom = [string] $_.Properties[0].Value
        }
        if (-not $nom) {
            $nom = 'application inconnue'
        }
        $nom
    } | Sort-Object -Property Count -Descending
    $tableau = @($groupes | ForEach-Object {
            [pscustomobject]@{
                'Application' = $_.Name
                'Plantages'   = @($_.Group | Where-Object { $_.Id -eq 1000 }).Count
                'Blocages'    = @($_.Group | Where-Object { $_.Id -eq 1002 }).Count
                'Dernier'     = Get-TKEvtLastDate -Events @($_.Group)
            }
        })
    $premier = $tableau[0]
    $correction = ''
    if ($premier.Application -eq 'explorer.exe') {
        $correction = 'Restart-TKExplorer'
    }
    elseif ($tableau.Count -ge 2) {
        # Plusieurs applications différentes : la cause est peut-être dans Windows lui-même.
        $correction = 'Repair-TKSystemFiles'
    }
    return New-TKCheck -Id 'evenements-plantages-applications' -Category 'Événements' -Name 'Plantages d''applications' -Status Attention -Remediation $correction `
        -Finding ("$($Events.Count) plantage(s) ou blocage(s) d'application en $Days jours ; le plus fréquent : " +
            "$($premier.Application) ($($premier.Plantages + $premier.Blocages) fois).") `
        -Explanation 'Une application s''est fermée brutalement (1000) ou a cessé de répondre (1002). Un cas isolé est courant ; une même application qui plante souvent gêne le travail et peut perdre des données.' `
        -Advice @('Demander à l''utilisateur ce qu''il faisait au moment du plantage de l''application la plus citée.',
            'Mettre à jour cette application (ou la réparer depuis Paramètres > Applications).',
            'Si plusieurs applications plantent, vérifier la mémoire et le disque (modules Performance et Stockage), puis lancer la correction « Vérifier l''intégrité de Windows ».',
            'Escalader en N2 si une application métier plante régulièrement.') `
        -Data $tableau
}

function Get-TKEventChecks {
    <#
    .SYNOPSIS
        Définitions des vérifications du module (une par type d'événement).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Days
    )

    $definitions = @()
    foreach ($regle in $script:TKEvtRegles) {
        # Arguments : chaque vérification reçoit sa propre règle (pas de fermeture lexicale).
        $definitions += @{
            Id        = $regle.Id
            Category  = 'Événements'
            Name        = $regle.Name
            Remediation = $regle.Remediation
            Arguments = @($regle, $Days)
            Script    = {
                param($Regle, $Jours)
                $evenements = @(Get-TKEvtEvents -LogName $Regle.LogName -ProviderName $Regle.Providers -Id $Regle.Ids -Days $Jours)
                Get-TKEvtRuleCheck -Rule $Regle -Events $evenements -Days $Jours
            }
        }
    }
    $definitions += @{
        Id        = 'evenements-plantages-applications'
        Category  = 'Événements'
        Name      = 'Plantages d''applications'
        Remediation = @('Restart-TKExplorer', 'Repair-TKSystemFiles')
        Arguments = @($Days)
        Script    = {
            param($Jours)
            $evenements = @(Get-TKEvtEvents -LogName 'Application' -ProviderName 'Application Error', 'Application Hang' -Id 1000, 1002 -Days $Jours)
            Get-TKEvtAppCrashCheck -Events $evenements -Days $Jours
        }
    }
    return $definitions
}

function Invoke-TKEventDiagnostic {
    <#
    .SYNOPSIS
        Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 hors Windows.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [int] $Days,

        [string] $Report = 'Html'
    )

    if (-not (Test-TKIsWindows)) {
        Write-TKLog -Level Warning -Message 'Ce module ne fonctionne que sous Windows.'
        return 2
    }
    if (-not $Days) {
        $Days = Get-TKThreshold -Name 'EvenementsJours'
    }
    return (Invoke-TKDiagnostic -Title 'Événements critiques expliqués' -ModuleId 'Get-TKEventDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKEventChecks -Days $Days))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKEventDiagnostic -Days $Days -Report $Report)
}
