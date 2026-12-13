# .TOOLKIT
# Name: Matériel et pilotes
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Périphériques en erreur (code du Gestionnaire de périphériques expliqué), usure de la batterie, version et date du BIOS.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Repère les périphériques en erreur, l'usure de la batterie et l'âge du BIOS (lecture seule).
.DESCRIPTION
    Vérifications : périphériques signalés en erreur par Windows (Win32_PnPEntity, code
    d'erreur du Gestionnaire de périphériques expliqué en français), usure de la batterie
    d'un portable (capacité actuelle comparée à la capacité d'origine, espace root\wmi),
    version et date du BIOS. Aucun pilote n'est installé ni modifié.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKHardwareDiagnostic.ps1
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

# Codes d'erreur du Gestionnaire de périphériques (documentation Microsoft
# « Device Manager error messages »), résumés pour un technicien N1.
$script:TKMatCodes = @{
    1  = 'mal configuré : pilote absent ou inadapté'
    3  = 'pilote endommagé, ou mémoire insuffisante'
    10 = 'le périphérique ne peut pas démarrer'
    12 = 'ressources insuffisantes (conflit avec un autre périphérique)'
    14 = 'redémarrage nécessaire pour qu''il fonctionne'
    18 = 'pilotes à réinstaller'
    19 = 'configuration incomplète ou endommagée dans le registre'
    21 = 'Windows est en train de retirer ce périphérique'
    22 = 'désactivé (volontairement, dans le Gestionnaire de périphériques)'
    24 = 'absent, ne fonctionne pas, ou pilotes manquants'
    28 = 'pilotes non installés'
    29 = 'désactivé par le BIOS (ressources non fournies)'
    31 = 'Windows ne peut pas charger les pilotes nécessaires'
    32 = 'le service du pilote est désactivé'
    33 = 'ressources impossibles à déterminer'
    34 = 'réglages impossibles à déterminer automatiquement'
    35 = 'le BIOS ne fournit pas les informations nécessaires'
    37 = 'le pilote a signalé un échec à son démarrage'
    38 = 'une ancienne instance du pilote est encore en mémoire (redémarrer)'
    39 = 'pilote endommagé ou manquant'
    40 = 'informations du service du pilote manquantes dans le registre'
    41 = 'pilote chargé mais matériel introuvable'
    42 = 'périphérique en double détecté'
    43 = 'arrêté car il a signalé des problèmes'
    44 = 'arrêté par une application ou un service'
    48 = 'pilote bloqué car incompatible avec cette version de Windows'
    52 = 'signature du pilote invérifiable'
    54 = 'en échec, en cours de réinitialisation'
}

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKMatDevice {
    <# .SYNOPSIS Périphériques signalés en erreur (Win32_PnPEntity, code différent de 0). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_PnPEntity -Filter 'ConfigManagerErrorCode<>0' -ErrorAction Stop)
}

function Get-TKMatBattery {
    <#
    .SYNOPSIS
        Capacités de la batterie (root\wmi) : Designed et Full, en mWh. Lève une erreur si illisible.
    #>
    [CmdletBinding()]
    param()
    $origine = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryStaticData -ErrorAction Stop)
    $actuelle = @(Get-CimInstance -Namespace 'root\wmi' -ClassName BatteryFullChargedCapacity -ErrorAction Stop)
    [pscustomobject]@{
        Designed = [double] ($origine | Measure-Object -Property DesignedCapacity -Sum).Sum
        Full     = [double] ($actuelle | Measure-Object -Property FullChargedCapacity -Sum).Sum
    }
}

function Get-TKMatFirmware {
    <# .SYNOPSIS BIOS (Win32_BIOS) : fabricant, version, date. #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_BIOS -ErrorAction Stop
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKMatDeviceCheck {
    <# .SYNOPSIS Périphériques en erreur, avec le code expliqué. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Devices = @()
    )
    # 45 (non connecté) et 47 (prêt pour le retrait) ne sont pas des pannes.
    $liste = @($Devices | Where-Object { @(45, 47) -notcontains [int] $_.ConfigManagerErrorCode })
    if ($liste.Count -eq 0) {
        return New-TKCheck -Id 'materiel-peripheriques' -Category 'Périphériques' -Name 'Périphériques en erreur' -Status OK `
            -Finding 'Aucun périphérique en erreur dans le Gestionnaire de périphériques.'
    }
    $donnees = @($liste | ForEach-Object {
            $code = [int] $_.ConfigManagerErrorCode
            $sens = $script:TKMatCodes[$code]
            if (-not $sens) { $sens = 'erreur non détaillée (voir le Gestionnaire de périphériques)' }
            $nom = [string] $_.Name
            if (-not $nom) { $nom = "(sans nom) $([string] $_.DeviceID)" }
            [pscustomobject]@{ 'Périphérique' = $nom; 'Classe' = [string] $_.PNPClass; 'Code' = [string] $code; 'Signification' = $sens }
        })
    $pannes = @($donnees | Where-Object { $_.Code -ne '22' })
    if ($pannes.Count -eq 0) {
        return New-TKCheck -Id 'materiel-peripheriques' -Category 'Périphériques' -Name 'Périphériques en erreur' -Status Info `
            -Finding "$($donnees.Count) périphérique(s) désactivé(s) volontairement (code 22) : $(($donnees | ForEach-Object { $_.'Périphérique' }) -join ', ')." `
            -Explanation 'Un périphérique désactivé l''a été par quelqu''un, dans le Gestionnaire de périphériques. Ce n''est pas une panne.' `
            -Advice @('Si l''utilisateur se plaint de ce périphérique (Wi-Fi, webcam...), vérifier avec lui pourquoi il a été désactivé.') -Data $donnees
    }
    $resume = ($pannes | Select-Object -First 3 | ForEach-Object { "$($_.'Périphérique') (code $($_.Code) : $($_.Signification))" }) -join ' ; '
    return New-TKCheck -Id 'materiel-peripheriques' -Category 'Périphériques' -Name 'Périphériques en erreur' -Status Attention `
        -Finding "$($pannes.Count) périphérique(s) en erreur : $resume." `
        -Explanation 'Windows signale ces périphériques comme ne fonctionnant pas correctement. Le code d''erreur dit pourquoi : le plus souvent un pilote manquant ou défectueux.' `
        -Advice @('Ouvrir le Gestionnaire de périphériques (devmgmt.msc) pour voir le détail de chaque périphérique signalé.',
            'Pilotes manquants (codes 18, 28) : installer le pilote depuis le site du constructeur de l''ordinateur, avec l''accord de l''utilisateur.',
            'Code 14 ou 38 : redémarrer le poste, puis relancer ce diagnostic.',
            'Si le périphérique reste en erreur avec le bon pilote, escalader en N2 (matériel défectueux possible).') -Data $donnees
}

function Get-TKMatBatteryCheck {
    <# .SYNOPSIS Usure de la batterie. #>
    [CmdletBinding()]
    param(
        [bool] $IsLaptop,

        $Battery
    )
    if (-not $IsLaptop) {
        return New-TKCheck -Id 'materiel-batterie' -Category 'Batterie' -Name 'Usure de la batterie' -Status Info `
            -Finding 'Pas de batterie détectée (poste fixe).'
    }
    if ($null -eq $Battery -or [double] $Battery.Designed -le 0 -or [double] $Battery.Full -le 0) {
        return New-TKCheck -Id 'materiel-batterie' -Category 'Batterie' -Name 'Usure de la batterie' -Status NonVerifie `
            -Finding 'Capacités de la batterie illisibles.' `
            -Advice @('Générer un rapport détaillé avec « powercfg /batteryreport » dans une invite de commandes (il ne modifie rien).')
    }
    $usure = [int] [math]::Round(100 * (1 - ([double] $Battery.Full / [double] $Battery.Designed)))
    if ($usure -lt 0) { $usure = 0 }
    $constat = "Batterie usée à $usure % : $([math]::Round($Battery.Full / 1000, 1)) Wh aujourd'hui pour $([math]::Round($Battery.Designed / 1000, 1)) Wh d'origine."
    $attention = Get-TKThreshold -Name 'BatterieUsureAttentionPct'
    $critique = Get-TKThreshold -Name 'BatterieUsureCritiquePct'
    if ($usure -lt $attention) {
        return New-TKCheck -Id 'materiel-batterie' -Category 'Batterie' -Name 'Usure de la batterie' -Status OK -Finding $constat
    }
    $statut = 'Attention'
    if ($usure -ge $critique) { $statut = 'Critique' }
    return New-TKCheck -Id 'materiel-batterie' -Category 'Batterie' -Name 'Usure de la batterie' -Status $statut -Finding $constat `
        -Explanation 'Une batterie perd de la capacité avec les cycles de charge : l''autonomie baisse d''autant. Une batterie très usée peut aussi provoquer des extinctions brutales.' `
        -Advice @('Prévenir l''utilisateur de la baisse d''autonomie ; brancher le portable pour les longues réunions.',
            'Si la batterie gonfle (coque qui se déforme, pavé tactile soulevé), arrêter de l''utiliser et escalader immédiatement.',
            'Escalader en N2 pour un remplacement (vérifier la garantie).')
}

function Get-TKMatBiosCheck {
    <# .SYNOPSIS Version et date du BIOS, pour information. #>
    [CmdletBinding()]
    param(
        $Bios
    )
    if ($null -eq $Bios) {
        return New-TKCheck -Id 'materiel-bios' -Category 'BIOS' -Name 'Version du BIOS' -Status NonVerifie -Finding 'BIOS illisible.'
    }
    $date = 'date inconnue'
    if ($Bios.ReleaseDate) {
        $date = ([datetime] $Bios.ReleaseDate).ToString('dd/MM/yyyy')
    }
    return New-TKCheck -Id 'materiel-bios' -Category 'BIOS' -Name 'Version du BIOS' -Status Info `
        -Finding "BIOS $($Bios.Manufacturer), version $($Bios.SMBIOSBIOSVersion), du $date." `
        -Explanation 'Les constructeurs publient des mises à jour du BIOS qui corrigent des failles de sécurité et des problèmes de stabilité.' `
        -Advice @('En cas d''écrans bleus ou d''erreurs matérielles, comparer cette version à la dernière publiée sur le site du constructeur.',
            'La mise à jour d''un BIOS comporte un risque : escalader en N2 (et vérifier la clé de récupération BitLocker avant).')
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKHardwareChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'materiel-peripheriques'; Category = 'Périphériques'; Name = 'Périphériques en erreur'; Script = {
                Get-TKMatDeviceCheck -Devices @(Get-TKMatDevice) }
        },
        @{ Id = 'materiel-batterie'; Category = 'Batterie'; Name = 'Usure de la batterie'; Script = {
                if (Test-TKLaptop) {
                    $batterie = $null
                    try {
                        $batterie = Get-TKMatBattery
                    }
                    catch {
                        Write-TKLog -Level Debug -Message "Batterie illisible : $($_.Exception.Message)" -NoConsole
                    }
                    Get-TKMatBatteryCheck -IsLaptop $true -Battery $batterie
                }
                else {
                    Get-TKMatBatteryCheck -IsLaptop $false
                } }
        },
        @{ Id = 'materiel-bios'; Category = 'BIOS'; Name = 'Version du BIOS'; Script = {
                Get-TKMatBiosCheck -Bios (Get-TKMatFirmware) }
        }
    )
}

function Invoke-TKHardwareDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Matériel et pilotes' -ModuleId 'Get-TKHardwareDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKHardwareChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKHardwareDiagnostic -Report $Report)
}
