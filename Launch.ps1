<#
.SYNOPSIS
    Launcher de TechKnife : menu des modules de diagnostic et de maintenance.
.DESCRIPTION
    Affiche une bannière encadrée (machine, système, utilisateur, domaine, droits,
    simulation, journaux, session) et un menu numéroté des modules par catégorie (niveau,
    marqueurs [ADMIN] / [MODIFIE] ; modules [ADMIN] grisés sans les droits).
    Touches : 0 lance le bilan rapide (tous les diagnostics N1 en lecture seule, un seul
    rapport), un numéro lance le module, S active ou coupe la simulation, ? affiche l'aide,
    Q quitte (export du journal d'intervention, nettoyage du repli éventuel).
    Après un module de diagnostic : récapitulatif sur une ligne, puis D (détail),
    R (ouvrir le rapport), C (corriger un point : simulation, confirmation, puis
    revérification) ou Entrée (retour au menu).
    Aucune couleur si la sortie est redirigée ou si la variable NO_COLOR est définie.

    Chaque module tourne dans un processus enfant (même exécutable PowerShell que le
    launcher, -NoProfile -ExecutionPolicy Bypass en portée processus, -File, et -DryRun
    si la simulation est active) : un module qui plante ne fait jamais tomber le launcher.

    Variables d'environnement transmises au module :
      TK_SESSION_ID  identifiant de la session (journaux et rapports communs) ;
      TK_ROOT        dossier de TechKnife ;
      TK_MODULE      nom du module (pour le journal d'intervention) ;
      TK_MODULE_ID   identifiant du module (nom du fichier sans extension) ;
      TK_DRY_RUN     1 si la simulation est active, sinon 0 ;
      TK_QUICKSCAN   1 pendant le bilan rapide (le module n'affiche que son récapitulatif) ;
      TK_LAUNCHER    1 : le launcher affiche lui-même le récapitulatif du module ;
      TK_ONLY_CHECK  identifiant de la seule vérification à refaire (après une correction).
.PARAMETER List
    Affiche la liste des modules disponibles puis quitte.
.PARAMETER Module
    Lance directement un module (nom de fichier sans extension ou nom affiché) puis quitte
    avec son code retour.
.PARAMETER QuickScan
    Lance le bilan rapide (sans menu) puis quitte.
.PARAMETER DryRun
    Démarre en mode simulation : aucun module ne modifie le système.
.PARAMETER Root
    Dossier de TechKnife contenant modules/ (par défaut : le dossier de ce script).
.EXAMPLE
    .\Launch.ps1
.EXAMPLE
    .\Launch.ps1 -Module Get-TKSystemInfo -DryRun
.EXAMPLE
    .\Launch.ps1 -QuickScan
#>
[CmdletBinding()]
param(
    [switch] $List,

    [string] $Module,

    [switch] $QuickScan,

    [switch] $DryRun,

    [string] $Root
)

Import-Module -Name (Join-Path (Join-Path $PSScriptRoot 'core') 'TechKnife.Core.psm1') -Force
$script:TKDossierLauncher = $PSScriptRoot

function Write-TKMenuLine {
    <#
    .SYNOPSIS
        Affiche une ligne du menu (sans couleur si NO_COLOR ou sortie redirigée).
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string] $Text = '',

        [string] $Color = 'Gray'
    )

    Write-TKCheckText -Text $Text -Color $Color
}

function Format-TKModuleLine {
    <#
    .SYNOPSIS
        Met en forme une ligne de module : niveau, nom et marqueurs.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        $Info
    )

    $ligne = '[' + $Info.Level + '] ' + $Info.Name
    if ($Info.RequiresAdmin) {
        $ligne += ' [ADMIN]'
    }
    if ($Info.ModifiesSystem) {
        $ligne += ' [MODIFIE]'
    }
    return $ligne
}

function Get-TKModuleCommand {
    <#
    .SYNOPSIS
        Construit la commande du processus enfant d'un module.
    .OUTPUTS
        Table de hachage : Executable, Arguments.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        $Info,

        [switch] $DryRun,

        [switch] $QuickScan,

        [switch] $NoReport
    )

    if ($Info.Type -eq 'Bash') {
        $arguments = @($Info.Path)
        if ($DryRun) {
            $arguments += '--dry-run'
        }
        if ($QuickScan -or $NoReport) {
            $arguments += @('--report', 'none')
        }
        return @{ Executable = 'bash'; Arguments = $arguments }
    }
    # Même moteur que le launcher : powershell.exe (5.1) ou pwsh (7), pris dans $PSHOME
    # (le processus hôte peut être l'ISE ou un autre hôte qui n'exécute pas -File).
    # -ExecutionPolicy Bypass ne vaut que pour ce processus enfant (rien n'est changé sur la machine).
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Info.Path)
    if ($DryRun) {
        $arguments += '-DryRun'
    }
    if ($QuickScan -or $NoReport) {
        # Bilan rapide : un seul rapport commun ; revérification d'un point : aucun rapport.
        $arguments += @('-Report', 'None')
    }
    $executable = Join-Path $PSHOME 'pwsh'
    if ($PSVersionTable.PSEdition -ne 'Core') {
        $executable = Join-Path $PSHOME 'powershell.exe'
    }
    elseif (Test-TKIsWindows) {
        $executable = Join-Path $PSHOME 'pwsh.exe'
    }
    return @{ Executable = $executable; Arguments = $arguments }
}

function Invoke-TKModule {
    <#
    .SYNOPSIS
        Lance un module dans un processus enfant et renvoie son code retour.
    .DESCRIPTION
        Refuse (code 2) un module [ADMIN] sans droits administrateur, sauf en simulation.
        Transmet TK_SESSION_ID, TK_ROOT, TK_MODULE et TK_DRY_RUN, puis les restaure.
        Une erreur au lancement donne le code 1 sans interrompre le launcher.
        -OnlyCheck ne refait qu'une vérification d'un diagnostic ; ses résultats sont écrits
        sous « <Id>-verification », sans remplacer ceux du diagnostic complet.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        $Info,

        [Parameter(Mandatory = $true)]
        $Environnement,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [switch] $DryRun,

        [switch] $QuickScan,

        [string] $OnlyCheck = ''
    )

    if ($Info.RequiresAdmin -and -not $DryRun -and -not (Test-TKAdmin)) {
        Write-TKLog -Level Warning -Message ("« $($Info.Name) » nécessite les droits administrateur : relancez TechKnife " +
            'en tant qu''administrateur, ou activez la simulation (S).')
        return 2
    }

    $identifiant = [string] $Info.Id
    if ($OnlyCheck) {
        $identifiant += '-verification'
    }
    $commande = Get-TKModuleCommand -Info $Info -DryRun:$DryRun -QuickScan:$QuickScan -NoReport:([bool] $OnlyCheck)
    $variables = @{
        TK_SESSION_ID = $Environnement.SessionId
        TK_ROOT       = $Root
        TK_MODULE     = $Info.Name
        TK_MODULE_ID  = $identifiant
        TK_DRY_RUN    = '0'
        TK_QUICKSCAN  = '0'
        TK_LAUNCHER   = '1'
        TK_ONLY_CHECK = $OnlyCheck
    }
    if ($DryRun) {
        $variables.TK_DRY_RUN = '1'
    }
    if ($QuickScan) {
        $variables.TK_QUICKSCAN = '1'
    }
    # Résultats d'un lancement précédent dans la même session : remplacés par ce lancement.
    $base = Join-Path $Environnement.LogDir ('resultats-' + ($identifiant -replace '[^A-Za-z0-9-]', '-') + '-' + $Environnement.SessionId)
    foreach ($extension in '.json', '.tsv', '.rapport') {
        if (Test-Path -LiteralPath ($base + $extension) -PathType Leaf) {
            Remove-Item -LiteralPath ($base + $extension) -Force -ErrorAction SilentlyContinue
        }
    }
    $sauvegarde = @{}
    foreach ($nom in $variables.Keys) {
        $sauvegarde[$nom] = [System.Environment]::GetEnvironmentVariable($nom)
        [System.Environment]::SetEnvironmentVariable($nom, $variables[$nom])
    }

    $mode = ''
    if ($DryRun) {
        $mode = ' (simulation)'
    }
    Write-TKLog -Level Info -Message "Lancement du module « $($Info.Name) »$mode."
    $code = 1
    try {
        # Arguments entre guillemets : les chemins peuvent contenir des espaces.
        $arguments = @($commande.Arguments | ForEach-Object { '"' + $_ + '"' })
        $processus = Start-Process -FilePath $commande.Executable -ArgumentList $arguments -NoNewWindow -PassThru -ErrorAction Stop
        # Lecture du handle : nécessaire en 5.1 pour obtenir ExitCode sans -Wait.
        $null = $processus.Handle
        $processus.WaitForExit()
        $code = $processus.ExitCode
    }
    catch {
        Write-TKLog -Level Error -Message "Impossible de lancer « $($Info.Name) » : $($_.Exception.Message)"
    }
    finally {
        foreach ($nom in $sauvegarde.Keys) {
            [System.Environment]::SetEnvironmentVariable($nom, $sauvegarde[$nom])
        }
    }

    $niveau = 'Error'
    if ($code -eq 0) {
        $niveau = 'Success'
    }
    elseif ($code -eq 2) {
        $niveau = 'Warning'
    }
    Write-TKLog -Level $niveau -Message "Module « $($Info.Name) » terminé : code retour $code."
    return [int] $code
}

function Get-TKLauncherHost {
    <#
    .SYNOPSIS
        Informations de la machine, lues une seule fois par session (requêtes CIM).
    #>
    [CmdletBinding()]
    param()

    if (-not $script:TKHote) {
        $script:TKHote = Get-TKHostInfo
    }
    return $script:TKHote
}

function Show-TKBanner {
    <#
    .SYNOPSIS
        Affiche la bannière encadrée : machine, système, utilisateur, domaine, droits,
        simulation, journaux et session.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Environnement,

        [bool] $Simulation
    )

    Write-TKLines -Lines (Format-TKBanner -HostInfo (Get-TKLauncherHost) -Environnement $Environnement -Simulation $Simulation -Admin (Test-TKAdmin))
    Write-TKMenuLine -Text ''
}

function Show-TKHelp {
    <#
    .SYNOPSIS
        Affiche l'aide du menu.
    #>
    [CmdletBinding()]
    param()

    Write-TKMenuLine -Text 'Aide' -Color Cyan
    Write-TKMenuLine -Text '  0      : bilan rapide, tous les diagnostics N1 en lecture seule, un seul rapport.'
    Write-TKMenuLine -Text '           Sur un Windows Server, la santé du serveur (N2) s''ajoute.'
    Write-TKMenuLine -Text '  Numéro : lance le module correspondant dans un processus séparé.'
    Write-TKMenuLine -Text '  Après un diagnostic : D = détail (pourquoi, que faire), R = ouvrir le rapport,'
    Write-TKMenuLine -Text '           C = corriger un point (simulation, puis confirmation, puis revérification).'
    Write-TKMenuLine -Text '  Résultats : [ OK ] correct, [ ! ] à surveiller, [ X ] critique, [ i ] information,'
    Write-TKMenuLine -Text '              [ ? ] non vérifié (droits ou élément absent, la raison est indiquée).'
    Write-TKMenuLine -Text '  S      : active ou coupe la simulation (rien n''est modifié, tout est journalisé).'
    Write-TKMenuLine -Text '  ?      : affiche cette aide.'
    Write-TKMenuLine -Text '  Q      : quitte et propose d''exporter le journal d''intervention pour le client.'
    Write-TKMenuLine -Text '  [N1]/[N2] : niveau du module. [ADMIN] : droits administrateur requis.'
    Write-TKMenuLine -Text '  [MODIFIE] : le module peut modifier le système (après confirmation).'
    Write-TKMenuLine -Text '  N''utilisez la vérification des ports et la découverte réseau que sur des réseaux'
    Write-TKMenuLine -Text '  dont vous êtes responsable ou avec une autorisation écrite.'
    Write-TKMenuLine -Text ''
}

function Show-TKModuleList {
    <#
    .SYNOPSIS
        Affiche la liste numérotée des modules, groupée par catégorie.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Modules
    )

    if (-not $Modules -or $Modules.Count -eq 0) {
        Write-TKMenuLine -Text '  Aucun module disponible pour cette plateforme.' -Color Yellow
        return
    }
    Write-TKLines -Lines (Format-TKMenu -Modules $Modules -Admin (Test-TKAdmin))
}

function Show-TKResultsMenu {
    <#
    .SYNOPSIS
        Récapitulatif d'un résultat (une ligne), puis D (détail), R (rapport), C (corriger) ou Entrée.
    .DESCRIPTION
        C n'est proposé que si un point non OK a un module de correction sur cette machine.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Results,

        [switch] $Interactive,

        [AllowEmptyCollection()]
        [object[]] $Modules = @(),

        $Environnement,

        [string] $Root = '',

        [switch] $DryRun
    )

    $checks = @($Results.Checks)
    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text ('  Bilan : ' + (Format-TKCheckSummary -Checks $checks)) -Color Cyan
    $rapports = @($Results.Reports | Where-Object { $_ })
    if ($rapports.Count -gt 0) {
        Write-TKMenuLine -Text ('  Rapport : ' + $rapports[0])
    }
    if (-not $Interactive) {
        return
    }
    while ($true) {
        $corrigibles = @(Select-TKCorrectableCheck -Checks $checks -Modules $Modules)
        $question = 'Voir le détail (D) · Ouvrir le rapport (R) · Retour (Entrée)'
        if ($corrigibles.Count -gt 0) {
            $question = 'Voir le détail (D) · Ouvrir le rapport (R) · Corriger (C) · Retour (Entrée)'
        }
        $choix = ([string] (Read-TKHost -Prompt $question)).Trim()
        if (-not $choix) {
            return
        }
        if ($choix -eq 'D' -or $choix -eq 'd') {
            Show-TKCheckResults -Checks $checks -Detail -NoSummary
        }
        elseif ($choix -eq 'R' -or $choix -eq 'r') {
            if ($rapports.Count -gt 0) {
                Open-TKPath -Path $rapports[0]
            }
            else {
                Write-TKMenuLine -Text '  Aucun rapport pour ce module.' -Color Yellow
            }
        }
        elseif ($choix -eq 'C' -or $choix -eq 'c') {
            if ($corrigibles.Count -gt 0) {
                $checks = @(Invoke-TKCorrection -Checks $checks -Modules $Modules -Environnement $Environnement -Root $Root -DryRun:$DryRun)
            }
            else {
                Write-TKMenuLine -Text '  Aucune correction disponible pour ces points.' -Color Yellow
            }
        }
    }
}

function Invoke-TKCorrection {
    <#
    .SYNOPSIS
        Corrige un point : simulation, application confirmée, puis revérification.
    .DESCRIPTION
        1. Liste les points non OK qui ont une correction ; le technicien en choisit un.
        2. Lance le module de correction en simulation : il décrit ses étapes, rien ne change.
        3. Le relance pour de vrai : le module demande lui-même la confirmation avant d'agir.
           Jamais si la simulation est active dans le launcher, si les droits manquent ou si
           la simulation a échoué. Le launcher ne transmet jamais -Force.
        4. Propose de refaire la seule vérification concernée et montre avant / après.
        L'état avant et l'état après sont inscrits au journal d'intervention.
    .OUTPUTS
        Les vérifications, à jour pour le point revérifié.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Checks,

        [Parameter(Mandatory = $true)]
        [object[]] $Modules,

        [Parameter(Mandatory = $true)]
        $Environnement,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [switch] $DryRun
    )

    $corrigibles = @(Select-TKCorrectableCheck -Checks $Checks -Modules $Modules)
    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text '  Corrections disponibles' -Color Cyan
    for ($i = 0; $i -lt $corrigibles.Count; $i++) {
        Write-TKMenuLine -Text ('{0,5}. ' -f ($i + 1) + (Format-TKCheckLine -Check $corrigibles[$i].Check))
        Write-TKMenuLine -Text ('              Correction : ' + (Format-TKModuleLine -Info $corrigibles[$i].Module)) -Color Yellow
    }
    $choix = ([string] (Read-TKHost -Prompt 'Numéro du point à corriger (Entrée = aucun)')).Trim()
    if ($choix -notmatch '^[0-9]{1,6}$' -or [int] $choix -lt 1 -or [int] $choix -gt $corrigibles.Count) {
        return $Checks
    }
    $point = $corrigibles[[int] $choix - 1].Check
    $correction = $corrigibles[[int] $choix - 1].Module

    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text '  Étape 1 sur 3 : simulation (rien n''est modifié)' -Color Cyan
    $code = Invoke-TKModule -Info $correction -Environnement $Environnement -Root $Root -DryRun
    if ($code -ne 0) {
        Write-TKMenuLine -Text '  La correction ne peut pas s''appliquer ici (voir le message ci-dessus). Rien n''a été modifié.' -Color Yellow
        return $Checks
    }
    if ($DryRun) {
        Write-TKMenuLine -Text '  Simulation active : correction non appliquée. Touche S du menu pour couper la simulation.' -Color Yellow
        return $Checks
    }
    if ($correction.RequiresAdmin -and -not (Test-TKAdmin)) {
        Write-TKMenuLine -Text '  Pour appliquer cette correction, relancez TechKnife en tant qu''administrateur.' -Color Yellow
        return $Checks
    }

    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text '  Étape 2 sur 3 : application (le module demande votre confirmation avant d''agir)' -Color Cyan
    Write-TKIntervention -Action ('État avant correction : ' + $point.Name) -Cible $point.Id -Type Consultation `
        -Resultat ($point.Status + ' - ' + $point.Finding) -Module $correction.Name
    $code = Invoke-TKModule -Info $correction -Environnement $Environnement -Root $Root
    if ($code -eq 2) {
        Write-TKMenuLine -Text '  Correction non appliquée.' -Color Yellow
        return $Checks
    }

    $origine = @($Modules | Where-Object { $_.Name -eq $point.Module -or $_.Id -eq $point.Module }) | Select-Object -First 1
    if (-not $origine) {
        return $Checks
    }
    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text '  Étape 3 sur 3 : revérification' -Color Cyan
    if (-not (Confirm-TKAction -Message "Refaire la vérification « $($point.Name) » ?")) {
        return $Checks
    }
    $null = Invoke-TKModule -Info $origine -Environnement $Environnement -Root $Root -OnlyCheck $point.Id
    $resultats = Get-TKModuleResults -ModuleId ([string] $origine.Id + '-verification') -SessionId $Environnement.SessionId -LogDir $Environnement.LogDir
    $nouveau = $null
    if ($resultats) {
        $nouveau = @($resultats.Checks | Where-Object { $_.Id -eq $point.Id }) | Select-Object -First 1
    }
    if (-not $nouveau) {
        Write-TKMenuLine -Text '  La revérification n''a pas donné de résultat : relancez le diagnostic.' -Color Yellow
        return $Checks
    }
    $nouveau.Module = $point.Module
    Write-TKIntervention -Action ('État après correction : ' + $point.Name) -Cible $point.Id -Type Consultation `
        -Resultat ($nouveau.Status + ' - ' + $nouveau.Finding) -Module $correction.Name
    Write-TKMenuLine -Text ('  Avant : ' + (Format-TKCheckLine -Check $point))
    Write-TKMenuLine -Text ('  Après : ' + (Format-TKCheckLine -Check $nouveau)) -Color Cyan
    return @($Checks | ForEach-Object {
            if ($_.Id -eq $point.Id -and $_.Module -eq $point.Module) { $nouveau } else { $_ }
        })
}

function Invoke-TKReverification {
    <#
    .SYNOPSIS
        Après une correction lancée seule (hors touche C) : propose de refaire les
        vérifications qu'elle traite, et affiche leur état après correction.
    .DESCRIPTION
        Les vérifications liées viennent de core/liens-corrections.tsv (Get-TKRemediationLink),
        limitées aux diagnostics présents sur cette machine. Chaque diagnostic est relancé une
        fois, avec la liste de ses vérifications dans TK_ONLY_CHECK. L'état après correction
        de chaque point est inscrit au journal d'intervention.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Correction,

        [Parameter(Mandatory = $true)]
        [object[]] $Modules,

        [Parameter(Mandatory = $true)]
        $Environnement,

        [Parameter(Mandatory = $true)]
        [string] $Root
    )

    $liens = @(Get-TKRemediationLink -Root $Root -Correction ([string] $Correction.Id) |
            Where-Object { $module = $_.Module; @($Modules | Where-Object { $_.Id -eq $module }).Count -gt 0 })
    if ($liens.Count -eq 0) {
        return
    }
    $noms = ($liens | ForEach-Object { $_.Name } | Select-Object -Unique) -join ', '
    Write-TKMenuLine -Text ''
    if (-not (Confirm-TKAction -Message "Revérifier les points que traite « $($Correction.Name) » ($noms) ?")) {
        return
    }
    foreach ($groupe in @($liens | Group-Object -Property Module)) {
        $diagnostic = @($Modules | Where-Object { $_.Id -eq $groupe.Name })[0]
        $ids = @($groupe.Group | ForEach-Object { $_.CheckId })
        $null = Invoke-TKModule -Info $diagnostic -Environnement $Environnement -Root $Root -OnlyCheck ($ids -join ',')
        $resultats = Get-TKModuleResults -ModuleId ([string] $diagnostic.Id + '-verification') -SessionId $Environnement.SessionId -LogDir $Environnement.LogDir
        if (-not $resultats) {
            Write-TKMenuLine -Text "  « $($diagnostic.Name) » n'a pas donné de résultat : relancez le diagnostic." -Color Yellow
            continue
        }
        foreach ($point in @($resultats.Checks | Where-Object { $ids -contains $_.Id })) {
            Write-TKIntervention -Action ('État après correction : ' + $point.Name) -Cible $point.Id -Type Consultation `
                -Resultat ($point.Status + ' - ' + $point.Finding) -Module $Correction.Name
            Write-TKMenuLine -Text ('  Après : ' + (Format-TKCheckLine -Check $point)) -Color Cyan
        }
    }
}

function Show-TKModuleOutcome {
    <#
    .SYNOPSIS
        Après un module : relit ses vérifications et affiche le récapitulatif (et D/R en interactif).
        Ne fait rien pour un module qui ne produit pas de vérifications.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Info,

        [Parameter(Mandatory = $true)]
        $Environnement,

        [switch] $Interactive
    )

    $resultats = Get-TKModuleResults -ModuleId $Info.Id -SessionId $Environnement.SessionId -LogDir $Environnement.LogDir
    if (-not $resultats) {
        return
    }
    Show-TKResultsMenu -Results $resultats -Interactive:$Interactive
}

function Invoke-TKQuickScan {
    <#
    .SYNOPSIS
        Bilan rapide : enchaîne les diagnostics N1 en lecture seule et produit un seul rapport.
    .DESCRIPTION
        Chaque module tourne dans son processus enfant, sans rapport individuel et sans
        détail à l'écran (TK_QUICKSCAN=1). Les vérifications sont ensuite réunies dans un
        rapport « Bilan rapide » (résumé pour le dirigeant, points critiques, points à
        surveiller, détail), puis un tableau de synthèse s'affiche. Renvoie 0.
        Sur un Windows Server, les diagnostics « QuickScan: Server » s'ajoutent.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Modules = @(),

        [Parameter(Mandatory = $true)]
        $Environnement,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [switch] $DryRun,

        [switch] $Interactive
    )

    $serveur = [bool] (Get-TKLauncherHost).IsServer
    $eligibles = @($Modules | Where-Object { Test-TKQuickScanModule -Info $_ -Server:$serveur })
    if ($eligibles.Count -eq 0) {
        Write-TKLog -Level Warning -Message 'Bilan rapide : aucun module de diagnostic N1 disponible sur cette machine.'
        return 0
    }
    Write-TKMenuLine -Text ''
    Write-TKMenuLine -Text ('  Bilan rapide : ' + $eligibles.Count + ' diagnostic(s), en lecture seule') -Color Cyan
    $resultats = New-Object -TypeName System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $eligibles.Count; $i++) {
        $info = $eligibles[$i]
        Write-Progress -Activity 'Bilan rapide' -Status $info.Name -PercentComplete ([int] (100 * $i / $eligibles.Count))
        Write-TKMenuLine -Text ('  [' + ($i + 1) + '/' + $eligibles.Count + '] ' + $info.Name) -Color Gray
        $code = Invoke-TKModule -Info $info -Environnement $Environnement -Root $Root -DryRun:$DryRun -QuickScan
        $r = Get-TKModuleResults -ModuleId $info.Id -SessionId $Environnement.SessionId -LogDir $Environnement.LogDir
        if ($r) {
            if (-not $r.Title -or $r.Title -eq $info.Id) {
                $r.Title = $info.Name
            }
            $resultats.Add($r)
        }
        else {
            $resultats.Add([pscustomobject]@{
                    Title  = $info.Name
                    Checks = @(New-TKCheck -Id ($info.Id + '-module') -Category $info.Category -Name $info.Name -Status NonVerifie `
                            -Finding "Le module « $($info.Name) » n'a pas produit de résultat (code retour $code)." `
                            -Advice 'Relancer ce module seul depuis le menu pour voir le message.', 'Consulter le journal technique (dossier logs).')
                })
        }
    }
    Write-Progress -Activity 'Bilan rapide' -Completed

    $tous = @($resultats | ForEach-Object { @($_.Checks) })
    $rapports = @(New-TKReport -Title 'Bilan rapide' -Checks $tous -Format Html | ForEach-Object { $_.FullName })
    $null = Save-TKCheckResults -Checks $tous -ModuleId 'bilan-rapide' -Title 'Bilan rapide' -SessionId $Environnement.SessionId `
        -LogDir $Environnement.LogDir -ReportPaths $rapports
    Write-TKMenuLine -Text ''
    foreach ($ligne in (Format-TKQuickScanTable -Results $resultats.ToArray())) {
        Write-TKMenuLine -Text ('  ' + $ligne)
    }
    Show-TKResultsMenu -Results ([pscustomobject]@{ Checks = $tous; Reports = $rapports }) -Interactive:$Interactive `
        -Modules $Modules -Environnement $Environnement -Root $Root -DryRun:$DryRun
    return 0
}

function Invoke-TKMenu {
    <#
    .SYNOPSIS
        Boucle du menu interactif. Renvoie 0 en quittant.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        $Environnement,

        [AllowEmptyCollection()]
        [object[]] $Modules,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [switch] $DryRun
    )

    $simulation = [bool] $DryRun
    while ($true) {
        Show-TKBanner -Environnement $Environnement -Simulation $simulation
        Show-TKModuleList -Modules $Modules
        $choix = ([string] (Read-TKHost -Prompt 'Choix (0 = bilan rapide, numéro, S = simulation, ? = aide, Q = quitter)')).Trim()

        if ($choix -eq '0') {
            $null = Invoke-TKQuickScan -Modules $Modules -Environnement $Environnement -Root $Root -DryRun:$simulation -Interactive
        }
        elseif ($choix -match '^[0-9]{1,6}$') {
            $index = [int] $choix - 1
            if ($index -ge 0 -and $index -lt $Modules.Count) {
                $code = Invoke-TKModule -Info $Modules[$index] -Environnement $Environnement -Root $Root -DryRun:$simulation
                if ($Modules[$index].ModifiesSystem -and -not $simulation -and $code -ne 2) {
                    Invoke-TKReverification -Correction $Modules[$index] -Modules $Modules -Environnement $Environnement -Root $Root
                }
                $resultats = Get-TKModuleResults -ModuleId $Modules[$index].Id -SessionId $Environnement.SessionId -LogDir $Environnement.LogDir
                if ($resultats) {
                    Show-TKResultsMenu -Results $resultats -Interactive -Modules $Modules -Environnement $Environnement -Root $Root -DryRun:$simulation
                }
                else {
                    $null = Read-TKHost -Prompt 'Entrée pour revenir au menu'
                }
            }
            else {
                Write-TKLog -Level Warning -Message "Numéro inconnu : $choix"
            }
        }
        elseif ($choix -eq 'S' -or $choix -eq 's') {
            $simulation = -not $simulation
            $etat = 'coupée'
            if ($simulation) {
                $etat = 'activée'
            }
            Write-TKLog -Level Info -Message "Simulation $etat."
        }
        elseif ($choix -eq '?') {
            Show-TKHelp
        }
        elseif ($choix -eq 'Q' -or $choix -eq 'q') {
            $journal = Join-Path $Environnement.LogDir ('intervention-' + $Environnement.SessionId + '.jsonl')
            if (Test-Path -LiteralPath $journal) {
                if (Confirm-TKAction -Message 'Exporter le journal d''intervention pour le client ?') {
                    foreach ($format in @('Html', 'Txt')) {
                        $fichier = Export-TKIntervention -SessionId $Environnement.SessionId -Format $format
                        if ($fichier) {
                            Write-TKLog -Level Success -Message "Journal d'intervention exporté : $($fichier.FullName)"
                        }
                    }
                }
            }
            Write-TKLog -Level Info -NoConsole -Message 'Fin de session TechKnife.'
            # Repli dans le dossier temporaire seulement : ouverture puis suppression proposées.
            $null = Invoke-TKFallbackCleanup -Environnement $Environnement
            return 0
        }
        elseif ($choix) {
            Write-TKLog -Level Warning -Message "Choix inconnu : $choix (? pour l'aide)"
        }
    }
}

function Invoke-TKLauncher {
    <#
    .SYNOPSIS
        Point d'entrée du launcher. Renvoie le code retour du processus.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $List,

        [string] $Module,

        [switch] $QuickScan,

        [switch] $DryRun,

        [string] $Root
    )

    if (-not $Root) {
        $Root = $script:TKDossierLauncher
    }
    try {
        $environnement = Initialize-TKEnvironment -Root $Root
    }
    catch {
        Write-TKConsole -Level Error -Message $_.Exception.Message
        return 1
    }
    $plateforme = 'Linux'
    if (Test-TKIsWindows) {
        $plateforme = 'Windows'
    }
    $modules = @(Get-TKModules -Root $Root -Platform $plateforme)

    if ($List) {
        if ($modules.Count -eq 0) {
            Write-TKMenuLine -Text 'Aucun module disponible pour cette plateforme.'
        }
        foreach ($info in $modules) {
            Write-TKMenuLine -Text ($info.Category + ' : ' + (Format-TKModuleLine -Info $info) + ' (' + $info.Id + ')')
        }
        return 0
    }

    if ($Module) {
        $cible = @($modules | Where-Object { $_.Id -eq $Module -or $_.Name -eq $Module })
        if ($cible.Count -eq 0) {
            Write-TKLog -Level Error -Message "Module introuvable : $Module (voir -List)."
            return 1
        }
        $code = Invoke-TKModule -Info $cible[0] -Environnement $environnement -Root $Root -DryRun:$DryRun
        # Correction appliquée (même en partie ou avec une erreur) : revérification proposée.
        if ($cible[0].ModifiesSystem -and -not $DryRun -and $code -ne 2) {
            Invoke-TKReverification -Correction $cible[0] -Modules $modules -Environnement $environnement -Root $Root
        }
        Show-TKModuleOutcome -Info $cible[0] -Environnement $environnement
        return $code
    }

    if ($QuickScan) {
        return (Invoke-TKQuickScan -Modules $modules -Environnement $environnement -Root $Root -DryRun:$DryRun)
    }

    if (-not (Test-TKInteractive)) {
        Write-TKLog -Level Error -Message 'Session non interactive : utilisez -List ou -Module <nom>.'
        return 2
    }
    return (Invoke-TKMenu -Environnement $environnement -Modules $modules -Root $Root -DryRun:$DryRun)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKLauncher -List:$List -Module $Module -QuickScan:$QuickScan -DryRun:$DryRun -Root $Root)
}
