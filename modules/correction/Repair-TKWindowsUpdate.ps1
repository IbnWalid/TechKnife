# .TOOLKIT
# Name: Réparer Windows Update
# Category: Correction
# Level: N2
# Platform: Windows
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Remet à neuf les dossiers de travail de Windows Update.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Répare Windows Update : arrêt des services, dossiers de travail mis de côté, redémarrage.
.DESCRIPTION
    Windows Update garde ses téléchargements dans SoftwareDistribution et ses signatures dans
    catroot2. Abîmés, ils font échouer toutes les mises à jour. La correction arrête les
    services (wuauserv, BITS, cryptsvc, msiserver), renomme ces deux dossiers en
    « .old-<date> » sans rien supprimer, puis relance les services : Windows recrée des
    dossiers neufs. Les services sont relancés même si une étape échoue.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Repair-TKWindowsUpdate.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# Services concernés, dans l'ordre d'arrêt.
$script:TKMajServicesArret = @('wuauserv', 'BITS', 'cryptsvc', 'msiserver')
# Services qui tournaient avant l'arrêt : seuls ceux-là (et wuauserv) sont relancés.
$script:TKMajActifs = @()

function Get-TKMajRepairService {
    <# .SYNOPSIS Services de Windows Update (Win32_Service) : Name, State, StartMode. #>
    [CmdletBinding()]
    param()
    $filtre = ($script:TKMajServicesArret | ForEach-Object { "Name='$_'" }) -join ' OR '
    @(Get-CimInstance -ClassName Win32_Service -Filter $filtre -ErrorAction Stop)
}

function Get-TKMajRepairFolder {
    <# .SYNOPSIS Les deux seuls dossiers que la correction peut renommer. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    [System.IO.Path]::Combine([string] $env:SystemRoot, 'SoftwareDistribution')
    [System.IO.Path]::Combine([string] $env:SystemRoot, 'System32', 'catroot2')
}

function Stop-TKMajRepairService {
    <# .SYNOPSIS Arrête les services en marche et retient lesquels pour les relancer. #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()
    if (-not $PSCmdlet.ShouldProcess('Services Windows Update', 'Arrêter')) {
        return
    }
    $actifs = @(Get-TKMajRepairService | Where-Object { [string] $_.State -eq 'Running' } | ForEach-Object { [string] $_.Name })
    $script:TKMajActifs = $actifs
    foreach ($nom in @($script:TKMajServicesArret | Where-Object { $actifs -contains $_ })) {
        Stop-Service -Name $nom -Force -ErrorAction Stop
    }
    [pscustomobject]@{ Resume = "$($actifs.Count) service(s) arrêté(s)" }
}

function Rename-TKMajRepairFolder {
    <#
    .SYNOPSIS
        Renomme un des deux dossiers en « <nom>.old-<date> ». Rien n'est supprimé.
    .DESCRIPTION
        Le dossier doit faire partie de la liste prévue et ne pas être un lien ni une
        jonction. cryptsvc redémarre parfois tout seul et bloque catroot2 : il est arrêté à
        nouveau avant chaque essai (3 essais).
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    if (-not (Test-TKSafePath -Path $Path -AllowedRoot @(Get-TKMajRepairFolder))) {
        throw "Chemin refusé par sécurité : « $Path »"
    }
    $base = (Split-Path -Leaf $Path) + '.old-' + (Get-Date -Format 'yyyyMMdd')
    $nouveau = $base
    $parent = Split-Path -Parent $Path
    for ($i = 2; Test-Path -LiteralPath (Join-Path $parent $nouveau); $i++) {
        $nouveau = "$base-$i"
    }
    if (-not $PSCmdlet.ShouldProcess($Path, "Renommer en $nouveau")) {
        return
    }
    for ($essai = 1; $true; $essai++) {
        try {
            Rename-Item -LiteralPath $Path -NewName $nouveau -ErrorAction Stop
            break
        }
        catch {
            if ($essai -ge 3) {
                throw "dossier encore utilisé par Windows, non renommé : $Path. Redémarrer le poste puis recommencer."
            }
            Start-Sleep -Seconds 2
            Stop-Service -Name cryptsvc -Force -ErrorAction SilentlyContinue
        }
    }
    [pscustomobject]@{ Resume = "dossier conservé sous le nom $nouveau" }
}

function Start-TKMajRepairService {
    <# .SYNOPSIS Relance les services arrêtés, et Windows Update dans tous les cas. #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()
    $noms = @($script:TKMajActifs) + @('cryptsvc', 'wuauserv') | Select-Object -Unique
    $echecs = @()
    foreach ($nom in $noms) {
        if ($PSCmdlet.ShouldProcess($nom, 'Démarrer')) {
            try {
                Start-Service -Name $nom -ErrorAction Stop
            }
            catch {
                $echecs += $nom
            }
        }
    }
    if ($echecs.Count -gt 0) {
        throw "service(s) non relancé(s) : $($echecs -join ', '). Redémarrer le poste, puis vérifier leur état."
    }
    [pscustomobject]@{ Resume = 'services relancés' }
}

function Get-TKWindowsUpdatePlan {
    <# .SYNOPSIS Plan de la correction : services, dossiers mis de côté, services. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    $distribution, $signatures = @(Get-TKMajRepairFolder)
    $absent = { param($Dossier) if (-not (Test-Path -LiteralPath $Dossier)) { 'dossier absent, Windows le recréera' } }
    $renommer = { param($Dossier) Rename-TKMajRepairFolder -Path $Dossier -Confirm:$false }
    return @{
        Title        = 'Réparer Windows Update'
        RequireAdmin = $true
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.'; return }
            $maj = @(Get-TKMajRepairService | Where-Object { [string] $_.Name -eq 'wuauserv' })
            if ($maj.Count -eq 0) { 'le service Windows Update est absent de cette machine.' }
            elseif ([string] $maj[0].StartMode -eq 'Disabled') {
                'le service Windows Update est désactivé, peut-être volontairement (parc géré) : à voir avec le responsable informatique.'
            }
        }
        Steps        = @(
            @{
                Description = 'Arrêter les services Windows Update, BITS, Cryptographie et Windows Installer'
                Cible       = 'Services wuauserv, BITS, cryptsvc, msiserver'
                Impact      = 'Aucune mise à jour ni installation de logiciel possible pendant quelques minutes. Ne pas lancer pendant l''installation d''une mise à jour.'
                Preview     = { if (@(Get-TKPendingReboot).Count -gt 0) { 'Attention : un redémarrage est en attente. Redémarrer d''abord règle souvent le problème.' } }
                Script      = { Stop-TKMajRepairService -Confirm:$false }
            },
            @{
                Description = 'Mettre de côté le dossier des téléchargements (renommé en .old-<date>)'
                Cible       = $distribution
                Impact      = 'L''historique affiché des mises à jour repart de zéro ; les mises à jour installées le restent. Les téléchargements seront refaits.'
                Arguments   = @($distribution)
                Skip        = $absent
                Script      = $renommer
            },
            @{
                Description = 'Mettre de côté le dossier des signatures (renommé en .old-<date>)'
                Cible       = $signatures
                Arguments   = @($signatures)
                Skip        = $absent
                Script      = $renommer
            },
            @{
                Description = 'Relancer les services'
                Cible       = 'Services wuauserv, BITS, cryptsvc, msiserver'
                Always      = $true
                Script      = { Start-TKMajRepairService -Confirm:$false }
            })
        Measure      = {
            $etats = [ordered]@{}
            foreach ($s in @(Get-TKMajRepairService)) { $etats["Service $($s.Name)"] = [string] $s.State }
            $etats
        }
        Compare      = { 'dossiers de travail de Windows Update remis à neuf, services relancés. Le résultat se vérifie en recherchant les mises à jour.' }
        Rollback     = 'rien n''est supprimé. En N2 : arrêter les quatre services, supprimer les nouveaux dossiers, redonner leur nom aux dossiers .old-<date>, relancer les services (détail dans docs/corrections.md).'
        NextStep     = 'lancer une recherche dans Paramètres > Windows Update. Si tout va bien après quelques jours, les dossiers .old-<date> peuvent être supprimés en N2 pour récupérer leur place.'
    }
}

function Invoke-TKWindowsUpdate {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKWindowsUpdatePlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKWindowsUpdate -DryRun:$DryRun -Force:$Force -Report $Report)
}
