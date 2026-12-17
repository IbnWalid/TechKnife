# .TOOLKIT
# Name: Vérifier l'intégrité de Windows
# Category: Correction
# Level: N2
# Platform: Windows
# RequiresAdmin: true
# ModifiesSystem: true
# Description: DISM puis SFC : contrôle et répare les fichiers de Windows. Long.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Contrôle et répare les fichiers système de Windows (DISM puis SFC).
.DESCRIPTION
    Dans l'ordre : DISM /CheckHealth (rapide), DISM /ScanHealth (contrôle complet),
    DISM /RestoreHealth (réparation, avec une confirmation à part et seulement si le contrôle
    trouve un défaut), puis sfc /scannow. Les documents de l'utilisateur ne sont pas concernés.
    Durée totale : de 15 minutes à plus d'une heure. Ne pas éteindre le poste pendant ce temps.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER IncludeRestoreHealth
    Avec -Force : accepte aussi la réparation DISM (sinon elle est ignorée, faute de confirmation).
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Repair-TKSystemFiles.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [switch] $IncludeRestoreHealth,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# Résultats retenus d'une étape à l'autre.
$script:TKIntMagasin = 'non contrôlé'
$script:TKIntFichiers = 'non contrôlés'

function Get-TKIntPercent {
    <# .SYNOPSIS Pourcentage lu dans une ligne de DISM ou de SFC, ou $null. #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string] $Line = ''
    )
    if ($Line -match '(\d{1,3})(?:[.,]\d+)?\s?%') {
        $valeur = [int] $Matches[1]
        if ($valeur -le 100) {
            return $valeur
        }
    }
    return $null
}

function Invoke-TKIntCommand {
    <# .SYNOPSIS Lance DISM ou SFC en affichant sa progression. #>
    [CmdletBinding()]
    param(
        # Liste fermée : ce lanceur ne sert qu'aux deux outils de Windows prévus (revue de sécurité).
        [Parameter(Mandatory = $true)]
        [ValidateSet('dism.exe', 'sfc.exe')]
        [string] $FilePath,

        [Parameter(Mandatory = $true)]
        [string[]] $ArgumentList,

        [Parameter(Mandatory = $true)]
        [string] $Activity,

        [switch] $Unicode
    )
    $script:TKIntActivite = $Activity
    $suivre = {
        param($Ligne)
        $p = Get-TKIntPercent -Line $Ligne
        if ($null -ne $p) {
            Write-Progress -Activity $script:TKIntActivite -Status "$p %" -PercentComplete $p
        }
    }
    try {
        return (Invoke-TKNativeCommand -FilePath $FilePath -ArgumentList $ArgumentList -OnLine $suivre -Unicode:$Unicode)
    }
    finally {
        Write-Progress -Activity $Activity -Completed
    }
}

function Resolve-TKDismResult {
    <#
    .SYNOPSIS
        Interprète une commande DISM (sortie en anglais, demandée par /English) : State, Text.
        State : sain, réparable, irréparable, réparé ou erreur.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $ExitCode,

        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    $texte = $Lines -join "`n"
    $redemarrage = ''
    if ($ExitCode -eq 3010) { $redemarrage = ' ; un redémarrage est nécessaire pour terminer' }
    if ($ExitCode -eq 0 -or $ExitCode -eq 3010) {
        if ($texte -match 'cannot be repaired') {
            return [pscustomobject]@{ State = 'irréparable'; Text = 'magasin de composants abîmé et non réparable : réinstallation sur place à prévoir (N2)' }
        }
        if ($texte -match 'is repairable') {
            return [pscustomobject]@{ State = 'réparable'; Text = 'magasin de composants abîmé, mais réparable' }
        }
        if ($texte -match 'restore operation completed successfully') {
            return [pscustomobject]@{ State = 'réparé'; Text = "magasin de composants réparé$redemarrage" }
        }
        if ($texte -match 'No component store corruption') {
            return [pscustomobject]@{ State = 'sain'; Text = 'aucun défaut dans le magasin de composants' }
        }
        return [pscustomobject]@{ State = 'sain'; Text = "opération terminée sans erreur$redemarrage" }
    }
    $code = '0x{0:X8}' -f $ExitCode
    $raison = switch ($code) {
        '0x800F081F' { 'fichiers de réparation introuvables : il faut une image de Windows de la même version (N2)' }
        '0x800F0906' { 'téléchargement des fichiers de réparation impossible : vérifier l''accès à Internet' }
        '0x800F0907' { 'téléchargement interdit par une stratégie de l''entreprise : voir avec le N2' }
        '0x000002E4' { 'droits administrateur nécessaires' }
        '0x800F0806' { 'une opération est en attente : redémarrer le poste puis recommencer' }
        default { 'détail dans C:\Windows\Logs\DISM\dism.log' }
    }
    return [pscustomobject]@{ State = 'erreur'; Text = "DISM a renvoyé le code $code ($raison)" }
}

function Resolve-TKSfcResult {
    <#
    .SYNOPSIS
        Interprète la sortie de sfc /scannow (français ou anglais) : State, Text.
        State : sain, réparé, non réparé ou erreur.
    .DESCRIPTION
        « . » remplace les lettres accentuées et les apostrophes : leur affichage dépend de
        l'encodage de la console.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $ExitCode,

        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    $texte = $Lines -join ' '
    if ($texte -match 'unable to fix|pas (pu|r.ussi . )\s*(en )?r.parer') {
        return [pscustomobject]@{ State = 'non réparé'; Text = 'fichiers abîmés, certains non réparés : lancer la réparation DISM puis recommencer (détail dans C:\Windows\Logs\CBS\CBS.log)' }
    }
    if ($texte -match 'repair pending|r.paration.*en attente|en attente.*red.marr') {
        return [pscustomobject]@{ State = 'erreur'; Text = 'une réparation est en attente : redémarrer le poste puis recommencer' }
    }
    if ($texte -match 'could not (perform|start)|pas pu (effectuer|d.marrer)') {
        return [pscustomobject]@{ State = 'erreur'; Text = 'SFC n''a pas pu faire son contrôle : redémarrer le poste puis recommencer' }
    }
    if ($texte -match 'successfully repaired|les a r.par') {
        return [pscustomobject]@{ State = 'réparé'; Text = 'fichiers abîmés trouvés et réparés ; un redémarrage est conseillé' }
    }
    if ($texte -match 'did not find any integrity|aucune violation') {
        return [pscustomobject]@{ State = 'sain'; Text = 'aucun fichier système abîmé' }
    }
    if ($ExitCode -eq 0) {
        return [pscustomobject]@{ State = 'erreur'; Text = 'résultat de SFC non reconnu : lire C:\Windows\Logs\CBS\CBS.log' }
    }
    return [pscustomobject]@{ State = 'erreur'; Text = "SFC a renvoyé le code $ExitCode : lire C:\Windows\Logs\CBS\CBS.log" }
}

function Invoke-TKIntDism {
    <# .SYNOPSIS Lance une étape DISM, retient l'état du magasin ; erreur si DISM échoue. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('CheckHealth', 'ScanHealth', 'RestoreHealth')]
        [string] $Operation
    )
    $r = Invoke-TKIntCommand -FilePath 'dism.exe' -ArgumentList @('/English', '/Online', '/Cleanup-Image', "/$Operation") -Activity "DISM $Operation"
    $bilan = Resolve-TKDismResult -ExitCode $r.ExitCode -Lines $r.Lines
    if ($bilan.State -eq 'erreur') {
        throw $bilan.Text
    }
    $script:TKIntMagasin = $bilan.State
    [pscustomobject]@{ Resume = $bilan.Text }
}

function Invoke-TKIntSfc {
    <# .SYNOPSIS Lance sfc /scannow ; erreur si des fichiers restent abîmés. #>
    [CmdletBinding()]
    param()
    $r = Invoke-TKIntCommand -FilePath 'sfc.exe' -ArgumentList @('/scannow') -Activity 'SFC' -Unicode
    $bilan = Resolve-TKSfcResult -ExitCode $r.ExitCode -Lines $r.Lines
    $script:TKIntFichiers = $bilan.State
    if (@('non réparé', 'erreur') -contains $bilan.State) {
        throw $bilan.Text
    }
    [pscustomobject]@{ Resume = $bilan.Text }
}

function Get-TKSystemFilesPlan {
    <# .SYNOPSIS Plan de la correction : trois étapes DISM, puis SFC. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()
    return @{
        Title        = 'Vérifier l''intégrité de Windows'
        RequireAdmin = $true
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
        }
        Steps        = @(
            @{
                Description = 'Contrôle rapide du magasin de composants (DISM /CheckHealth)'
                Cible       = 'Magasin de composants de Windows'
                Impact      = 'Lecture seule. Moins d''une minute.'
                Script      = { Invoke-TKIntDism -Operation CheckHealth }
            },
            @{
                Description = 'Contrôle complet du magasin de composants (DISM /ScanHealth)'
                Cible       = 'Magasin de composants de Windows'
                Impact      = 'Lecture seule. De 5 à 15 minutes ; la progression peut rester bloquée à 20 ou 40 %, c''est normal.'
                Script      = { Invoke-TKIntDism -Operation ScanHealth }
            },
            @{
                Id              = 'RestoreHealth'
                Description     = 'Réparer le magasin de composants (DISM /RestoreHealth)'
                Cible           = 'Magasin de composants de Windows'
                Impact          = 'De 10 à 30 minutes, poste ralenti, accès à Internet nécessaire. Ne pas éteindre le poste.'
                SeparateConfirm = 'Le contrôle a trouvé un défaut. Lancer la réparation (10 à 30 minutes, Internet nécessaire) ?'
                Skip            = {
                    if ($script:TKIntMagasin -eq 'sain') { 'inutile, aucun défaut trouvé' }
                    elseif ($script:TKIntMagasin -eq 'irréparable') { 'magasin non réparable : réinstallation sur place à prévoir (N2)' }
                }
                OnError         = 'Continue'
                Script          = { Invoke-TKIntDism -Operation RestoreHealth }
            },
            @{
                Description = 'Vérifier et réparer les fichiers système (sfc /scannow)'
                Cible       = 'Fichiers protégés de Windows'
                Impact      = 'De 10 à 20 minutes, poste ralenti. Les fichiers système abîmés sont remplacés par une copie saine.'
                Script      = { Invoke-TKIntSfc }
            })
        Measure      = {
            [ordered]@{ 'Magasin de composants' = $script:TKIntMagasin; 'Fichiers système' = $script:TKIntFichiers }
        }
        Compare      = { "magasin de composants : $($script:TKIntMagasin) ; fichiers système : $($script:TKIntFichiers)." }
        Rollback     = 'pas de retour en arrière : seuls des fichiers de Windows abîmés sont remplacés par leur version d''origine. Les documents et logiciels ne sont pas touchés.'
        NextStep     = 'si des fichiers ont été réparés, redémarrer le poste (TechKnife ne le fait pas).'
    }
}

function Invoke-TKSystemFiles {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Nom dérivé de celui du module.')]
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [switch] $IncludeRestoreHealth,

        [string] $Report = 'Html'
    )
    $accepter = @()
    if ($IncludeRestoreHealth) { $accepter = @('RestoreHealth') }
    return (Invoke-TKRemediation -Plan (Get-TKSystemFilesPlan) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Accept $accepter -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKSystemFiles -DryRun:$DryRun -Force:$Force -IncludeRestoreHealth:$IncludeRestoreHealth -Report $Report)
}
