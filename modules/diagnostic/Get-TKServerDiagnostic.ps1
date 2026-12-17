# .TOOLKIT
# Name: Santé d'un serveur Windows
# Category: Diagnostic
# Level: N2
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# QuickScan: Server
# Description: Rôles, services arrêtés, certificats qui expirent, tâches planifiées en échec, partages, redémarrage en attente, disques, DHCP, DNS et AD DS.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Bilan de santé d'un serveur Windows (lecture seule), pour un technicien N2.
.DESCRIPTION
    Vérifications générales : rôles installés, services automatiques arrêtés, certificats
    de l'ordinateur (LocalMachine\My) qui expirent bientôt, tâches planifiées hors Microsoft
    en échec, partages et nombre de sessions ouvertes, redémarrage en attente, espace disque,
    temps depuis le démarrage.
    Selon les rôles présents : remplissage des étendues DHCP, service DNS, services d'un
    contrôleur de domaine (NTDS, Netlogon, DNS, KDC). Aucun dcdiag n'est lancé.
    Sans droits administrateur, certaines lectures (sessions, statistiques DHCP) donnent
    « non vérifiée ». Rien n'est modifié ni redémarré.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKServerDiagnostic.ps1 -Report Both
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

# Résultats de tâche planifiée qui ne sont pas des échecs :
# 0 succès, 0x41301 en cours, 0x41303 jamais lancée, 0x41325 en file d'attente.
$script:TKSrvTacheOk = @(0, 0x41301, 0x41303, 0x41325)
# Services d'un contrôleur de domaine.
$script:TKSrvServicesAd = @('NTDS', 'Netlogon', 'DNS', 'Kdc')

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKSrvSystem {
    <# .SYNOPSIS Système (Win32_OperatingSystem) : ProductType (1 poste, 2 contrôleur, 3 serveur), LastBootUpTime. #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
}

function Get-TKSrvRole {
    <# .SYNOPSIS Rôles installés (Win32_ServerFeature, niveau principal). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_ServerFeature -ErrorAction Stop | Where-Object { [int] $_.ParentID -eq 0 } | ForEach-Object { [string] $_.Name })
}

function Get-TKSrvService {
    <# .SYNOPSIS Services (Win32_Service), filtrés par un filtre WQL. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Filter
    )
    @(Get-CimInstance -ClassName Win32_Service -Filter $Filter -ErrorAction Stop)
}

function Get-TKSrvVolume {
    <# .SYNOPSIS Volumes locaux (Win32_LogicalDisk, type 3 = disque fixe). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
}

function Get-TKSrvCertificate {
    <# .SYNOPSIS Certificats de l'ordinateur (Cert:\LocalMachine\My). #>
    [CmdletBinding()]
    param()
    @(Get-ChildItem -LiteralPath 'Cert:\LocalMachine\My' -ErrorAction Stop)
}

function Get-TKSrvTaskResult {
    <# .SYNOPSIS Tâches planifiées hors Microsoft, actives, avec leur dernier résultat. #>
    [CmdletBinding()]
    param()
    foreach ($t in @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and [string] $_.State -ne 'Disabled' })) {
        $info = $t | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
        [pscustomobject]@{
            Name       = [string] $t.TaskName
            Path       = [string] $t.TaskPath
            LastResult = $(if ($info) { [int64] $info.LastTaskResult } else { $null })
            LastRun    = $(if ($info) { $info.LastRunTime } else { $null })
        }
    }
}

function Get-TKSrvShare {
    <# .SYNOPSIS Partages SMB (Get-SmbShare), hors partages administratifs. #>
    [CmdletBinding()]
    param()
    @(Get-SmbShare -ErrorAction Stop | Where-Object { -not $_.Special -and $_.Name -notmatch '\$$' })
}

function Get-TKSrvSessionCount {
    <# .SYNOPSIS Nombre de sessions SMB ouvertes (droits administrateur nécessaires). #>
    [CmdletBinding()]
    [OutputType([int])]
    param()
    return @(Get-SmbSession -ErrorAction Stop).Count
}

function Get-TKSrvDhcpScope {
    <# .SYNOPSIS Statistiques des étendues DHCP IPv4 (module DhcpServer, droits administrateur). #>
    [CmdletBinding()]
    param()
    if (-not (Get-Command -Name Get-DhcpServerv4ScopeStatistics -ErrorAction SilentlyContinue)) {
        throw 'outils d''administration DHCP (module DhcpServer) absents'
    }
    @(Get-DhcpServerv4ScopeStatistics -ErrorAction Stop)
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKSrvRoleCheck {
    <# .SYNOPSIS Rôles installés, pour information. #>
    [CmdletBinding()]
    param(
        [int] $ProductType,

        [AllowEmptyCollection()]
        [string[]] $Roles = @()
    )
    if ($ProductType -eq 1) {
        return New-TKCheck -Id 'serveur-roles' -Category 'Rôles' -Name 'Rôles installés' -Status Info `
            -Finding 'Cette machine est un poste de travail, pas un serveur : seules les vérifications générales s''appliquent.'
    }
    if ($Roles.Count -eq 0) {
        return New-TKCheck -Id 'serveur-roles' -Category 'Rôles' -Name 'Rôles installés' -Status Info -Finding 'Aucun rôle serveur installé.'
    }
    return New-TKCheck -Id 'serveur-roles' -Category 'Rôles' -Name 'Rôles installés' -Status Info `
        -Finding "Rôle(s) installé(s) : $($Roles -join ', ')." -Data @($Roles | ForEach-Object { [pscustomobject]@{ 'Rôle' = $_ } })
}

function Get-TKSrvCertificateCheck {
    <# .SYNOPSIS Certificats expirés ou qui expirent bientôt. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Certificates = @()
    )
    $jours = Get-TKThreshold -Name 'CertificatExpirationJours'
    $maintenant = Get-Date
    $concernes = @($Certificates | Where-Object { [datetime] $_.NotAfter -le $maintenant.AddDays($jours) } | Sort-Object -Property NotAfter)
    if ($Certificates.Count -eq 0) {
        return New-TKCheck -Id 'serveur-certificats' -Category 'Certificats' -Name 'Certificats de l''ordinateur' -Status Info `
            -Finding 'Aucun certificat dans le magasin de l''ordinateur (LocalMachine\My).'
    }
    if ($concernes.Count -eq 0) {
        return New-TKCheck -Id 'serveur-certificats' -Category 'Certificats' -Name 'Certificats de l''ordinateur' -Status OK `
            -Finding "$($Certificates.Count) certificat(s), aucun n'expire dans les $jours prochains jours."
    }
    $donnees = @($concernes | ForEach-Object {
            $nom = [string] $_.FriendlyName
            if (-not $nom) { $nom = [string] $_.Subject }
            $reste = [int] [math]::Floor(([datetime] $_.NotAfter - $maintenant).TotalDays)
            [pscustomobject]@{
                'Certificat' = $nom
                'Émis par'   = [string] $_.Issuer
                'Expire le'  = ([datetime] $_.NotAfter).ToString('dd/MM/yyyy')
                'État'       = $(if ($reste -lt 0) { 'expiré' } else { "expire dans $reste jour(s)" })
                'Empreinte'  = [string] $_.Thumbprint
            }
        })
    $bientot = @($donnees | Where-Object { $_.'État' -ne 'expiré' })
    $expires = @($donnees | Where-Object { $_.'État' -eq 'expiré' })
    return New-TKCheck -Id 'serveur-certificats' -Category 'Certificats' -Name 'Certificats de l''ordinateur' -Status Attention `
        -Finding "$($bientot.Count) certificat(s) expirant dans les $jours jours, $($expires.Count) déjà expiré(s)." `
        -Explanation 'Un certificat expiré bloque le service qui l''utilise (site web en HTTPS, Bureau à distance, LDAPS, messagerie) : les clients affichent une erreur de sécurité ou refusent de se connecter. Un ancien certificat expiré peut aussi n''être qu''un reste inutilisé.' `
        -Advice @('Pour chaque certificat proche de l''expiration, identifier le service qui l''utilise (empreinte dans le tableau).',
            'Planifier son renouvellement avec l''autorité qui l''a émis, avant la date d''expiration.',
            'Pour un certificat déjà expiré, vérifier s''il est encore utilisé avant de le supprimer.') -Data $donnees
}

function Get-TKSrvTaskCheck {
    <# .SYNOPSIS Tâches planifiées hors Microsoft dont la dernière exécution a échoué. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Tasks = @()
    )
    $echecs = @($Tasks | Where-Object { $null -ne $_.LastResult -and $script:TKSrvTacheOk -notcontains [int64] $_.LastResult })
    if ($echecs.Count -eq 0) {
        return New-TKCheck -Id 'serveur-taches-echec' -Category 'Tâches planifiées' -Name 'Tâches planifiées en échec' -Status OK `
            -Finding "$($Tasks.Count) tâche(s) planifiée(s) hors Microsoft, aucune en échec."
    }
    $donnees = @($echecs | ForEach-Object {
            [pscustomobject]@{
                'Tâche'          = "$($_.Path)$($_.Name)"
                'Dernier lancement' = $(if ($_.LastRun) { ([datetime] $_.LastRun).ToString('dd/MM/yyyy HH:mm') } else { 'inconnu' })
                'Résultat'       = ('0x{0:X}' -f [int64] $_.LastResult)
            }
        })
    return New-TKCheck -Id 'serveur-taches-echec' -Category 'Tâches planifiées' -Name 'Tâches planifiées en échec' -Status Attention `
        -Finding "$($echecs.Count) tâche(s) planifiée(s) en échec : $(($echecs | Select-Object -First 3 | ForEach-Object { $_.Name }) -join ', ')." `
        -Explanation 'Ces tâches (souvent des sauvegardes, des scripts d''export ou de maintenance) ont échoué à leur dernière exécution. Un échec de sauvegarde passe souvent inaperçu jusqu''au jour où on en a besoin.' `
        -Advice @('Ouvrir le Planificateur de tâches et consulter l''onglet Historique de chaque tâche en échec.',
            'Rechercher le code de résultat (ex. 0x1 : erreur du script lancé ; 0x80070005 : accès refusé au compte qui exécute la tâche).',
            'Vérifier en priorité les tâches de sauvegarde.') -Data $donnees
}

function Get-TKSrvShareCheck {
    <# .SYNOPSIS Partages et nombre de sessions ouvertes, pour information. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Shares = @(),

        $SessionCount
    )
    $sessions = 'nombre de sessions non lu (droits administrateur nécessaires)'
    if ($null -ne $SessionCount) { $sessions = "$SessionCount session(s) ouverte(s)" }
    if ($Shares.Count -eq 0) {
        return New-TKCheck -Id 'serveur-partages' -Category 'Partages' -Name 'Partages et sessions' -Status Info `
            -Finding "Aucun partage de fichiers (hors partages administratifs) ; $sessions."
    }
    return New-TKCheck -Id 'serveur-partages' -Category 'Partages' -Name 'Partages et sessions' -Status Info `
        -Finding "$($Shares.Count) partage(s) : $(($Shares | ForEach-Object { $_.Name }) -join ', ') ; $sessions." `
        -Advice @('Avant un redémarrage, prévenir les utilisateurs connectés aux partages.') `
        -Data @($Shares | ForEach-Object { [pscustomobject]@{ 'Partage' = [string] $_.Name; 'Dossier' = [string] $_.Path; 'Description' = [string] $_.Description } })
}

function Get-TKSrvRebootCheck {
    <# .SYNOPSIS Redémarrage en attente sur le serveur. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Sources = @()
    )
    if ($Sources.Count -eq 0) {
        return New-TKCheck -Id 'serveur-redemarrage-attente' -Category 'Redémarrage' -Name 'Redémarrage en attente' -Status OK `
            -Finding 'Aucun redémarrage en attente.'
    }
    return New-TKCheck -Id 'serveur-redemarrage-attente' -Category 'Redémarrage' -Name 'Redémarrage en attente' -Status Attention `
        -Finding "Redémarrage en attente ($($Sources -join ', '))." `
        -Explanation 'Des mises à jour ou installations ne seront actives qu''après un redémarrage : en attendant, le serveur reste exposé aux failles qu''elles corrigent.' `
        -Advice @('Planifier le redémarrage dans une fenêtre de maintenance, après avoir prévenu les utilisateurs.',
            'Vérifier ensuite que les services automatiques sont bien repartis (relancer ce diagnostic).')
}

function Get-TKSrvDhcpCheck {
    <# .SYNOPSIS Remplissage des étendues DHCP (si le rôle est présent). #>
    [CmdletBinding()]
    param(
        [bool] $RolePresent,

        [AllowEmptyCollection()]
        [object[]] $Scopes = @(),

        [string] $ErrorText = ''
    )
    if (-not $RolePresent) {
        return New-TKCheck -Id 'serveur-dhcp' -Category 'DHCP' -Name 'Étendues DHCP' -Status Info -Finding 'Rôle DHCP absent : vérification sans objet.'
    }
    if ($ErrorText) {
        return New-TKCheck -Id 'serveur-dhcp' -Category 'DHCP' -Name 'Étendues DHCP' -Status NonVerifie `
            -Finding "Étendues DHCP non lues ($ErrorText)." `
            -Advice @('Relancer en tant qu''administrateur, ou consulter la console DHCP.')
    }
    $attention = Get-TKThreshold -Name 'DhcpEtendueAttentionPct'
    $critique = Get-TKThreshold -Name 'DhcpEtendueCritiquePct'
    $donnees = @($Scopes | ForEach-Object {
            [pscustomobject]@{ 'Étendue' = [string] $_.ScopeId; 'Utilisées' = [string] $_.InUse; 'Libres' = [string] $_.Free; 'Remplissage (%)' = [string] [int] $_.PercentageInUse }
        })
    $pleines = @($Scopes | Where-Object { [double] $_.PercentageInUse -ge $attention })
    if ($pleines.Count -eq 0) {
        return New-TKCheck -Id 'serveur-dhcp' -Category 'DHCP' -Name 'Étendues DHCP' -Status OK `
            -Finding "$($Scopes.Count) étendue(s) DHCP, toutes remplies à moins de $attention %." -Data $donnees
    }
    $statut = 'Attention'
    if (@($pleines | Where-Object { [double] $_.PercentageInUse -ge $critique }).Count -gt 0) { $statut = 'Critique' }
    return New-TKCheck -Id 'serveur-dhcp' -Category 'DHCP' -Name 'Étendues DHCP' -Status $statut `
        -Finding "Étendue(s) DHCP presque pleine(s) : $(($pleines | ForEach-Object { "$($_.ScopeId) ($([int] $_.PercentageInUse) %)" }) -join ', ')." `
        -Explanation 'Quand une étendue est pleine, les nouveaux appareils ne reçoivent plus d''adresse : ils prennent une adresse 169.254.x.x et n''ont pas de réseau.' `
        -Advice @('Vérifier dans la console DHCP les baux attribués à des appareils qui ne sont plus là.',
            'Envisager une durée de bail plus courte (réseau invités) ou un agrandissement de l''étendue, à valider avec le responsable réseau.') -Data $donnees
}

function Get-TKSrvRoleServiceCheck {
    <# .SYNOPSIS Services d'un rôle (DNS, AD DS) : tous doivent tourner. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [string] $Category,

        [Parameter(Mandatory = $true)]
        [string[]] $Expected,

        [AllowEmptyCollection()]
        [object[]] $Services = @(),

        [Parameter(Mandatory = $true)]
        [string] $Explanation
    )
    $presents = @($Services | Where-Object { $Expected -contains [string] $_.Name })
    if ($presents.Count -eq 0) {
        return New-TKCheck -Id $Id -Category $Category -Name $Name -Status Info -Finding "$($Name) : rôle absent, vérification sans objet."
    }
    $donnees = @($Expected | ForEach-Object {
            $n = $_
            $s = @($presents | Where-Object { [string] $_.Name -eq $n }) | Select-Object -First 1
            [pscustomobject]@{ 'Service' = $n; 'État' = $(if ($s) { [string] $s.State } else { 'introuvable' }) }
        })
    $ko = @($donnees | Where-Object { $_.'État' -ne 'Running' })
    if ($ko.Count -eq 0) {
        return New-TKCheck -Id $Id -Category $Category -Name $Name -Status OK -Finding "Services en marche : $($Expected -join ', ')." -Data $donnees
    }
    return New-TKCheck -Id $Id -Category $Category -Name $Name -Status Critique `
        -Finding "Service(s) arrêté(s) ou absent(s) : $(($ko | ForEach-Object { "$($_.Service) ($($_.'État'))" }) -join ', ')." `
        -Explanation $Explanation `
        -Advice @('Consulter le journal Système et le journal du rôle (Directory Service, DNS Server) à l''heure de l''arrêt.',
            'Relancer le service depuis la console Services seulement après avoir compris pourquoi il s''est arrêté.',
            'Sur un contrôleur de domaine, prévenir le responsable : tout le domaine peut être touché.') -Data $donnees
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKServerChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'serveur-roles'; Category = 'Rôles'; Name = 'Rôles installés'; Script = {
                $os = Get-TKSrvSystem
                $roles = @()
                if ([int] $os.ProductType -ne 1) { $roles = @(Get-TKSrvRole) }
                Get-TKSrvRoleCheck -ProductType ([int] $os.ProductType) -Roles $roles }
        },
        @{ Id = 'serveur-uptime'; Category = 'Démarrage'; Name = 'Temps depuis le démarrage'; Script = {
                Get-TKUptimeCheck -Id 'serveur-uptime' -LastBoot ([datetime] (Get-TKSrvSystem).LastBootUpTime) }
        },
        @{ Id = 'serveur-redemarrage-attente'; Category = 'Redémarrage'; Name = 'Redémarrage en attente'; Script = {
                Get-TKSrvRebootCheck -Sources @(Get-TKPendingReboot) }
        },
        @{ Id = 'serveur-services-arretes'; Category = 'Services'; Name = 'Services automatiques arrêtés'; Script = {
                Get-TKAutoServiceCheck -Id 'serveur-services-arretes' -Services @(Get-TKSrvService -Filter "StartMode='Auto' AND State<>'Running'") }
        },
        @{ Id = 'serveur-espace'; Category = 'Espace disque'; Name = 'Espace libre des volumes'; Remediation = 'Clear-TKTempFiles'; Script = {
                Get-TKVolumeSpaceCheck -Id 'serveur-espace' -Remediation 'Clear-TKTempFiles' -Volumes @(Get-TKSrvVolume) }
        },
        @{ Id = 'serveur-certificats'; Category = 'Certificats'; Name = 'Certificats de l''ordinateur'; Script = {
                Get-TKSrvCertificateCheck -Certificates @(Get-TKSrvCertificate) }
        },
        @{ Id = 'serveur-taches-echec'; Category = 'Tâches planifiées'; Name = 'Tâches planifiées en échec'; Script = {
                Get-TKSrvTaskCheck -Tasks @(Get-TKSrvTaskResult) }
        },
        @{ Id = 'serveur-partages'; Category = 'Partages'; Name = 'Partages et sessions'; Admin = $true; Script = {
                $sessions = $null
                try { $sessions = Get-TKSrvSessionCount } catch { $sessions = $null }
                Get-TKSrvShareCheck -Shares @(Get-TKSrvShare) -SessionCount $sessions }
        },
        @{ Id = 'serveur-dhcp'; Category = 'DHCP'; Name = 'Étendues DHCP'; Admin = $true; Script = {
                $present = @(Get-TKSrvService -Filter "Name='DHCPServer'").Count -gt 0
                $etendues = @()
                $erreur = ''
                if ($present) {
                    try { $etendues = @(Get-TKSrvDhcpScope) } catch { $erreur = $_.Exception.Message }
                }
                Get-TKSrvDhcpCheck -RolePresent $present -Scopes $etendues -ErrorText $erreur }
        },
        @{ Id = 'serveur-dns'; Category = 'DNS'; Name = 'Service DNS'; Script = {
                Get-TKSrvRoleServiceCheck -Id 'serveur-dns' -Name 'Service DNS' -Category 'DNS' -Expected @('DNS') `
                    -Services @(Get-TKSrvService -Filter "Name='DNS'") `
                    -Explanation 'Le serveur DNS traduit les noms en adresses pour tout le réseau. Arrêté, les postes ne trouvent plus ni les serveurs ni Internet, et l''ouverture de session au domaine échoue.' }
        },
        @{ Id = 'serveur-ad-ds'; Category = 'Active Directory'; Name = 'Services du contrôleur de domaine'; Script = {
                $filtre = (($script:TKSrvServicesAd | ForEach-Object { "Name='$_'" }) -join ' OR ')
                $services = @(Get-TKSrvService -Filter $filtre)
                # Sans NTDS, la machine n'est pas contrôleur de domaine.
                if (@($services | Where-Object { [string] $_.Name -eq 'NTDS' }).Count -eq 0) { $services = @() }
                Get-TKSrvRoleServiceCheck -Id 'serveur-ad-ds' -Name 'Services du contrôleur de domaine' -Category 'Active Directory' `
                    -Expected $script:TKSrvServicesAd -Services $services `
                    -Explanation 'Un contrôleur de domaine a besoin de la base de l''annuaire (NTDS), de Netlogon (ouvertures de session), du DNS et du KDC (tickets Kerberos). Si l''un d''eux est arrêté, les utilisateurs ne peuvent plus s''authentifier sur ce contrôleur.' }
        }
    )
}

function Invoke-TKServerDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Santé d''un serveur Windows' -ModuleId 'Get-TKServerDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKServerChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKServerDiagnostic -Report $Report)
}
