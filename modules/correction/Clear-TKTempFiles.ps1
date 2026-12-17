# .TOOLKIT
# Name: Nettoyage des fichiers temporaires
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Supprime les fichiers temporaires anciens ; corbeille sur demande.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Nettoie les fichiers temporaires anciens et affiche l'espace libéré.
.DESCRIPTION
    Nettoie : le dossier TEMP de l'utilisateur, celui de Windows et le cache d'optimisation
    de la distribution (ces deux derniers avec les droits administrateur), puis la corbeille
    du disque système, après une confirmation à part.
    Seuls les fichiers de plus de N jours sont supprimés (NettoyageAncienneteJours dans
    config/seuils.psd1). Les fichiers utilisés par un programme sont ignorés.
    Les dossiers Téléchargements, Documents et Bureau ne sont jamais touchés.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER IncludeRecycleBin
    Avec -Force : vide aussi la corbeille (sinon elle est laissée, faute de confirmation).
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Clear-TKTempFiles.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [switch] $IncludeRecycleBin,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# Espace libre relevé avant puis après (octets), pour la comparaison.
$script:TKTmpLibre = @()

# --- Lectures -------------------------------------------------------------------

function Get-TKTmpFreeSpace {
    <# .SYNOPSIS Espace libre du disque système, en octets. #>
    [CmdletBinding()]
    [OutputType([double])]
    param()
    return [double] (New-Object -TypeName System.IO.DriveInfo -ArgumentList ([string] $env:SystemDrive)).AvailableFreeSpace
}

function Get-TKTmpProtectedFolder {
    <# .SYNOPSIS Dossiers personnels où rien ne doit jamais être supprimé. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    foreach ($nom in @('MyDocuments', 'DesktopDirectory', 'MyPictures', 'MyMusic', 'MyVideos')) {
        [System.Environment]::GetFolderPath($nom)
    }
    if ($env:USERPROFILE) {
        [System.IO.Path]::Combine($env:USERPROFILE, 'Downloads')
    }
}

function Test-TKTmpFolder {
    <#
    .SYNOPSIS
        $true si un dossier est bien un dossier temporaire : nommé Temp ou Tmp (ou son
        sous-dossier numéroté sur un serveur Bureau à distance) et hors des dossiers personnels.
    .DESCRIPTION
        La variable TEMP peut être mal réglée (racine de disque, dossier de l'utilisateur) :
        dans le doute, le dossier n'est pas nettoyé.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [AllowEmptyString()]
        [string] $Path = ''
    )
    if (-not (Test-TKSafePath -Path $Path -AllowedRoot $Path)) {
        return $false
    }
    $chemin = [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    if ($chemin -notmatch '[\\/](temp|tmp)([\\/]\d+)?$') {
        return $false
    }
    foreach ($perso in @(Get-TKTmpProtectedFolder | Where-Object { $_ })) {
        # Comparaison de texte : elle vaut aussi pour un dossier redirigé ou synchronisé (OneDrive).
        $debut = [System.IO.Path]::GetFullPath($perso).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
        if (($chemin + [System.IO.Path]::DirectorySeparatorChar).StartsWith($debut, [System.StringComparison]::OrdinalIgnoreCase)) {
            return $false
        }
    }
    return $true
}

function Get-TKTmpExclusion {
    <# .SYNOPSIS Dossiers de TechKnife situés dans un dossier temporaire (repli, copie lancée depuis TEMP). #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    $script:TKRacineOutil
    if ($env:TK_ROOT) {
        $env:TK_ROOT
    }
    foreach ($d in @(Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction SilentlyContinue)) {
        $coeur = [System.IO.Path]::Combine($d.FullName, 'core', 'TechKnife.Core.psm1')
        if ($d.Name -like 'TechKnife*' -or (Test-Path -LiteralPath $coeur)) {
            $d.FullName
        }
    }
}

function Get-TKTmpRecycleBin {
    <# .SYNOPSIS Corbeille de l'utilisateur sur le disque système : Count, Bytes. #>
    [CmdletBinding()]
    param()
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $dossier = [System.IO.Path]::Combine([string] $env:SystemDrive + '\', '$Recycle.Bin', $sid)
    $contenu = Get-TKOldFile -Path $dossier -Days 0
    # Un élément supprimé = un fichier $I... (description) et un fichier ou dossier $R... (contenu).
    [pscustomobject]@{ Count = @($contenu.Files | Where-Object { $_.Name -like '$I*' }).Count; Bytes = $contenu.Bytes }
}

# --- Étapes ---------------------------------------------------------------------

function Get-TKTmpPreview {
    <# .SYNOPSIS Phrase d'aperçu : nombre et taille des fichiers concernés. #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [int] $Days
    )
    $r = Get-TKOldFile -Path $Path -Days $Days -Exclude @(Get-TKTmpExclusion -Path $Path)
    return "Aperçu : $($r.Files.Count) fichier(s) de plus de $Days jours, $(Format-TKSize -Bytes $r.Bytes) ($Path)"
}

function Get-TKTempFilesPlan {
    <# .SYNOPSIS Plan de la correction : dossiers nettoyés, cache, corbeille. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $jours = Get-TKThreshold -Name 'NettoyageAncienneteJours'
    $tempUtilisateur = [System.IO.Path]::GetTempPath().TrimEnd('\', '/')
    $tempWindows = [System.IO.Path]::Combine([string] $env:SystemRoot, 'Temp')

    $nettoyer = {
        param($Dossier, $Jours)
        Remove-TKOldFile -Path $Dossier -AllowedRoot $Dossier -Days $Jours -Exclude @(Get-TKTmpExclusion -Path $Dossier) -Confirm:$false
    }
    $apercu = {
        param($Dossier, $Jours)
        Get-TKTmpPreview -Path $Dossier -Days $Jours
    }
    return @{
        Title        = 'Nettoyage des fichiers temporaires'
        RequireAdmin = $false
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
        }
        Steps        = @(
            @{
                Description = "Supprimer les fichiers de plus de $jours jours du dossier temporaire de l'utilisateur"
                Cible       = $tempUtilisateur
                Impact      = 'Aucun effet sur les documents. Les fichiers utilisés par un programme sont laissés en place.'
                Arguments   = @($tempUtilisateur, $jours)
                Preview     = $apercu
                OnError     = 'Continue'
                Script      = $nettoyer
                Skip        = {
                    param($Dossier)
                    if (-not (Test-TKTmpFolder -Path $Dossier)) { "« $Dossier » n'est pas un dossier temporaire reconnu" }
                }
            },
            @{
                Description = "Supprimer les fichiers de plus de $jours jours du dossier temporaire de Windows"
                Cible       = $tempWindows
                Arguments   = @($tempWindows, $jours)
                Preview     = { param($Dossier, $Jours) if (Test-TKAdmin) { Get-TKTmpPreview -Path $Dossier -Days $Jours } }
                OnError     = 'Continue'
                Script      = $nettoyer
                Skip        = {
                    param($Dossier)
                    if (-not (Test-TKAdmin)) { 'droits administrateur nécessaires' }
                    elseif (-not (Test-TKTmpFolder -Path $Dossier)) { "« $Dossier » n'est pas un dossier temporaire reconnu" }
                }
            },
            @{
                Description = 'Vider le cache d''optimisation de la distribution (copies de mises à jour déjà installées)'
                Cible       = 'Cache d''optimisation de la distribution'
                Impact      = 'Windows retéléchargera une mise à jour s''il en a encore besoin.'
                OnError     = 'Continue'
                Script      = { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop }
                Skip        = {
                    if (-not (Test-TKAdmin)) { 'droits administrateur nécessaires' }
                    elseif (-not (Get-Command -Name Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)) { 'commande absente de cette version de Windows' }
                }
            },
            @{
                Id              = 'Corbeille'
                Description     = 'Vider la corbeille de l''utilisateur sur le disque système'
                Cible           = "Corbeille de $($env:SystemDrive)"
                Impact          = 'Définitif : les fichiers de la corbeille ne pourront plus être restaurés.'
                SeparateConfirm = 'Vider aussi la corbeille ? Les fichiers qu''elle contient seront perdus définitivement. Demandez à l''utilisateur.'
                Preview         = {
                    $c = Get-TKTmpRecycleBin
                    "Aperçu : $($c.Count) élément(s), $(Format-TKSize -Bytes $c.Bytes)"
                }
                OnError         = 'Continue'
                Script          = { Clear-RecycleBin -DriveLetter ([string] $env:SystemDrive).Substring(0, 1) -Force -ErrorAction Stop }
                Skip            = { if ((Get-TKTmpRecycleBin).Count -eq 0) { 'corbeille déjà vide' } }
            })
        Measure      = {
            $libre = Get-TKTmpFreeSpace
            $script:TKTmpLibre += $libre
            [ordered]@{ "Espace libre sur $($env:SystemDrive)" = (Format-TKSize -Bytes $libre) }
        }
        Compare      = {
            $gain = $script:TKTmpLibre[-1] - $script:TKTmpLibre[0]
            if ($gain -ge 1MB) { "$(Format-TKSize -Bytes $gain) libérés sur $($env:SystemDrive)" }
            else { 'pas de gain mesurable : il n''y avait presque rien à nettoyer.' }
        }
        Rollback     = 'impossible pour les fichiers supprimés ; ce sont des fichiers de travail anciens que les programmes recréent au besoin. Les dossiers Téléchargements, Documents et Bureau ne sont jamais touchés.'
    }
}

function Invoke-TKTempFiles {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Nom dérivé de celui du module.')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [switch] $IncludeRecycleBin,

        [string] $Report = 'Html'
    )
    $accepter = @()
    if ($IncludeRecycleBin) { $accepter = @('Corbeille') }
    return (Invoke-TKRemediation -Plan (Get-TKTempFilesPlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Accept $accepter -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTempFiles -DryRun:$DryRun -Force:$Force -IncludeRecycleBin:$IncludeRecycleBin -Report $Report)
}
