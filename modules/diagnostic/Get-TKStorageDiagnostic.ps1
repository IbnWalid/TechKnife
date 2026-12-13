# .TOOLKIT
# Name: Stockage et santé des disques
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Espace libre par volume, santé et usure des disques, dossiers volumineux (TEMP, cache Windows Update, Téléchargements), BitLocker.
# .ENDTOOLKIT

<#
.SYNOPSIS
    État du stockage d'un poste Windows (lecture seule).
.DESCRIPTION
    Vérifications : espace libre de chaque volume local, santé des disques physiques
    (Get-PhysicalDisk), usure et température (Get-StorageReliabilityCounter : droits
    administrateur nécessaires, sinon « non vérifiée »), taille des dossiers qui grossissent
    souvent (TEMP, cache de Windows Update, Téléchargements) et état BitLocker par volume.
    Rien n'est supprimé : les nettoyages seront proposés par les modules de correction.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKStorageDiagnostic.ps1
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

# Valeurs de la propriété Windows « System.Volume.BitLockerProtection » (lisible sans droits
# administrateur). Seules 1 et 2 sont jugées ; les autres sont affichées telles quelles.
$script:TKStoBitLockerShell = @{
    0 = 'non chiffrable'
    1 = 'activé'
    2 = 'désactivé'
    3 = 'chiffrement en cours'
    4 = 'déchiffrement en cours'
    5 = 'protection suspendue'
    6 = 'activé (verrouillé)'
}

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKStoVolume {
    <# .SYNOPSIS Volumes locaux (Win32_LogicalDisk, type 3 = disque fixe). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop)
}

function Get-TKStoPhysicalDisk {
    <# .SYNOPSIS Disques physiques (Get-PhysicalDisk). #>
    [CmdletBinding()]
    param()
    @(Get-PhysicalDisk -ErrorAction Stop)
}

function Get-TKStoReliability {
    <#
    .SYNOPSIS
        Compteurs de fiabilité par disque (usure, température). Droits administrateur requis.
    #>
    [CmdletBinding()]
    param()
    foreach ($disque in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $compteur = $disque | Get-StorageReliabilityCounter -ErrorAction Stop
        [pscustomobject]@{
            Disk        = [string] $disque.FriendlyName
            Wear        = $compteur.Wear
            Temperature = $compteur.Temperature
        }
    }
}

function Get-TKStoFolderSize {
    <#
    .SYNOPSIS
        Taille d'un dossier en Mo (fichiers lisibles seulement), ou $null s'il n'existe pas.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }
    $total = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum).Sum
    return [math]::Round([double] $total / 1MB)
}

function Get-TKStoDownloadsPath {
    <# .SYNOPSIS Dossier Téléchargements de l'utilisateur (même s'il a été déplacé). #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $cle = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'
    $valeur = Get-ItemProperty -LiteralPath $cle -Name '{374DE290-123F-4565-9164-39C4925E467B}' -ErrorAction SilentlyContinue
    if ($valeur) {
        return [string] $valeur.'{374DE290-123F-4565-9164-39C4925E467B}'
    }
    return (Join-Path $env:USERPROFILE 'Downloads')
}

function Get-TKStoWatchedFolder {
    <# .SYNOPSIS Dossiers qui grossissent souvent : TEMP, cache Windows Update, Téléchargements. #>
    [CmdletBinding()]
    param()
    @(
        @{ Label = 'Fichiers temporaires (TEMP)'; Path = [System.IO.Path]::GetTempPath() },
        @{ Label = 'Cache Windows Update'; Path = [System.IO.Path]::Combine([string] $env:SystemRoot, 'SoftwareDistribution\Download') },
        @{ Label = 'Téléchargements'; Path = (Get-TKStoDownloadsPath) }
    )
}

function Get-TKStoBitLocker {
    <#
    .SYNOPSIS
        État BitLocker par volume : Get-BitLockerVolume avec droits administrateur,
        sinon la propriété « System.Volume.BitLockerProtection » de l'Explorateur.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Drives
    )
    if ((Test-TKAdmin) -and (Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
        foreach ($v in @(Get-BitLockerVolume -ErrorAction Stop)) {
            [pscustomobject]@{
                Drive  = [string] $v.MountPoint
                Code   = $(if ([string] $v.ProtectionStatus -eq 'On') { 1 } elseif ([string] $v.VolumeStatus -eq 'FullyDecrypted') { 2 } else { -1 })
                Detail = "$($v.VolumeStatus), protection $($v.ProtectionStatus)"
            }
        }
        return
    }
    $shell = New-Object -ComObject Shell.Application
    foreach ($lecteur in $Drives) {
        $code = $shell.NameSpace($lecteur + '\').Self.ExtendedProperty('System.Volume.BitLockerProtection')
        [pscustomobject]@{ Drive = $lecteur; Code = $(if ($null -eq $code) { -1 } else { [int] $code }); Detail = '' }
    }
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKStoSpaceCheck {
    <# .SYNOPSIS Espace libre de chaque volume local. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Volumes = @()
    )
    $attention = Get-TKThreshold -Name 'DisqueLibreAttentionPct'
    $critique = Get-TKThreshold -Name 'DisqueLibreCritiquePct'
    $lignes = @()
    foreach ($v in @($Volumes | Where-Object { [double] $_.Size -gt 0 })) {
        $pct = [int] [math]::Floor(100 * [double] $v.FreeSpace / [double] $v.Size)
        $niveau = 'OK'
        if ($pct -lt $critique) { $niveau = 'Critique' } elseif ($pct -lt $attention) { $niveau = 'Attention' }
        $lignes += [pscustomobject]@{
            'Volume'     = [string] $v.DeviceID
            'Nom'        = [string] $v.VolumeName
            'Taille (Go)' = [string] [math]::Round([double] $v.Size / 1GB, 1)
            'Libre (Go)' = [string] [math]::Round([double] $v.FreeSpace / 1GB, 1)
            'Libre (%)'  = [string] $pct
            'État'       = $niveau
        }
    }
    if ($lignes.Count -eq 0) {
        return New-TKCheck -Id 'stockage-espace' -Category 'Espace disque' -Name 'Espace libre des volumes' -Status NonVerifie `
            -Finding 'Aucun volume local lisible.'
    }
    $resume = ($lignes | ForEach-Object { "$($_.Volume) $($_.'Libre (Go)') Go libres ($($_.'Libre (%)') %)" }) -join ', '
    $statut = 'OK'
    if (@($lignes | Where-Object { $_.'État' -eq 'Critique' }).Count -gt 0) { $statut = 'Critique' }
    elseif (@($lignes | Where-Object { $_.'État' -eq 'Attention' }).Count -gt 0) { $statut = 'Attention' }
    if ($statut -eq 'OK') {
        return New-TKCheck -Id 'stockage-espace' -Category 'Espace disque' -Name 'Espace libre des volumes' -Status OK -Finding "$resume." -Data $lignes
    }
    return New-TKCheck -Id 'stockage-espace' -Category 'Espace disque' -Name 'Espace libre des volumes' -Status $statut `
        -Finding "Espace libre faible : $((@($lignes | Where-Object { $_.'État' -ne 'OK' }) | ForEach-Object { "$($_.Volume) $($_.'Libre (Go)') Go libres ($($_.'Libre (%)') %)" }) -join ', ')." `
        -Explanation "Un volume presque plein ralentit Windows, empêche les mises à jour de s'installer et peut faire échouer l'enregistrement de documents. Seuils : à surveiller sous $attention %, critique sous $critique % d'espace libre." `
        -Advice @('Regarder la vérification « Dossiers volumineux » ci-dessous pour trouver ce qui prend de la place.',
            'Avec l''utilisateur, vider la corbeille et trier le dossier Téléchargements.',
            'Le nettoyage des fichiers temporaires sera proposé par un module de correction ; escalader en N2 si l''espace reste insuffisant (disque à agrandir).') -Data $lignes
}

function Get-TKStoHealthCheck {
    <# .SYNOPSIS Santé des disques physiques selon Windows. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Disks = @()
    )
    if ($Disks.Count -eq 0) {
        return New-TKCheck -Id 'stockage-sante-disques' -Category 'Disques physiques' -Name 'Santé des disques' -Status NonVerifie `
            -Finding 'Aucun disque physique lisible.'
    }
    $donnees = @($Disks | ForEach-Object {
            [pscustomobject]@{
                'Disque'        = [string] $_.FriendlyName
                'Type'          = "$($_.MediaType) $($_.BusType)".Trim()
                'Taille (Go)'   = [string] [math]::Round([double] $_.Size / 1GB)
                'Santé'         = [string] $_.HealthStatus
                'État'          = [string] (@($_.OperationalStatus) -join ', ')
            }
        })
    $malades = @($Disks | Where-Object { [string] $_.HealthStatus -eq 'Unhealthy' })
    $fragiles = @($Disks | Where-Object { [string] $_.HealthStatus -eq 'Warning' })
    if ($malades.Count -eq 0 -and $fragiles.Count -eq 0) {
        return New-TKCheck -Id 'stockage-sante-disques' -Category 'Disques physiques' -Name 'Santé des disques' -Status OK `
            -Finding "$($Disks.Count) disque(s) physique(s), tous en bonne santé selon Windows." -Data $donnees
    }
    $statut = 'Attention'
    $concernes = $fragiles
    if ($malades.Count -gt 0) {
        $statut = 'Critique'
        $concernes = $malades
    }
    return New-TKCheck -Id 'stockage-sante-disques' -Category 'Disques physiques' -Name 'Santé des disques' -Status $statut `
        -Finding "Disque(s) signalé(s) par Windows : $(($concernes | ForEach-Object { "$($_.FriendlyName) ($($_.HealthStatus))" }) -join ', ')." `
        -Explanation 'Windows lit l''autodiagnostic du disque (SMART). « Warning » annonce une panne probable ; « Unhealthy » signifie que le disque est en train de lâcher : les données sont en danger.' `
        -Advice @('Avant toute autre action, vérifier qu''une sauvegarde récente existe, ou en faire une.',
            'Éviter les opérations lourdes sur ce disque (défragmentation, gros transferts).',
            'Escalader en N2 pour le remplacement du disque.') -Data $donnees
}

function Get-TKStoReliabilityCheck {
    <# .SYNOPSIS Usure et température des disques. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Counters = @(),

        [bool] $IsAdmin = $true
    )
    if (-not $IsAdmin) {
        return New-TKCheck -Id 'stockage-usure-temperature' -Category 'Disques physiques' -Name 'Usure et température' -Status NonVerifie `
            -Finding 'Usure et température non lues : droits administrateur nécessaires.' `
            -Advice @('Relancer TechKnife en tant qu''administrateur pour lire ces compteurs, si la situation le justifie.')
    }
    $lus = @($Counters | Where-Object { $null -ne $_.Wear -or ($null -ne $_.Temperature -and [int] $_.Temperature -gt 0) })
    if ($lus.Count -eq 0) {
        return New-TKCheck -Id 'stockage-usure-temperature' -Category 'Disques physiques' -Name 'Usure et température' -Status NonVerifie `
            -Finding 'Les disques ne communiquent ni leur usure ni leur température.'
    }
    $usureAtt = Get-TKThreshold -Name 'DisqueUsureAttentionPct'
    $usureCrit = Get-TKThreshold -Name 'DisqueUsureCritiquePct'
    $tempAtt = Get-TKThreshold -Name 'DisqueTemperatureAttentionC'
    $tempCrit = Get-TKThreshold -Name 'DisqueTemperatureCritiqueC'
    $statut = 'OK'
    $donnees = @()
    foreach ($c in $lus) {
        $niveau = 'OK'
        if (($null -ne $c.Wear -and [int] $c.Wear -ge $usureCrit) -or ([int] $c.Temperature -ge $tempCrit)) { $niveau = 'Critique' }
        elseif (($null -ne $c.Wear -and [int] $c.Wear -ge $usureAtt) -or ([int] $c.Temperature -ge $tempAtt)) { $niveau = 'Attention' }
        if ($niveau -eq 'Critique' -or ($niveau -eq 'Attention' -and $statut -eq 'OK')) { $statut = $niveau }
        $donnees += [pscustomobject]@{
            'Disque'           = $c.Disk
            'Usure (%)'        = $(if ($null -ne $c.Wear) { [string] $c.Wear } else { 'non communiquée' })
            'Température (°C)' = $(if ([int] $c.Temperature -gt 0) { [string] $c.Temperature } else { 'non communiquée' })
            'État'             = $niveau
        }
    }
    $resume = ($donnees | ForEach-Object { "$($_.Disque) : usure $($_.'Usure (%)') %, $($_.'Température (°C)') °C" }) -join ' ; '
    if ($statut -eq 'OK') {
        return New-TKCheck -Id 'stockage-usure-temperature' -Category 'Disques physiques' -Name 'Usure et température' -Status OK -Finding "$resume." -Data $donnees
    }
    return New-TKCheck -Id 'stockage-usure-temperature' -Category 'Disques physiques' -Name 'Usure et température' -Status $statut `
        -Finding "$resume." `
        -Explanation "L'usure indique la part de la durée de vie d'un SSD déjà consommée ; une température élevée abrège la vie du disque. Seuils : usure $usureAtt % (critique $usureCrit %), température $tempAtt °C (critique $tempCrit °C)." `
        -Advice @('Vérifier qu''une sauvegarde récente existe.',
            'Pour la température : vérifier que les aérations ne sont pas obstruées et que le ventilateur tourne.',
            'Escalader en N2 pour planifier le remplacement d''un disque très usé.') -Data $donnees
}

function Get-TKStoFolderCheck {
    <# .SYNOPSIS Taille des dossiers qui grossissent souvent. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Folders = @()
    )
    $seuil = Get-TKThreshold -Name 'DossierVolumineuxAttentionMo'
    $lus = @($Folders | Where-Object { $null -ne $_.SizeMB })
    if ($lus.Count -eq 0) {
        return New-TKCheck -Id 'stockage-dossiers-volumineux' -Category 'Espace disque' -Name 'Dossiers volumineux' -Status NonVerifie `
            -Finding 'Aucun des dossiers surveillés n''a pu être mesuré.'
    }
    $donnees = @($lus | ForEach-Object { [pscustomobject]@{ 'Dossier' = $_.Label; 'Chemin' = $_.Path; 'Taille (Mo)' = [string] $_.SizeMB } })
    $resume = ($lus | ForEach-Object { "$($_.Label) $($_.SizeMB) Mo" }) -join ', '
    $gros = @($lus | Where-Object { $_.SizeMB -ge $seuil })
    if ($gros.Count -eq 0) {
        return New-TKCheck -Id 'stockage-dossiers-volumineux' -Category 'Espace disque' -Name 'Dossiers volumineux' -Status OK -Finding "$resume." -Data $donnees
    }
    return New-TKCheck -Id 'stockage-dossiers-volumineux' -Category 'Espace disque' -Name 'Dossiers volumineux' -Status Attention `
        -Finding "Dossier(s) de plus de $seuil Mo : $(($gros | ForEach-Object { "$($_.Label) ($($_.SizeMB) Mo)" }) -join ', ')." `
        -Explanation 'Les fichiers temporaires et le cache de Windows Update peuvent souvent être vidés sans perte ; le dossier Téléchargements contient en revanche des fichiers de l''utilisateur.' `
        -Advice @('Téléchargements : trier avec l''utilisateur, ne rien supprimer sans son accord.',
            'Fichiers temporaires et cache Windows Update : le nettoyage sera proposé par un module de correction.',
            'En attendant, l''outil Windows « Nettoyage de disque » permet de libérer cet espace en toute sécurité.') -Data $donnees
}

function Get-TKStoBitLockerCheck {
    <# .SYNOPSIS État BitLocker de chaque volume, pour information. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $States = @()
    )
    if ($States.Count -eq 0) {
        return New-TKCheck -Id 'stockage-bitlocker' -Category 'Chiffrement' -Name 'BitLocker par volume' -Status NonVerifie `
            -Finding 'État BitLocker illisible.'
    }
    $donnees = @($States | ForEach-Object {
            $libelle = $script:TKStoBitLockerShell[[int] $_.Code]
            if (-not $libelle) { $libelle = 'inconnu' }
            if ($_.Detail) { $libelle = "$libelle ($($_.Detail))" }
            [pscustomobject]@{ 'Volume' = $_.Drive; 'BitLocker' = $libelle }
        })
    $resume = ($donnees | ForEach-Object { "$($_.Volume) $($_.BitLocker)" }) -join ', '
    return New-TKCheck -Id 'stockage-bitlocker' -Category 'Chiffrement' -Name 'BitLocker par volume' -Status Info -Finding "BitLocker : $resume." `
        -Explanation 'BitLocker chiffre le disque : en cas de vol, les données restent illisibles sans la clé. Avant de changer un disque, une carte mère ou le BIOS d''un poste chiffré, il faut avoir la clé de récupération.' `
        -Advice @('Avant une intervention matérielle sur un volume chiffré, vérifier que la clé de récupération est connue (compte Microsoft, Active Directory ou Entra ID).',
            'L''évaluation de la protection du disque système se trouve dans le module « Sécurité du poste ».') -Data $donnees
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKStorageChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'stockage-espace'; Category = 'Espace disque'; Name = 'Espace libre des volumes'; Script = {
                Get-TKStoSpaceCheck -Volumes @(Get-TKStoVolume) }
        },
        @{ Id = 'stockage-dossiers-volumineux'; Category = 'Espace disque'; Name = 'Dossiers volumineux'; Script = {
                Get-TKStoFolderCheck -Folders @(Get-TKStoWatchedFolder | ForEach-Object {
                        [pscustomobject]@{ Label = $_.Label; Path = $_.Path; SizeMB = (Get-TKStoFolderSize -Path $_.Path) }
                    }) }
        },
        @{ Id = 'stockage-sante-disques'; Category = 'Disques physiques'; Name = 'Santé des disques'; Script = {
                Get-TKStoHealthCheck -Disks @(Get-TKStoPhysicalDisk) }
        },
        @{ Id = 'stockage-usure-temperature'; Category = 'Disques physiques'; Name = 'Usure et température'; Script = {
                if (Test-TKAdmin) {
                    Get-TKStoReliabilityCheck -Counters @(Get-TKStoReliability) -IsAdmin $true
                }
                else {
                    Get-TKStoReliabilityCheck -IsAdmin $false
                } }
        },
        @{ Id = 'stockage-bitlocker'; Category = 'Chiffrement'; Name = 'BitLocker par volume'; Script = {
                $lecteurs = @(Get-TKStoVolume | ForEach-Object { [string] $_.DeviceID })
                Get-TKStoBitLockerCheck -States @(Get-TKStoBitLocker -Drives $lecteurs) }
        }
    )
}

function Invoke-TKStorageDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Stockage et santé des disques' -ModuleId 'Get-TKStorageDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKStorageChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKStorageDiagnostic -Report $Report)
}
