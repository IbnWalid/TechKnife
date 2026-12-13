<#
.SYNOPSIS
    Launcher de TechKnife : menu des modules de diagnostic et de maintenance.
.DESCRIPTION
    Affiche la version, le statut administrateur, le dossier des journaux et un menu
    numéroté des modules (par catégorie, avec niveau et marqueurs [ADMIN] / [MODIFIE]).
    Touches : un numéro lance le module, S active ou coupe la simulation, ? affiche
    l'aide, Q quitte (avec proposition d'export du journal d'intervention).

    Chaque module tourne dans un processus enfant (même exécutable PowerShell que le
    launcher, -NoProfile -ExecutionPolicy Bypass en portée processus, -File, et -DryRun
    si la simulation est active) : un module qui plante ne fait jamais tomber le launcher.

    Variables d'environnement transmises au module :
      TK_SESSION_ID  identifiant de la session (journaux et rapports communs) ;
      TK_ROOT        dossier de TechKnife ;
      TK_MODULE      nom du module (pour le journal d'intervention) ;
      TK_DRY_RUN     1 si la simulation est active, sinon 0.
.PARAMETER List
    Affiche la liste des modules disponibles puis quitte.
.PARAMETER Module
    Lance directement un module (nom de fichier sans extension ou nom affiché) puis quitte
    avec son code retour.
.PARAMETER DryRun
    Démarre en mode simulation : aucun module ne modifie le système.
.PARAMETER Root
    Dossier de TechKnife contenant modules/ (par défaut : le dossier de ce script).
.EXAMPLE
    .\Launch.ps1
.EXAMPLE
    .\Launch.ps1 -Module Get-TKSystemInfo -DryRun
#>
[CmdletBinding()]
param(
    [switch] $List,

    [string] $Module,

    [switch] $DryRun,

    [string] $Root
)

Import-Module -Name (Join-Path (Join-Path $PSScriptRoot 'core') 'TechKnife.Core.psm1') -Force
$script:TKDossierLauncher = $PSScriptRoot

function Write-TKMenuLine {
    <#
    .SYNOPSIS
        Affiche une ligne du menu (fonction d'interface).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
        Justification = 'Fonction d''affichage du menu : seul usage autorisé de Write-Host dans le launcher.')]
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string] $Text = '',

        [string] $Color = 'Gray'
    )

    Write-Host -Object $Text -ForegroundColor $Color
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

        [switch] $DryRun
    )

    if ($Info.Type -eq 'Bash') {
        $arguments = @($Info.Path)
        if ($DryRun) {
            $arguments += '--dry-run'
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

        [switch] $DryRun
    )

    if ($Info.RequiresAdmin -and -not $DryRun -and -not (Test-TKAdmin)) {
        Write-TKLog -Level Warning -Message ("« $($Info.Name) » nécessite les droits administrateur : relancez TechKnife " +
            'en tant qu''administrateur, ou activez la simulation (S).')
        return 2
    }

    $commande = Get-TKModuleCommand -Info $Info -DryRun:$DryRun
    $variables = @{
        TK_SESSION_ID = $Environnement.SessionId
        TK_ROOT       = $Root
        TK_MODULE     = $Info.Name
        TK_DRY_RUN    = '0'
    }
    if ($DryRun) {
        $variables.TK_DRY_RUN = '1'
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

function Show-TKBanner {
    <#
    .SYNOPSIS
        Affiche la bannière : version, session, droits, journaux et simulation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Environnement,

        [bool] $Simulation
    )

    $admin = 'non'
    if (Test-TKAdmin) {
        $admin = 'oui'
    }
    Write-TKMenuLine -Text '==========================================================' -Color Cyan
    Write-TKMenuLine -Text ("  TechKnife $(Get-TKVersion) - boîte à outils du technicien") -Color Cyan
    Write-TKMenuLine -Text '==========================================================' -Color Cyan
    Write-TKMenuLine -Text ("  Session : $($Environnement.SessionId)    Droits administrateur : $admin")
    Write-TKMenuLine -Text ("  Journaux : $($Environnement.LogDir)")
    if ($Environnement.IsFallback) {
        Write-TKMenuLine -Text '  (repli dans le dossier temporaire : le dossier de TechKnife est en lecture seule)' -Color Yellow
    }
    if ($Simulation) {
        Write-TKMenuLine -Text '  Simulation : ACTIVE (aucune modification du système)' -Color Green
    }
    else {
        Write-TKMenuLine -Text '  Simulation : inactive (les modules [MODIFIE] demanderont confirmation)' -Color Yellow
    }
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
    Write-TKMenuLine -Text '  Numéro : lance le module correspondant dans un processus séparé.'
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
    $categorie = $null
    for ($i = 0; $i -lt $Modules.Count; $i++) {
        $info = $Modules[$i]
        if ($info.Category -ne $categorie) {
            $categorie = $info.Category
            Write-TKMenuLine -Text ''
            Write-TKMenuLine -Text ('  ' + $categorie) -Color Cyan
        }
        Write-TKMenuLine -Text (('  {0,3}. ' -f ($i + 1)) + (Format-TKModuleLine -Info $info))
    }
    Write-TKMenuLine -Text ''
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
        $choix = ([string] (Read-TKHost -Prompt 'Choix (numéro, S = simulation, ? = aide, Q = quitter)')).Trim()

        if ($choix -match '^[0-9]+$') {
            $index = [int] $choix - 1
            if ($index -ge 0 -and $index -lt $Modules.Count) {
                $null = Invoke-TKModule -Info $Modules[$index] -Environnement $Environnement -Root $Root -DryRun:$simulation
                $null = Read-TKHost -Prompt 'Entrée pour revenir au menu'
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
        return (Invoke-TKModule -Info $cible[0] -Environnement $environnement -Root $Root -DryRun:$DryRun)
    }

    if (-not (Test-TKInteractive)) {
        Write-TKLog -Level Error -Message 'Session non interactive : utilisez -List ou -Module <nom>.'
        return 2
    }
    return (Invoke-TKMenu -Environnement $environnement -Modules $modules -Root $Root -DryRun:$DryRun)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKLauncher -List:$List -Module $Module -DryRun:$DryRun -Root $Root)
}
