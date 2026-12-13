# .TOOLKIT
# Name: Performance et démarrage lent
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Temps depuis le démarrage, démarrage rapide, processus gourmands, mémoire, fichier d'échange, programmes au démarrage, services arrêtés, mode d'alimentation.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Cherche pourquoi un poste est lent ou démarre lentement (lecture seule).
.DESCRIPTION
    Vérifications : temps depuis le dernier démarrage, démarrage rapide (qui rend ce temps
    trompeur), 5 processus les plus gourmands en processeur et en mémoire, pression sur la
    mémoire, fichier d'échange, programmes lancés à l'ouverture de session (clés Run,
    dossiers Démarrage, tâches planifiées), services automatiques arrêtés, mode
    d'alimentation. Aucun droit administrateur requis ; rien n'est modifié.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKPerformanceDiagnostic.ps1 -Report Both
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

# Modes d'alimentation Windows (GUID identiques quelle que soit la langue).
$script:TKPerfModes = @{
    '381b4222-f694-41f0-9685-ff5bb260df2e' = 'Utilisation normale'
    '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c' = 'Performances élevées'
    'a1841308-3541-4fab-bc81-f71556f20b4a' = 'Économie d''énergie'
    'e9a42b02-d5df-448d-aa00-03f14749eb61' = 'Performances optimales'
}

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKPerfSystem {
    <# .SYNOPSIS Système d'exploitation (Win32_OperatingSystem). #>
    [CmdletBinding()]
    param()
    Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
}

function Get-TKPerfFastStartup {
    <#
    .SYNOPSIS
        État du démarrage rapide : $true, $false, ou $null si illisible.
    #>
    [CmdletBinding()]
    param()
    $cle = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
    $valeur = Get-ItemProperty -LiteralPath $cle -Name 'HiberbootEnabled' -ErrorAction SilentlyContinue
    if ($null -eq $valeur) {
        return $null
    }
    return ([int] $valeur.HiberbootEnabled -eq 1)
}

function Get-TKPerfProcessCpu {
    <#
    .SYNOPSIS
        Utilisation actuelle du processeur par processus, en % du total (compteurs Windows).
    #>
    [CmdletBinding()]
    param()
    $coeurs = [System.Environment]::ProcessorCount
    $compteurs = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfProc_Process -ErrorAction Stop |
        Where-Object { $_.Name -ne '_Total' -and $_.Name -ne 'Idle' }
    # Une instance par processus (chrome, chrome#1...) : regroupées par nom d'application.
    $compteurs | Group-Object -Property { $_.Name -replace '#\d+$', '' } | ForEach-Object {
        $somme = ($_.Group | Measure-Object -Property PercentProcessorTime -Sum).Sum
        [pscustomobject]@{ Name = $_.Name; CpuPct = [math]::Round($somme / $coeurs, 1) }
    }
}

function Get-TKPerfProcessMemory {
    <# .SYNOPSIS Mémoire utilisée par processus (Get-Process), regroupée par nom. #>
    [CmdletBinding()]
    param()
    Get-Process | Group-Object -Property ProcessName | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; MemoryBytes = [double] ($_.Group | Measure-Object -Property WorkingSet64 -Sum).Sum }
    }
}

function Get-TKPerfPageFile {
    <# .SYNOPSIS Fichiers d'échange (Win32_PageFileUsage, tailles en Mo). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)
}

function Get-TKPerfStartupItems {
    <#
    .SYNOPSIS
        Programmes lancés à l'ouverture de session : clés Run et dossiers Démarrage
        (Win32_StartupCommand), puis tâches planifiées déclenchées à l'ouverture de session.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie une liste de programmes.')]
    [CmdletBinding()]
    param()
    $elements = @()
    foreach ($c in @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop)) {
        $elements += [pscustomobject]@{ Nom = [string] $c.Name; Commande = [string] $c.Command; Origine = [string] $c.Location }
    }
    if (Get-Command -Name Get-ScheduledTask -ErrorAction SilentlyContinue) {
        $taches = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
                $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*' -and
                @($_.Triggers | Where-Object { $_.CimClass.CimClassName -eq 'MSFT_TaskLogonTrigger' }).Count -gt 0
            })
        foreach ($t in $taches) {
            $elements += [pscustomobject]@{ Nom = [string] $t.TaskName; Commande = [string] (@($t.Actions)[0].Execute); Origine = 'Tâche planifiée (ouverture de session)' }
        }
    }
    return $elements
}

function Get-TKPerfAutoServices {
    <# .SYNOPSIS Services en démarrage automatique qui ne tournent pas. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie une liste de services.')]
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" -ErrorAction Stop)
}

function Get-TKPerfPowerScheme {
    <#
    .SYNOPSIS
        Mode d'alimentation actif (powercfg /getactivescheme, lecture seule) : Guid et Nom.
    #>
    [CmdletBinding()]
    param()
    $sortie = (& powercfg.exe /getactivescheme 2>$null) -join ' '
    if ($sortie -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\s*\(([^)]*)\)') {
        return [pscustomobject]@{ Guid = $Matches[1].ToLowerInvariant(); Nom = $Matches[2] }
    }
    throw 'mode d''alimentation illisible (powercfg)'
}

function Test-TKPerfLaptop {
    <# .SYNOPSIS Indique si la machine a une batterie (portable). #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    return (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0)
}

# --- Évaluations (sans accès au système) --------------------------------------

function Get-TKPerfUptimeCheck {
    <# .SYNOPSIS Temps depuis le dernier démarrage. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [datetime] $LastBoot,

        $FastStartup
    )
    $jours = [int] [math]::Floor(((Get-Date) - $LastBoot).TotalDays)
    $seuil = Get-TKThreshold -Name 'UptimeAttentionJours'
    $date = $LastBoot.ToString('dd/MM/yyyy HH:mm')
    if ($jours -le $seuil) {
        return New-TKCheck -Id 'performance-uptime' -Category 'Démarrage' -Name 'Temps depuis le démarrage' -Status OK `
            -Finding "Dernier démarrage complet il y a $jours jour(s) (le $date)."
    }
    $conseils = @('Enregistrer le travail en cours, puis choisir « Redémarrer » (et non « Arrêter »).',
        'Après le redémarrage, relancer ce diagnostic pour vérifier que le temps est remis à zéro.')
    $explication = 'Un poste qui ne redémarre jamais accumule des mises à jour en attente et de la mémoire mal libérée : il ralentit et reste exposé à des failles déjà corrigées.'
    if ($FastStartup) {
        $explication += ' Le démarrage rapide est activé : « Arrêter » ne remet pas Windows à zéro, seul « Redémarrer » le fait.'
    }
    return New-TKCheck -Id 'performance-uptime' -Category 'Démarrage' -Name 'Temps depuis le démarrage' -Status Attention `
        -Finding "Pas de démarrage complet depuis $jours jours (le $date)." -Explanation $explication -Advice $conseils
}

function Get-TKPerfFastStartupCheck {
    <# .SYNOPSIS Démarrage rapide (information, avec son effet trompeur sur l'uptime). #>
    [CmdletBinding()]
    param(
        $Enabled
    )
    if ($null -eq $Enabled) {
        return New-TKCheck -Id 'performance-demarrage-rapide' -Category 'Démarrage' -Name 'Démarrage rapide' -Status NonVerifie `
            -Finding 'Réglage du démarrage rapide illisible (valeur absente du registre).'
    }
    if (-not $Enabled) {
        return New-TKCheck -Id 'performance-demarrage-rapide' -Category 'Démarrage' -Name 'Démarrage rapide' -Status OK `
            -Finding 'Démarrage rapide désactivé : chaque arrêt remet Windows à zéro.'
    }
    return New-TKCheck -Id 'performance-demarrage-rapide' -Category 'Démarrage' -Name 'Démarrage rapide' -Status Info `
        -Finding 'Démarrage rapide activé : « Arrêter » ne remet pas Windows à zéro.' `
        -Explanation 'Avec le démarrage rapide, Windows met en veille prolongée son noyau à l''arrêt au lieu de le fermer. Le poste démarre plus vite, mais l''utilisateur peut croire avoir redémarré alors que les pilotes et certaines mises à jour n''ont pas été rechargés.' `
        -Advice @('Pour résoudre un problème, demander un « Redémarrer » plutôt qu''un « Arrêter ».',
            'Garder ce réglage tel quel sauf consigne contraire : il n''est pas un problème en soi.')
}

function Get-TKPerfMemoryCheck {
    <# .SYNOPSIS Pression sur la mémoire vive. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [double] $TotalKB,

        [Parameter(Mandatory = $true)]
        [double] $FreeKB
    )
    if ($TotalKB -le 0) {
        return New-TKCheck -Id 'performance-memoire' -Category 'Mémoire' -Name 'Mémoire vive' -Status NonVerifie `
            -Finding 'Taille de la mémoire vive illisible.'
    }
    $utilise = [int] [math]::Round(100 * ($TotalKB - $FreeKB) / $TotalKB)
    $totalGo = [math]::Round($TotalKB / 1MB, 1)
    $donnees = [ordered]@{ 'Mémoire totale' = "$totalGo Go"; 'Utilisée' = "$utilise %" }
    $attention = Get-TKThreshold -Name 'MemoireUtiliseeAttentionPct'
    $critique = Get-TKThreshold -Name 'MemoireUtiliseeCritiquePct'
    if ($utilise -lt $attention) {
        return New-TKCheck -Id 'performance-memoire' -Category 'Mémoire' -Name 'Mémoire vive' -Status OK `
            -Finding "Mémoire vive utilisée à $utilise % ($totalGo Go au total)." -Data $donnees
    }
    $statut = 'Attention'
    if ($utilise -ge $critique) {
        $statut = 'Critique'
    }
    return New-TKCheck -Id 'performance-memoire' -Category 'Mémoire' -Name 'Mémoire vive' -Status $statut `
        -Finding "Mémoire vive utilisée à $utilise % ($totalGo Go au total)." `
        -Explanation 'Quand la mémoire vive est presque pleine, Windows déplace des données sur le disque (fichier d''échange), bien plus lent : tout ralentit, surtout le changement d''application.' `
        -Advice @('Regarder les processus les plus gourmands en mémoire (vérification suivante) et fermer ceux qui sont inutiles.',
            'Fermer les onglets de navigateur en trop ; redémarrer le poste s''il tourne depuis longtemps.',
            'Si la mémoire est saturée en usage normal, escalader en N2 (ajout de mémoire ou poste plus adapté).') -Data $donnees
}

function Get-TKPerfPageFileCheck {
    <# .SYNOPSIS Fichier d'échange : présence et remplissage. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $PageFiles = @()
    )
    if ($PageFiles.Count -eq 0) {
        return New-TKCheck -Id 'performance-fichier-echange' -Category 'Mémoire' -Name 'Fichier d''échange' -Status Attention `
            -Finding 'Aucun fichier d''échange n''est configuré.' `
            -Explanation 'Sans fichier d''échange, une application qui demande plus de mémoire que disponible peut se fermer brutalement, et Windows ne peut pas enregistrer de vidage en cas d''écran bleu.' `
            -Advice @('Vérifier avec l''utilisateur si ce réglage a été fait volontairement.',
                'Escalader en N2 pour rétablir une gestion automatique du fichier d''échange.')
    }
    $alloue = [double] ($PageFiles | Measure-Object -Property AllocatedBaseSize -Sum).Sum
    $utilise = [double] ($PageFiles | Measure-Object -Property CurrentUsage -Sum).Sum
    $pct = 0
    if ($alloue -gt 0) {
        $pct = [int] [math]::Round(100 * $utilise / $alloue)
    }
    $donnees = @($PageFiles | ForEach-Object { [pscustomobject]@{ 'Fichier' = [string] $_.Name; 'Taille (Mo)' = [string] $_.AllocatedBaseSize; 'Utilisé (Mo)' = [string] $_.CurrentUsage } })
    if ($pct -lt (Get-TKThreshold -Name 'EchangeUtiliseAttentionPct')) {
        return New-TKCheck -Id 'performance-fichier-echange' -Category 'Mémoire' -Name 'Fichier d''échange' -Status OK `
            -Finding "Fichier d'échange utilisé à $pct % ($utilise Mo sur $alloue Mo)." -Data $donnees
    }
    return New-TKCheck -Id 'performance-fichier-echange' -Category 'Mémoire' -Name 'Fichier d''échange' -Status Attention `
        -Finding "Fichier d'échange utilisé à $pct % ($utilise Mo sur $alloue Mo)." `
        -Explanation 'Le fichier d''échange sert de mémoire de secours sur le disque. Très utilisé, il montre que la mémoire vive manque : le poste ralentit nettement.' `
        -Advice @('Fermer les applications gourmandes et redémarrer le poste.',
            'Si cela se reproduit en usage normal, escalader en N2 (mémoire vive insuffisante).') -Data $donnees
}

function Get-TKPerfTopCheck {
    <# .SYNOPSIS Les processus les plus gourmands (processeur ou mémoire), pour information. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Processes = @(),

        [Parameter(Mandatory = $true)]
        [ValidateSet('Cpu', 'Memoire')]
        [string] $Kind
    )
    $nombre = Get-TKThreshold -Name 'ProcessusAffiches'
    if ($Kind -eq 'Cpu') {
        $id = 'performance-processus-cpu'
        $nom = 'Processus les plus gourmands (processeur)'
        $top = @($Processes | Sort-Object -Property CpuPct -Descending | Select-Object -First $nombre)
        $donnees = @($top | ForEach-Object { [pscustomobject]@{ 'Processus' = $_.Name; 'Processeur (%)' = [string] $_.CpuPct } })
        $resume = ($top | ForEach-Object { "$($_.Name) ($($_.CpuPct) %)" }) -join ', '
    }
    else {
        $id = 'performance-processus-memoire'
        $nom = 'Processus les plus gourmands (mémoire)'
        $top = @($Processes | Sort-Object -Property MemoryBytes -Descending | Select-Object -First $nombre)
        $donnees = @($top | ForEach-Object { [pscustomobject]@{ 'Processus' = $_.Name; 'Mémoire (Mo)' = [string] [math]::Round($_.MemoryBytes / 1MB) } })
        $resume = ($top | ForEach-Object { "$($_.Name) ($([math]::Round($_.MemoryBytes / 1MB)) Mo)" }) -join ', '
    }
    if ($top.Count -eq 0) {
        return New-TKCheck -Id $id -Category 'Processus' -Name $nom -Status NonVerifie -Finding 'Liste des processus illisible.'
    }
    return New-TKCheck -Id $id -Category 'Processus' -Name $nom -Status Info -Finding "En tête : $resume." `
        -Explanation 'Mesure prise à l''instant du diagnostic : un pic ponctuel est normal (analyse antivirus, mise à jour). Un même processus toujours en tête mérite d''être regardé.' `
        -Advice @('Si un processus inconnu ou inutile est en tête, demander à l''utilisateur s''il s''en sert.',
            'Relancer ce diagnostic quelques minutes plus tard pour confirmer avant de conclure.') -Data $donnees
}

function Get-TKPerfStartupCheck {
    <# .SYNOPSIS Programmes lancés à l'ouverture de session. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Items = @()
    )
    $n = $Items.Count
    $seuil = Get-TKThreshold -Name 'ProgrammesDemarrageAttention'
    if ($n -lt $seuil) {
        return New-TKCheck -Id 'performance-programmes-demarrage' -Category 'Démarrage' -Name 'Programmes au démarrage' -Status OK `
            -Finding "$n programme(s) lancé(s) à l'ouverture de session." -Data $Items
    }
    return New-TKCheck -Id 'performance-programmes-demarrage' -Category 'Démarrage' -Name 'Programmes au démarrage' -Status Attention `
        -Finding "$n programmes lancés à l'ouverture de session (seuil : $seuil)." `
        -Explanation 'Chaque programme lancé au démarrage allonge l''ouverture de session et occupe de la mémoire en permanence, même s''il ne sert pas.' `
        -Advice @('Passer la liste en revue avec l''utilisateur (Gestionnaire des tâches > Démarrage).',
            'Désactiver au démarrage les programmes inutiles, avec l''accord de l''utilisateur (sans les désinstaller).',
            'Ne pas toucher à l''antivirus ni aux outils imposés par l''entreprise.') -Data $Items
}

function Get-TKPerfServiceCheck {
    <#
    .SYNOPSIS
        Services automatiques arrêtés. Souvent normal : arrêt de lui-même (code 0), jamais
        lancé depuis le démarrage (code 1077) ou démarrage différé. Un service non différé
        arrêté sur un autre code est considéré comme en échec.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Services = @()
    )
    if ($Services.Count -eq 0) {
        return New-TKCheck -Id 'performance-services-arretes' -Category 'Services' -Name 'Services automatiques arrêtés' -Status OK `
            -Finding 'Tous les services en démarrage automatique tournent.'
    }
    $donnees = @($Services | ForEach-Object {
            [pscustomobject]@{ 'Service' = [string] $_.Name; 'Nom affiché' = [string] $_.DisplayName; 'État' = [string] $_.State; 'Code de sortie' = [string] $_.ExitCode; 'Différé' = [string] [bool] $_.DelayedAutoStart }
        })
    $echecs = @($Services | Where-Object { @(0, 1077) -notcontains [int] $_.ExitCode -and -not $_.DelayedAutoStart })
    if ($echecs.Count -eq 0) {
        return New-TKCheck -Id 'performance-services-arretes' -Category 'Services' -Name 'Services automatiques arrêtés' -Status Info `
            -Finding "$($Services.Count) service(s) automatique(s) arrêté(s), sans signe d'échec." `
            -Explanation 'Beaucoup de services se lancent au démarrage puis s''arrêtent d''eux-mêmes une fois leur travail fini (mises à jour, licences), ou démarrent en différé : c''est normal.' `
            -Advice @('Aucune action nécessaire sauf si l''utilisateur signale un problème lié à l''un de ces services.') -Data $donnees
    }
    $noms = ($echecs | Select-Object -First 3 | ForEach-Object { [string] $_.DisplayName }) -join ', '
    return New-TKCheck -Id 'performance-services-arretes' -Category 'Services' -Name 'Services automatiques arrêtés' -Status Attention `
        -Finding "$($echecs.Count) service(s) automatique(s) arrêté(s) sur une erreur : $noms." `
        -Explanation 'Un service censé démarrer seul s''est arrêté en signalant une erreur : la fonction qu''il assure (impression, sauvegarde, logiciel métier...) peut ne plus marcher.' `
        -Advice @('Noter le nom du service et son code de sortie.',
            'Chercher dans le journal Système l''erreur du « Service Control Manager » à la même heure.',
            'Escalader en N2 si le service concerne un logiciel métier ou la sécurité (la relance d''un service sera proposée par un module de correction).') -Data $donnees
}

function Get-TKPerfPowerCheck {
    <# .SYNOPSIS Mode d'alimentation actif. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Guid,

        [string] $Name = '',

        [bool] $IsLaptop
    )
    $nom = $script:TKPerfModes[$Guid.ToLowerInvariant()]
    if (-not $nom) {
        $nom = "personnalisé ($Name)"
    }
    if ($Guid -eq 'a1841308-3541-4fab-bc81-f71556f20b4a' -and -not $IsLaptop) {
        return New-TKCheck -Id 'performance-alimentation' -Category 'Alimentation' -Name 'Mode d''alimentation' -Status Attention `
            -Finding "Mode d'alimentation : $nom, sur un poste fixe." `
            -Explanation 'Le mode « Économie d''énergie » bride le processeur pour consommer moins. Utile sur batterie, il ralentit un poste fixe sans raison.' `
            -Advice @('Avec l''accord de l''utilisateur, choisir « Utilisation normale » dans Options d''alimentation.',
                'Sur un parc géré, vérifier d''abord qu''aucune stratégie de l''entreprise n''impose ce mode.')
    }
    return New-TKCheck -Id 'performance-alimentation' -Category 'Alimentation' -Name 'Mode d''alimentation' -Status Info `
        -Finding "Mode d'alimentation : $nom."
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKPerformanceChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'performance-uptime'; Category = 'Démarrage'; Name = 'Temps depuis le démarrage'; Script = {
                Get-TKPerfUptimeCheck -LastBoot ([datetime] (Get-TKPerfSystem).LastBootUpTime) -FastStartup (Get-TKPerfFastStartup) }
        },
        @{ Id = 'performance-demarrage-rapide'; Category = 'Démarrage'; Name = 'Démarrage rapide'; Script = {
                Get-TKPerfFastStartupCheck -Enabled (Get-TKPerfFastStartup) }
        },
        @{ Id = 'performance-processus-cpu'; Category = 'Processus'; Name = 'Processus les plus gourmands (processeur)'; Script = {
                Get-TKPerfTopCheck -Kind Cpu -Processes @(Get-TKPerfProcessCpu) }
        },
        @{ Id = 'performance-processus-memoire'; Category = 'Processus'; Name = 'Processus les plus gourmands (mémoire)'; Script = {
                Get-TKPerfTopCheck -Kind Memoire -Processes @(Get-TKPerfProcessMemory) }
        },
        @{ Id = 'performance-memoire'; Category = 'Mémoire'; Name = 'Mémoire vive'; Script = {
                $os = Get-TKPerfSystem
                Get-TKPerfMemoryCheck -TotalKB ([double] $os.TotalVisibleMemorySize) -FreeKB ([double] $os.FreePhysicalMemory) }
        },
        @{ Id = 'performance-fichier-echange'; Category = 'Mémoire'; Name = 'Fichier d''échange'; Script = {
                Get-TKPerfPageFileCheck -PageFiles @(Get-TKPerfPageFile) }
        },
        @{ Id = 'performance-programmes-demarrage'; Category = 'Démarrage'; Name = 'Programmes au démarrage'; Script = {
                Get-TKPerfStartupCheck -Items @(Get-TKPerfStartupItems) }
        },
        @{ Id = 'performance-services-arretes'; Category = 'Services'; Name = 'Services automatiques arrêtés'; Script = {
                Get-TKPerfServiceCheck -Services @(Get-TKPerfAutoServices) }
        },
        @{ Id = 'performance-alimentation'; Category = 'Alimentation'; Name = 'Mode d''alimentation'; Script = {
                $mode = Get-TKPerfPowerScheme
                Get-TKPerfPowerCheck -Guid $mode.Guid -Name $mode.Nom -IsLaptop (Test-TKPerfLaptop) }
        }
    )
}

function Invoke-TKPerformanceDiagnostic {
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
    return (Invoke-TKDiagnostic -Title 'Performance et démarrage lent' -ModuleId 'Get-TKPerformanceDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKPerformanceChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKPerformanceDiagnostic -Report $Report)
}
