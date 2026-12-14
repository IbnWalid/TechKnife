# .TOOLKIT
# Name: Sécurité du poste
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Antivirus, pare-feu, contrôle de compte (UAC), SMBv1, Bureau à distance, administrateurs locaux, compte Administrateur intégré, BitLocker du disque système.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Vérifie les protections de base d'un poste Windows (lecture seule).
.DESCRIPTION
    Vérifications : antivirus (Microsoft Defender ou antivirus tiers déclaré au Centre de
    sécurité), âge des signatures, dernière analyse, pare-feu par profil, contrôle de compte
    d'utilisateur (UAC), protocole SMBv1, Bureau à distance et authentification au niveau du
    réseau (NLA), membres du groupe Administrateurs (listés sans jugement), compte
    Administrateur intégré, BitLocker sur le disque système.
    Ce module ne change aucun réglage de sécurité : il les lit et les explique.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKSecurityDiagnostic.ps1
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

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKSecDefender {
    <# .SYNOPSIS État de Microsoft Defender (Get-MpComputerStatus), ou $null s'il est absent. #>
    [CmdletBinding()]
    param()
    if (-not (Get-Command -Name Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
        return $null
    }
    Get-MpComputerStatus -ErrorAction Stop
}

function Get-TKSecSecurityProduct {
    <#
    .SYNOPSIS
        Produits déclarés au Centre de sécurité Windows (postes de travail uniquement).
    .PARAMETER Kind
        AntiVirusProduct ou FirewallProduct.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('AntiVirusProduct', 'FirewallProduct')]
        [string] $Kind
    )
    try {
        @(Get-CimInstance -Namespace 'root\SecurityCenter2' -ClassName $Kind -ErrorAction Stop | ForEach-Object { [string] $_.displayName })
    }
    catch {
        # Absent sur Windows Server : aucun produit déclaré.
        @()
    }
}

function Get-TKSecFirewallProfile {
    <# .SYNOPSIS Profils du pare-feu Windows (Get-NetFirewallProfile) : Name, Enabled. #>
    [CmdletBinding()]
    param()
    @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object { [pscustomobject]@{ Name = [string] $_.Name; Enabled = [string] $_.Enabled -eq 'True' } })
}

function Get-TKSecRegistryValue {
    <# .SYNOPSIS Valeur de registre, ou $null si elle est absente. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )
    $cle = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -eq $cle) {
        return $null
    }
    return $cle.$Name
}

function Get-TKSecSmb1State {
    <#
    .SYNOPSIS
        SMBv1 : Server ($true, $false ou $null si illisible) et Client (pilote mrxsmb10 actif).
    #>
    [CmdletBinding()]
    param()
    $serveur = $null
    try {
        $serveur = [bool] (Get-SmbServerConfiguration -ErrorAction Stop).EnableSMB1Protocol
    }
    catch {
        $valeur = Get-TKSecRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\LanmanServer\Parameters' -Name 'SMB1'
        if ($null -ne $valeur) {
            $serveur = ([int] $valeur -ne 0)
        }
    }
    # Le pilote client SMBv1 n'existe que si la fonctionnalité est installée ; Start = 4 : désactivé.
    $demarrage = Get-TKSecRegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10' -Name 'Start'
    [pscustomobject]@{ Server = $serveur; Client = ($null -ne $demarrage -and [int] $demarrage -ne 4) }
}

function Get-TKSecLocalAdmin {
    <# .SYNOPSIS Membres du groupe Administrateurs local (SID S-1-5-32-544), quelle que soit la langue. #>
    [CmdletBinding()]
    param()
    $sid = New-Object -TypeName System.Security.Principal.SecurityIdentifier -ArgumentList 'S-1-5-32-544'
    $nom = $sid.Translate([System.Security.Principal.NTAccount]).Value.Split('\')[-1]
    $groupe = [ADSI] "WinNT://./$nom,group"
    @($groupe.Invoke('Members') | ForEach-Object {
            $chemin = [string] $_.GetType().InvokeMember('AdsPath', 'GetProperty', $null, $_, $null)
            # WinNT://DOMAINE/nom ou WinNT://MACHINE/nom -> DOMAINE\nom
            ($chemin -replace '^WinNT://', '') -replace '/', '\'
        })
}

function Get-TKSecBuiltinAdmin {
    <# .SYNOPSIS Compte Administrateur intégré (SID se terminant par -500) : Name, Disabled. #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_UserAccount -Filter 'LocalAccount=True' -ErrorAction Stop |
        Where-Object { [string] $_.SID -like 'S-1-5-21-*-500' } | Select-Object -First 1
}

# --- Évaluations (sans accès au système) --------------------------------------

function Test-TKSecDefenderActive {
    <# .SYNOPSIS Vrai si Defender est l'antivirus actif (mode normal). #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        $Defender
    )
    return ($null -ne $Defender -and [string] $Defender.AMRunningMode -eq 'Normal' -and $Defender.AntivirusEnabled)
}

function Get-TKSecAntivirusCheck {
    <# .SYNOPSIS Un antivirus est-il actif, avec la protection en temps réel ? #>
    [CmdletBinding()]
    param(
        $Defender,

        [AllowEmptyCollection()]
        [string[]] $Products = @()
    )
    $tiers = @($Products | Where-Object { $_ -and $_ -notmatch 'Defender' })
    if (Test-TKSecDefenderActive -Defender $Defender) {
        if (-not $Defender.RealTimeProtectionEnabled) {
            return New-TKCheck -Id 'securite-antivirus' -Category 'Antivirus' -Name 'Antivirus' -Status Critique `
                -Finding 'Microsoft Defender est actif mais sa protection en temps réel est désactivée.' `
                -Explanation 'Sans protection en temps réel, un fichier malveillant n''est pas bloqué à l''ouverture : il ne sera détecté qu''à la prochaine analyse, peut-être trop tard.' `
                -Advice @('Ouvrir Sécurité Windows > Protection contre les virus et menaces et réactiver la protection en temps réel.',
                    'Si elle se désactive à nouveau toute seule, escalader en N2 (stratégie, logiciel tiers ou infection possible).')
        }
        return New-TKCheck -Id 'securite-antivirus' -Category 'Antivirus' -Name 'Antivirus' -Status OK `
            -Finding 'Microsoft Defender est actif, protection en temps réel activée.'
    }
    if ($tiers.Count -gt 0) {
        return New-TKCheck -Id 'securite-antivirus' -Category 'Antivirus' -Name 'Antivirus' -Status Info `
            -Finding "Antivirus tiers déclaré : $($tiers -join ', ') (Defender en retrait, c'est normal)." `
            -Explanation 'Quand un autre antivirus est installé, Microsoft Defender se met en retrait. TechKnife ne sait pas lire l''état détaillé des antivirus tiers.' `
            -Advice @('Ouvrir la console de cet antivirus pour vérifier qu''il est à jour et que sa protection est active.')
    }
    if ($null -eq $Defender) {
        return New-TKCheck -Id 'securite-antivirus' -Category 'Antivirus' -Name 'Antivirus' -Status NonVerifie `
            -Finding 'État de l''antivirus illisible (Defender absent et aucun antivirus déclaré au Centre de sécurité).' `
            -Advice @('Ouvrir Sécurité Windows, ou la console de l''antivirus de l''entreprise, pour vérifier la protection.')
    }
    return New-TKCheck -Id 'securite-antivirus' -Category 'Antivirus' -Name 'Antivirus' -Status Critique `
        -Finding "Aucun antivirus actif : Microsoft Defender est en mode « $($Defender.AMRunningMode) » et aucun autre antivirus n'est déclaré." `
        -Explanation 'Le poste n''est protégé par aucun antivirus. Un antivirus désinstallé sans que Defender reprenne la main, ou une désactivation, peuvent en être la cause.' `
        -Advice @('Ouvrir Sécurité Windows pour voir ce qui est signalé.',
            'Escalader en N2 rapidement : le poste ne doit pas rester sans protection.')
}

function Get-TKSecSignatureCheck {
    <# .SYNOPSIS Âge des signatures de Defender. #>
    [CmdletBinding()]
    param(
        $Defender
    )
    if (-not (Test-TKSecDefenderActive -Defender $Defender)) {
        return New-TKCheck -Id 'securite-signatures' -Category 'Antivirus' -Name 'Signatures antivirus' -Status Info `
            -Finding 'Defender n''est pas l''antivirus actif : signatures à vérifier dans la console de l''antivirus utilisé.'
    }
    if (-not $Defender.AntivirusSignatureLastUpdated) {
        return New-TKCheck -Id 'securite-signatures' -Category 'Antivirus' -Name 'Signatures antivirus' -Status NonVerifie `
            -Finding 'Date des signatures illisible.'
    }
    $date = [datetime] $Defender.AntivirusSignatureLastUpdated
    $jours = [int] [math]::Floor(((Get-Date) - $date).TotalDays)
    $constat = "Signatures mises à jour le $($date.ToString('dd/MM/yyyy HH:mm')) (il y a $jours jour(s))."
    $attention = Get-TKThreshold -Name 'SignaturesAttentionJours'
    $critique = Get-TKThreshold -Name 'SignaturesCritiqueJours'
    if ($jours -lt $attention) {
        return New-TKCheck -Id 'securite-signatures' -Category 'Antivirus' -Name 'Signatures antivirus' -Status OK -Finding $constat
    }
    $statut = 'Attention'
    if ($jours -ge $critique) { $statut = 'Critique' }
    return New-TKCheck -Id 'securite-signatures' -Category 'Antivirus' -Name 'Signatures antivirus' -Status $statut -Finding $constat `
        -Explanation 'Les signatures permettent à l''antivirus de reconnaître les menaces récentes. Elles se mettent normalement à jour plusieurs fois par jour.' `
        -Advice @('Lancer une mise à jour depuis Sécurité Windows > Protection contre les virus et menaces > Mises à jour de la protection.',
            'Si la mise à jour échoue, vérifier la connexion Internet (module « Réseau approfondi ») puis escalader en N2.')
}

function Get-TKSecScanCheck {
    <# .SYNOPSIS Date de la dernière analyse antivirus. #>
    [CmdletBinding()]
    param(
        $Defender
    )
    if (-not (Test-TKSecDefenderActive -Defender $Defender)) {
        return New-TKCheck -Id 'securite-derniere-analyse' -Category 'Antivirus' -Name 'Dernière analyse' -Status Info `
            -Finding 'Defender n''est pas l''antivirus actif : analyses à vérifier dans la console de l''antivirus utilisé.'
    }
    $dates = @($Defender.QuickScanEndTime, $Defender.FullScanEndTime | Where-Object { $_ } | ForEach-Object { [datetime] $_ } | Sort-Object -Descending)
    $seuil = Get-TKThreshold -Name 'AnalyseAntivirusAttentionJours'
    $conseils = @('Lancer une analyse rapide depuis Sécurité Windows (elle n''empêche pas de travailler).',
        'Laisser le poste allumé de temps en temps à l''heure de maintenance pour que les analyses planifiées se fassent.')
    if ($dates.Count -eq 0) {
        return New-TKCheck -Id 'securite-derniere-analyse' -Category 'Antivirus' -Name 'Dernière analyse' -Status Attention `
            -Finding 'Aucune analyse antivirus enregistrée.' `
            -Explanation 'Defender protège en temps réel, mais une analyse régulière trouve aussi ce qui était déjà sur le disque.' -Advice $conseils
    }
    $jours = [int] [math]::Floor(((Get-Date) - $dates[0]).TotalDays)
    $constat = "Dernière analyse terminée le $($dates[0].ToString('dd/MM/yyyy HH:mm')) (il y a $jours jour(s))."
    if ($jours -lt $seuil) {
        return New-TKCheck -Id 'securite-derniere-analyse' -Category 'Antivirus' -Name 'Dernière analyse' -Status OK -Finding $constat
    }
    return New-TKCheck -Id 'securite-derniere-analyse' -Category 'Antivirus' -Name 'Dernière analyse' -Status Attention -Finding $constat `
        -Explanation "Aucune analyse depuis au moins $seuil jours : le poste est souvent éteint à l'heure des analyses planifiées." -Advice $conseils
}

function Get-TKSecFirewallCheck {
    <# .SYNOPSIS Pare-feu Windows activé sur chaque profil. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Profiles = @(),

        [AllowEmptyCollection()]
        [string[]] $Products = @()
    )
    if ($Profiles.Count -eq 0) {
        return New-TKCheck -Id 'securite-pare-feu' -Category 'Pare-feu' -Name 'Pare-feu' -Status NonVerifie -Finding 'Profils du pare-feu illisibles.'
    }
    $noms = @{ Domain = 'Domaine'; Private = 'Privé'; Public = 'Public' }
    $donnees = @($Profiles | ForEach-Object {
            $n = $noms[$_.Name]; if (-not $n) { $n = $_.Name }
            [pscustomobject]@{ 'Profil' = $n; 'Activé' = $(if ($_.Enabled) { 'oui' } else { 'non' }) }
        })
    $coupes = @($donnees | Where-Object { $_.'Activé' -eq 'non' } | ForEach-Object { $_.Profil })
    if ($coupes.Count -eq 0) {
        return New-TKCheck -Id 'securite-pare-feu' -Category 'Pare-feu' -Name 'Pare-feu' -Status OK `
            -Finding 'Pare-feu Windows activé sur tous les profils (domaine, privé, public).' -Data $donnees
    }
    $tiers = @($Products | Where-Object { $_ -and $_ -notmatch 'Windows|Defender' })
    if ($tiers.Count -gt 0) {
        return New-TKCheck -Id 'securite-pare-feu' -Category 'Pare-feu' -Name 'Pare-feu' -Status Info `
            -Finding "Pare-feu Windows désactivé ($($coupes -join ', ')), pare-feu tiers déclaré : $($tiers -join ', ')." `
            -Advice @('Vérifier dans la console de ce pare-feu qu''il est bien actif.') -Data $donnees
    }
    return New-TKCheck -Id 'securite-pare-feu' -Category 'Pare-feu' -Name 'Pare-feu' -Status Critique `
        -Finding "Pare-feu Windows désactivé sur : $($coupes -join ', ')." `
        -Explanation 'Le pare-feu bloque les connexions entrantes non sollicitées. Désactivé, surtout sur le profil Public (Wi-Fi d''hôtel, de gare), il expose le poste aux autres machines du réseau.' `
        -Advice @('Demander si cette désactivation est volontaire (logiciel métier, ancien dépannage).',
            'Réactiver le pare-feu depuis Sécurité Windows > Pare-feu et protection du réseau, avec l''accord du responsable.',
            'Si un logiciel ne fonctionne qu''avec le pare-feu coupé, escalader en N2 pour créer une règle précise plutôt que de tout ouvrir.') -Data $donnees
}

function Get-TKSecUacCheck {
    <# .SYNOPSIS Contrôle de compte d'utilisateur (UAC). #>
    [CmdletBinding()]
    param(
        $EnableLua,

        $ConsentPromptBehaviorAdmin
    )
    if ($null -ne $EnableLua -and [int] $EnableLua -eq 0) {
        return New-TKCheck -Id 'securite-uac' -Category 'Comptes' -Name 'Contrôle de compte (UAC)' -Status Critique `
            -Finding 'Le contrôle de compte d''utilisateur (UAC) est désactivé.' `
            -Explanation 'Sans UAC, tout programme lancé par un administrateur obtient tous les droits sur la machine, sans aucune demande de confirmation : un logiciel malveillant aussi.' `
            -Advice @('Escalader en N2 : la réactivation de l''UAC nécessite un redémarrage et peut gêner d''anciens logiciels, à tester avant.')
    }
    if ($null -ne $ConsentPromptBehaviorAdmin -and [int] $ConsentPromptBehaviorAdmin -eq 0) {
        return New-TKCheck -Id 'securite-uac' -Category 'Comptes' -Name 'Contrôle de compte (UAC)' -Status Attention `
            -Finding 'UAC activé, mais les administrateurs obtiennent les droits sans aucune confirmation.' `
            -Explanation 'Le réglage « Ne jamais m''avertir » supprime la demande de confirmation : un programme peut prendre les droits administrateur sans que l''utilisateur le voie.' `
            -Advice @('Remettre le curseur UAC au niveau par défaut (Panneau de configuration > Comptes d''utilisateurs > Modifier les paramètres de contrôle de compte), avec l''accord du responsable.')
    }
    return New-TKCheck -Id 'securite-uac' -Category 'Comptes' -Name 'Contrôle de compte (UAC)' -Status OK `
        -Finding 'Contrôle de compte d''utilisateur (UAC) activé, avec demande de confirmation.'
}

function Get-TKSecSmb1Check {
    <# .SYNOPSIS Protocole de partage SMBv1, obsolète et dangereux. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $State
    )
    $actifs = @()
    if ($State.Server -eq $true) { $actifs += 'serveur (partages de ce poste)' }
    if ($State.Client) { $actifs += 'client (accès aux partages des autres)' }
    if ($actifs.Count -gt 0) {
        return New-TKCheck -Id 'securite-smbv1' -Category 'Partage de fichiers' -Name 'Protocole SMBv1' -Status Critique `
            -Finding "SMBv1 est activé : $($actifs -join ', ')." `
            -Explanation 'SMBv1 est l''ancienne version du partage de fichiers Windows. Microsoft le déconseille depuis 2014 et ne l''installe plus par défaut : il a été utilisé par des rançongiciels comme WannaCry pour se propager de poste en poste.' `
            -Advice @('Vérifier si un vieil appareil en a besoin (ancien NAS, photocopieur qui numérise vers un dossier partagé).',
                'Escalader en N2 pour planifier la désactivation de SMBv1 (et la mise à jour ou le remplacement de l''appareil concerné).')
    }
    if ($null -eq $State.Server) {
        return New-TKCheck -Id 'securite-smbv1' -Category 'Partage de fichiers' -Name 'Protocole SMBv1' -Status NonVerifie `
            -Finding 'Client SMBv1 absent ; état du serveur SMBv1 illisible.' `
            -Advice @('Relancer en tant qu''administrateur pour lire la configuration du serveur SMB.')
    }
    return New-TKCheck -Id 'securite-smbv1' -Category 'Partage de fichiers' -Name 'Protocole SMBv1' -Status OK `
        -Finding 'SMBv1 est désactivé (client et serveur).'
}

function Get-TKSecRdpCheck {
    <# .SYNOPSIS Bureau à distance et authentification au niveau du réseau (NLA). #>
    [CmdletBinding()]
    param(
        $DenyConnections,

        $UserAuthentication
    )
    if ($null -eq $DenyConnections -or [int] $DenyConnections -ne 0) {
        return New-TKCheck -Id 'securite-bureau-a-distance' -Category 'Accès à distance' -Name 'Bureau à distance' -Status OK `
            -Finding 'Le Bureau à distance est désactivé.'
    }
    if ($null -ne $UserAuthentication -and [int] $UserAuthentication -eq 1) {
        return New-TKCheck -Id 'securite-bureau-a-distance' -Category 'Accès à distance' -Name 'Bureau à distance' -Status Info `
            -Finding 'Le Bureau à distance est activé, avec authentification au niveau du réseau (NLA).' `
            -Explanation 'Le Bureau à distance permet de prendre la main sur ce poste depuis le réseau. Avec NLA, il faut s''authentifier avant même d''ouvrir la session distante.' `
            -Advice @('Vérifier que cet accès est voulu et qu''il n''est pas exposé directement sur Internet.')
    }
    return New-TKCheck -Id 'securite-bureau-a-distance' -Category 'Accès à distance' -Name 'Bureau à distance' -Status Attention `
        -Finding 'Le Bureau à distance est activé SANS authentification au niveau du réseau (NLA).' `
        -Explanation 'Sans NLA, l''écran de connexion distant est proposé à n''importe qui sur le réseau avant toute authentification, ce qui expose davantage le poste aux attaques par mot de passe et aux failles du service.' `
        -Advice @('Vérifier que l''accès à distance est réellement utilisé.',
            'Avec l''accord du responsable, cocher « N''autoriser que la connexion des ordinateurs exécutant le Bureau à distance avec authentification NLA » (Paramètres système avancés > Utilisation à distance).')
}

function Get-TKSecAdminMembersCheck {
    <# .SYNOPSIS Membres du groupe Administrateurs, listés sans jugement. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Members = @()
    )
    if ($Members.Count -eq 0) {
        return New-TKCheck -Id 'securite-administrateurs-locaux' -Category 'Comptes' -Name 'Administrateurs locaux' -Status NonVerifie `
            -Finding 'Membres du groupe Administrateurs illisibles.'
    }
    return New-TKCheck -Id 'securite-administrateurs-locaux' -Category 'Comptes' -Name 'Administrateurs locaux' -Status Info `
        -Finding "$($Members.Count) membre(s) dans le groupe Administrateurs : $($Members -join ', ')." `
        -Explanation 'Un administrateur peut tout faire sur le poste. Pour limiter les dégâts d''un logiciel malveillant, l''utilisateur du quotidien ne devrait idéalement pas l''être.' `
        -Advice @('Relire la liste avec le responsable : chaque compte doit avoir une raison d''être administrateur.') `
        -Data @($Members | ForEach-Object { [pscustomobject]@{ 'Membre' = $_ } })
}

function Get-TKSecBuiltinAdminCheck {
    <# .SYNOPSIS Compte Administrateur intégré (désactivé par défaut sur les postes). #>
    [CmdletBinding()]
    param(
        $Account
    )
    if ($null -eq $Account) {
        return New-TKCheck -Id 'securite-compte-administrateur' -Category 'Comptes' -Name 'Compte Administrateur intégré' -Status NonVerifie `
            -Finding 'Compte Administrateur intégré introuvable.'
    }
    if ($Account.Disabled) {
        return New-TKCheck -Id 'securite-compte-administrateur' -Category 'Comptes' -Name 'Compte Administrateur intégré' -Status OK `
            -Finding "Le compte Administrateur intégré ($($Account.Name)) est désactivé."
    }
    return New-TKCheck -Id 'securite-compte-administrateur' -Category 'Comptes' -Name 'Compte Administrateur intégré' -Status Attention `
        -Finding "Le compte Administrateur intégré ($($Account.Name)) est activé." `
        -Explanation 'Ce compte existe sur tous les Windows avec le même nom connu : c''est la première cible des tentatives de connexion. Il est désactivé par défaut sur les postes de travail.' `
        -Advice @('Demander pourquoi il est activé (ancienne installation, dépannage).',
            'Si personne ne s''en sert, escalader en N2 pour le désactiver ; sinon, vérifier qu''il a un mot de passe fort et unique (solution LAPS en entreprise).')
}

function Get-TKSecBitLockerCheck {
    <# .SYNOPSIS BitLocker sur le disque système. #>
    [CmdletBinding()]
    param(
        $State,

        [bool] $IsLaptop
    )
    if ($null -eq $State -or [int] $State.Code -lt 0) {
        return New-TKCheck -Id 'securite-bitlocker-systeme' -Category 'Chiffrement' -Name 'BitLocker du disque système' -Status NonVerifie `
            -Finding 'État BitLocker du disque système illisible.'
    }
    if ([int] $State.Code -eq 1 -or [int] $State.Code -eq 6) {
        return New-TKCheck -Id 'securite-bitlocker-systeme' -Category 'Chiffrement' -Name 'BitLocker du disque système' -Status OK `
            -Finding "Disque système $($State.Drive) chiffré par BitLocker ($($State.Label))."
    }
    $explication = 'Sans chiffrement, quiconque récupère le disque (vol, perte, mise au rebut) peut lire toutes les données qu''il contient.'
    $conseils = @('Vérifier la politique de l''entreprise sur le chiffrement des postes.',
        'Le chiffrement s''active depuis Paramètres > Confidentialité et sécurité > Chiffrement de l''appareil ou BitLocker ; escalader en N2 pour qu''il soit fait avec sauvegarde de la clé de récupération.')
    $statut = 'Info'
    if ($IsLaptop) {
        $statut = 'Attention'
        $explication = 'Ce poste est un portable : il peut être perdu ou volé. ' + $explication
    }
    return New-TKCheck -Id 'securite-bitlocker-systeme' -Category 'Chiffrement' -Name 'BitLocker du disque système' -Status $statut `
        -Finding "Disque système $($State.Drive) : BitLocker $($State.Label)." -Explanation $explication -Advice $conseils
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKSecurityChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'securite-antivirus'; Category = 'Antivirus'; Name = 'Antivirus'; Script = {
                Get-TKSecAntivirusCheck -Defender (Get-TKSecDefender) -Products @(Get-TKSecSecurityProduct -Kind AntiVirusProduct) }
        },
        @{ Id = 'securite-signatures'; Category = 'Antivirus'; Name = 'Signatures antivirus'; Script = {
                Get-TKSecSignatureCheck -Defender (Get-TKSecDefender) }
        },
        @{ Id = 'securite-derniere-analyse'; Category = 'Antivirus'; Name = 'Dernière analyse'; Script = {
                Get-TKSecScanCheck -Defender (Get-TKSecDefender) }
        },
        @{ Id = 'securite-pare-feu'; Category = 'Pare-feu'; Name = 'Pare-feu'; Script = {
                Get-TKSecFirewallCheck -Profiles @(Get-TKSecFirewallProfile) -Products @(Get-TKSecSecurityProduct -Kind FirewallProduct) }
        },
        @{ Id = 'securite-uac'; Category = 'Comptes'; Name = 'Contrôle de compte (UAC)'; Script = {
                $cle = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
                Get-TKSecUacCheck -EnableLua (Get-TKSecRegistryValue -Path $cle -Name 'EnableLUA') `
                    -ConsentPromptBehaviorAdmin (Get-TKSecRegistryValue -Path $cle -Name 'ConsentPromptBehaviorAdmin') }
        },
        @{ Id = 'securite-administrateurs-locaux'; Category = 'Comptes'; Name = 'Administrateurs locaux'; Script = {
                Get-TKSecAdminMembersCheck -Members @(Get-TKSecLocalAdmin) }
        },
        @{ Id = 'securite-compte-administrateur'; Category = 'Comptes'; Name = 'Compte Administrateur intégré'; Script = {
                Get-TKSecBuiltinAdminCheck -Account (Get-TKSecBuiltinAdmin) }
        },
        @{ Id = 'securite-smbv1'; Category = 'Partage de fichiers'; Name = 'Protocole SMBv1'; Admin = $true; Script = {
                Get-TKSecSmb1Check -State (Get-TKSecSmb1State) }
        },
        @{ Id = 'securite-bureau-a-distance'; Category = 'Accès à distance'; Name = 'Bureau à distance'; Script = {
                $cle = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
                Get-TKSecRdpCheck -DenyConnections (Get-TKSecRegistryValue -Path $cle -Name 'fDenyTSConnections') `
                    -UserAuthentication (Get-TKSecRegistryValue -Path ($cle + '\WinStations\RDP-Tcp') -Name 'UserAuthentication') }
        },
        @{ Id = 'securite-bitlocker-systeme'; Category = 'Chiffrement'; Name = 'BitLocker du disque système'; Script = {
                $systeme = [string] $env:SystemDrive
                if (-not $systeme) { $systeme = 'C:' }
                Get-TKSecBitLockerCheck -State (@(Get-TKBitLockerState -Drive $systeme) | Select-Object -First 1) -IsLaptop (Test-TKLaptop) }
        }
    )
}

function Invoke-TKSecurityDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Sécurité du poste' -ModuleId 'Get-TKSecurityDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKSecurityChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKSecurityDiagnostic -Report $Report)
}
