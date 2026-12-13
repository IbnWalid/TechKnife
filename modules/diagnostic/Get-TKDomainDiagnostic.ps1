# .TOOLKIT
# Name: Domaine, heure et session
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Appartenance au domaine et canal sécurisé, décalage d'heure (Kerberos), dernière application des stratégies, lecteurs réseau, profil temporaire.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Vérifie ce qui fait fonctionner un poste dans un domaine Active Directory (lecture seule).
.DESCRIPTION
    Vérifications : appartenance au domaine, canal sécurisé avec le domaine (test seul, sans
    réparation : Test-ComputerSecureChannel sans -Repair, ou nltest /sc_query), décalage
    d'heure avec la source de temps (w32tm /stripchart, une mesure), date de la dernière
    application des stratégies de groupe, lecteurs réseau et leur état, profil temporaire.
    Sur un poste hors domaine, les vérifications propres au domaine sont « sans objet ».
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKDomainDiagnostic.ps1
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

function Get-TKDomComputer {
    <# .SYNOPSIS Appartenance au domaine (Win32_ComputerSystem) : PartOfDomain, Domain. #>
    [CmdletBinding()]
    param()
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    [pscustomobject]@{ PartOfDomain = [bool] $cs.PartOfDomain; Domain = [string] $cs.Domain }
}

function Test-TKDomSecureChannel {
    <#
    .SYNOPSIS
        Teste le canal sécurisé avec le domaine, SANS jamais le réparer.
    .DESCRIPTION
        Test-ComputerSecureChannel (Windows PowerShell 5.1) est appelé sans -Repair ; sous
        PowerShell 7, où il n'existe pas, nltest /sc_query est utilisé (code retour 0 : canal sain).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Domain
    )
    if (Get-Command -Name Test-ComputerSecureChannel -ErrorAction SilentlyContinue) {
        return [bool] (Test-ComputerSecureChannel -ErrorAction Stop)
    }
    $null = & nltest.exe "/sc_query:$Domain" 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Get-TKDomTimeSource {
    <#
    .SYNOPSIS
        Source de temps configurée, lue dans le registre du service W32Time (lisible sans
        droits administrateur, contrairement à « w32tm /query /source ») :
        'domaine' (Type NT5DS), nom du serveur NTP (Type NTP), ou 'aucune' (NoSync).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $p = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' -ErrorAction Stop
    switch ([string] $p.Type) {
        'NT5DS' { return 'domaine' }
        'AllSync' { return 'domaine' }
        'NoSync' { return 'aucune' }
        default {
            # Premier serveur de la liste, sans ses options (ex. « time.windows.com,0x9 »).
            return ((([string] $p.NtpServer).Trim() -split '\s+')[0] -split ',')[0]
        }
    }
}

function Get-TKDomStripchart {
    <# .SYNOPSIS Une mesure de décalage d'heure avec une source (w32tm /stripchart). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Target
    )
    @(& w32tm.exe /stripchart "/computer:$Target" /samples:1 /dataonly 2>&1 | ForEach-Object { [string] $_ })
}

function Get-TKDomLastPolicy {
    <#
    .SYNOPSIS
        Date de la dernière application des stratégies ordinateur, ou $null si inconnue.
    #>
    [CmdletBinding()]
    param()
    $cle = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\State\Machine\Extension-List\{00000000-0000-0000-0000-000000000000}'
    $v = Get-ItemProperty -LiteralPath $cle -ErrorAction SilentlyContinue
    if ($null -eq $v -or $null -eq $v.EndTimeHi) {
        return $null
    }
    # Date au format FILETIME, découpée en deux moitiés de 32 bits.
    $filetime = ([int64] [uint32] $v.EndTimeHi -shl 32) -bor [int64] [uint32] $v.EndTimeLo
    return [datetime]::FromFileTime($filetime)
}

function Get-TKDomNetworkDrive {
    <# .SYNOPSIS Lecteurs réseau de la session (Win32_NetworkConnection). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_NetworkConnection -ErrorAction Stop | Where-Object { $_.LocalName })
}

function Get-TKDomCurrentProfile {
    <# .SYNOPSIS Profil de l'utilisateur courant (Win32_UserProfile) : LocalPath, Status. #>
    [CmdletBinding()]
    param()
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Get-CimInstance -ClassName Win32_UserProfile -Filter "SID='$sid'" -ErrorAction Stop
}

# --- Analyses et évaluations (sans accès au système) ----------------------------

function ConvertFrom-TKStripchart {
    <#
    .SYNOPSIS
        Extrait le décalage en secondes d'une sortie de w32tm /stripchart /dataonly
        (ex. « 23:07:47, -00.0385715s »), ou $null si aucune mesure n'est lisible.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    foreach ($ligne in $Lines) {
        if ($ligne -match '^\s*\d{1,2}:\d{2}:\d{2},\s*([+-]?\d+[.,]\d+)s\s*$') {
            return [double]::Parse(($Matches[1] -replace ',', '.'), [System.Globalization.CultureInfo]::InvariantCulture)
        }
    }
    return $null
}

function Get-TKDomMembershipCheck {
    <# .SYNOPSIS Appartenance au domaine et canal sécurisé. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Computer,

        $SecureChannel,

        [string] $ErrorText = ''
    )
    if (-not $Computer.PartOfDomain) {
        return New-TKCheck -Id 'domaine-canal-securise' -Category 'Domaine' -Name 'Domaine et canal sécurisé' -Status Info `
            -Finding "Poste hors domaine (groupe de travail $($Computer.Domain))."
    }
    if ($SecureChannel -eq $true) {
        return New-TKCheck -Id 'domaine-canal-securise' -Category 'Domaine' -Name 'Domaine et canal sécurisé' -Status OK `
            -Finding "Poste membre du domaine $($Computer.Domain), canal sécurisé avec le domaine valide."
    }
    if ($null -eq $SecureChannel) {
        return New-TKCheck -Id 'domaine-canal-securise' -Category 'Domaine' -Name 'Domaine et canal sécurisé' -Status NonVerifie `
            -Finding "Poste membre du domaine $($Computer.Domain) ; canal sécurisé non testé ($ErrorText)." `
            -Advice @('Vérifier que le poste est sur le réseau de l''entreprise ou connecté au VPN, puis relancer.')
    }
    return New-TKCheck -Id 'domaine-canal-securise' -Category 'Domaine' -Name 'Domaine et canal sécurisé' -Status Critique `
        -Finding "Poste membre du domaine $($Computer.Domain), mais le canal sécurisé avec le domaine est rompu." `
        -Explanation 'Le poste et le domaine partagent un mot de passe d''ordinateur, changé automatiquement. S''il n''est plus le même des deux côtés (poste restauré, longtemps éteint, nom réutilisé), les utilisateurs du domaine ne peuvent plus ouvrir de session : « La relation d''approbation entre cette station de travail et le domaine principal a échoué ».' `
        -Advice @('Vérifier d''abord que le poste joint bien un contrôleur de domaine (module « Réseau approfondi », résolution du domaine).',
            'Ne pas sortir le poste du domaine pour « réparer » : les profils et droits locaux peuvent en souffrir.',
            'Escalader en N2 : la réparation du canal sécurisé se fait avec un compte autorisé sur le domaine.')
}

function Get-TKDomTimeCheck {
    <# .SYNOPSIS Décalage d'heure avec la source de temps (Kerberos tolère 5 minutes). #>
    [CmdletBinding()]
    param(
        [string] $Source = '',

        $OffsetSeconds,

        [bool] $PartOfDomain
    )
    if (-not $PartOfDomain -and ($Source -eq 'aucune' -or -not $Source)) {
        return New-TKCheck -Id 'domaine-heure' -Category 'Heure' -Name 'Décalage d''heure' -Status Info `
            -Finding 'Aucune source de temps réseau configurée : l''horloge du poste n''est pas synchronisée.'
    }
    if ($null -eq $OffsetSeconds) {
        return New-TKCheck -Id 'domaine-heure' -Category 'Heure' -Name 'Décalage d''heure' -Status NonVerifie `
            -Finding "Décalage d'heure non mesuré : la source de temps ($Source) n'a pas répondu." `
            -Advice @('Vérifier l''accès au réseau, puis relancer ; la synchronisation utilise le port UDP 123.')
    }
    $ecart = [math]::Abs([double] $OffsetSeconds)
    # Le signe de w32tm n'est pas documenté clairement : seul l'écart absolu est affiché.
    $constat = "Écart de $([math]::Round($ecart, 1)) s avec la source de temps ($Source)."
    $attention = Get-TKThreshold -Name 'DecalageHeureAttentionSec'
    $critique = Get-TKThreshold -Name 'DecalageHeureCritiqueSec'
    if ($ecart -lt $attention) {
        return New-TKCheck -Id 'domaine-heure' -Category 'Heure' -Name 'Décalage d''heure' -Status OK -Finding $constat
    }
    $statut = 'Attention'
    if ($ecart -ge $critique) { $statut = 'Critique' }
    return New-TKCheck -Id 'domaine-heure' -Category 'Heure' -Name 'Décalage d''heure' -Status $statut -Finding $constat `
        -Explanation 'L''authentification Kerberos du domaine refuse par défaut un écart de plus de 5 minutes : au-delà, ouverture de session, lecteurs réseau et messagerie échouent. Une horloge mal réglée fausse aussi la date des fichiers et des journaux, et peut faire refuser des certificats de sites web.' `
        -Advice @('Vérifier le fuseau horaire du poste (Paramètres > Heure et langue).',
            'Lancer une synchronisation depuis Paramètres > Heure et langue > Date et heure > « Synchroniser maintenant ».',
            'Si l''écart revient, la pile de la carte mère est peut-être usée, ou la source de temps est injoignable : escalader en N2.')
}

function Get-TKDomPolicyCheck {
    <# .SYNOPSIS Dernière application des stratégies de groupe. #>
    [CmdletBinding()]
    param(
        [bool] $PartOfDomain,

        $LastApplied
    )
    if (-not $PartOfDomain) {
        return New-TKCheck -Id 'domaine-strategies' -Category 'Domaine' -Name 'Stratégies de groupe' -Status Info `
            -Finding 'Poste hors domaine : pas de stratégies de groupe du domaine.'
    }
    if ($null -eq $LastApplied) {
        return New-TKCheck -Id 'domaine-strategies' -Category 'Domaine' -Name 'Stratégies de groupe' -Status NonVerifie `
            -Finding 'Date de la dernière application des stratégies illisible.' `
            -Advice @('Consulter le résultat avec « gpresult /r » dans une invite de commandes.')
    }
    $jours = [int] [math]::Floor(((Get-Date) - [datetime] $LastApplied).TotalDays)
    $constat = "Stratégies ordinateur appliquées le $(([datetime] $LastApplied).ToString('dd/MM/yyyy HH:mm')) (il y a $jours jour(s))."
    $seuil = Get-TKThreshold -Name 'StrategiesAttentionJours'
    if ($jours -lt $seuil) {
        return New-TKCheck -Id 'domaine-strategies' -Category 'Domaine' -Name 'Stratégies de groupe' -Status OK -Finding $constat
    }
    return New-TKCheck -Id 'domaine-strategies' -Category 'Domaine' -Name 'Stratégies de groupe' -Status Attention -Finding $constat `
        -Explanation 'Les stratégies de groupe se réappliquent normalement toutes les 90 minutes quand le poste est sur le réseau de l''entreprise. Une date ancienne signifie que le poste ne joint plus le domaine, ou qu''il a été longtemps hors du réseau.' `
        -Advice @('Vérifier que le poste est sur le réseau de l''entreprise ou le VPN.',
            'Lancer le module « Événements critiques expliqués » : les échecs de stratégie y sont expliqués.',
            'Escalader en N2 si le poste est au bureau et que la date ne change pas.')
}

function Get-TKDomDriveCheck {
    <# .SYNOPSIS Lecteurs réseau de la session et leur état. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Drives = @()
    )
    if ($Drives.Count -eq 0) {
        return New-TKCheck -Id 'domaine-lecteurs-reseau' -Category 'Session' -Name 'Lecteurs réseau' -Status Info `
            -Finding 'Aucun lecteur réseau dans cette session.' `
            -Explanation 'Si TechKnife a été lancé « en tant qu''administrateur », il ne voit pas les lecteurs réseau de la session normale de l''utilisateur.'
    }
    $donnees = @($Drives | ForEach-Object {
            [pscustomobject]@{ 'Lecteur' = [string] $_.LocalName; 'Chemin' = [string] $_.RemoteName; 'État' = [string] $_.ConnectionState; 'Statut' = [string] $_.Status }
        })
    $ko = @($Drives | Where-Object { [string] $_.ConnectionState -ne 'Connected' -or ($_.Status -and [string] $_.Status -ne 'OK') })
    if ($ko.Count -eq 0) {
        return New-TKCheck -Id 'domaine-lecteurs-reseau' -Category 'Session' -Name 'Lecteurs réseau' -Status OK `
            -Finding "$($Drives.Count) lecteur(s) réseau connecté(s) : $(($Drives | ForEach-Object { "$($_.LocalName) $($_.RemoteName)" }) -join ', ')." -Data $donnees
    }
    return New-TKCheck -Id 'domaine-lecteurs-reseau' -Category 'Session' -Name 'Lecteurs réseau' -Status Attention `
        -Finding "Lecteur(s) réseau indisponible(s) : $(($ko | ForEach-Object { "$($_.LocalName) $($_.RemoteName)" }) -join ', ')." `
        -Explanation 'Le lecteur est configuré mais son serveur ne répond pas, ou la connexion a été perdue : l''utilisateur voit une croix rouge et ne peut pas ouvrir ses fichiers partagés.' `
        -Advice @('Ouvrir le lecteur dans l''Explorateur : la reconnexion se fait souvent d''elle-même si le serveur est joignable.',
            'Vérifier que le poste est sur le réseau de l''entreprise ou le VPN.',
            'Si un seul utilisateur est touché alors que le serveur répond aux autres, escalader en N2 (droits ou mot de passe enregistré).') -Data $donnees
}

function Get-TKDomProfileCheck {
    <# .SYNOPSIS Profil temporaire ou endommagé (Win32_UserProfile.Status : 1 temporaire, 8 endommagé). #>
    [CmdletBinding()]
    param(
        $UserProfile
    )
    if ($null -eq $UserProfile) {
        return New-TKCheck -Id 'domaine-profil-temporaire' -Category 'Session' -Name 'Profil de l''utilisateur' -Status NonVerifie `
            -Finding 'Profil de l''utilisateur courant introuvable.'
    }
    $etat = [int] $UserProfile.Status
    if (($etat -band 1) -or ($etat -band 8) -or [string] $UserProfile.LocalPath -match '\\TEMP(\.|$)') {
        return New-TKCheck -Id 'domaine-profil-temporaire' -Category 'Session' -Name 'Profil de l''utilisateur' -Status Critique `
            -Finding "La session utilise un profil temporaire ou endommagé ($($UserProfile.LocalPath))." `
            -Explanation 'Windows n''a pas pu charger le profil habituel : bureau et documents semblent avoir disparu, et tout ce qui est fait dans cette session est perdu à la déconnexion.' `
            -Advice @('Prévenir l''utilisateur : ne rien enregistrer sur le bureau ni dans Documents pour l''instant.',
                'Redémarrer le poste : le profil se recharge parfois normalement.',
                'Si le profil reste temporaire, escalader en N2 (réparation du profil sans supprimer les données).')
    }
    return New-TKCheck -Id 'domaine-profil-temporaire' -Category 'Session' -Name 'Profil de l''utilisateur' -Status OK `
        -Finding "Profil normal chargé ($($UserProfile.LocalPath))."
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKDomainChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'domaine-canal-securise'; Category = 'Domaine'; Name = 'Domaine et canal sécurisé'; Script = {
                $poste = Get-TKDomComputer
                $canal = $null
                $erreur = ''
                if ($poste.PartOfDomain) {
                    try {
                        $canal = Test-TKDomSecureChannel -Domain $poste.Domain
                    }
                    catch {
                        $erreur = $_.Exception.Message
                    }
                }
                Get-TKDomMembershipCheck -Computer $poste -SecureChannel $canal -ErrorText $erreur }
        },
        @{ Id = 'domaine-strategies'; Category = 'Domaine'; Name = 'Stratégies de groupe'; Script = {
                $poste = Get-TKDomComputer
                $date = $null
                if ($poste.PartOfDomain) { $date = Get-TKDomLastPolicy }
                Get-TKDomPolicyCheck -PartOfDomain $poste.PartOfDomain -LastApplied $date }
        },
        @{ Id = 'domaine-heure'; Category = 'Heure'; Name = 'Décalage d''heure'; Script = {
                $poste = Get-TKDomComputer
                $source = Get-TKDomTimeSource
                # Poste au domaine : comparaison avec le domaine ; sinon avec la source configurée.
                $cible = $source
                if ($poste.PartOfDomain) { $cible = $poste.Domain }
                $decalage = $null
                if ($cible -and $cible -ne 'aucune' -and $cible -ne 'domaine') {
                    $decalage = ConvertFrom-TKStripchart -Lines @(Get-TKDomStripchart -Target $cible)
                }
                Get-TKDomTimeCheck -Source $source -OffsetSeconds $decalage -PartOfDomain $poste.PartOfDomain }
        },
        @{ Id = 'domaine-lecteurs-reseau'; Category = 'Session'; Name = 'Lecteurs réseau'; Script = {
                Get-TKDomDriveCheck -Drives @(Get-TKDomNetworkDrive) }
        },
        @{ Id = 'domaine-profil-temporaire'; Category = 'Session'; Name = 'Profil de l''utilisateur'; Script = {
                Get-TKDomProfileCheck -UserProfile (Get-TKDomCurrentProfile) }
        }
    )
}

function Invoke-TKDomainDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Domaine, heure et session' -ModuleId 'Get-TKDomainDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKDomainChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKDomainDiagnostic -Report $Report)
}
