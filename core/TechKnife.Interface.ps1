# TechKnife.Interface : interface en ligne de commande (bannière, menu, bilan rapide)
# et lanceur commun des modules de diagnostic. Chargé par TechKnife.Core.psm1.
# Les fonctions Format-* renvoient des lignes (texte et couleur) : rendu testable,
# l'affichage lui-même passe par Write-TKCheckText (sans couleur si NO_COLOR ou redirection).
# Cadres et pastilles en ASCII : la console de Windows PowerShell 5.1 affiche mal le reste.

function Get-TKHostInfo {
    <#
    .SYNOPSIS
        Informations de la machine pour la bannière : nom, système, utilisateur, domaine.
    .DESCRIPTION
        Lecture seule ; chaque information illisible est remplacée par « inconnu ».
    .OUTPUTS
        Objet : Machine, OS, User, DomainLabel (Domaine ou Groupe de travail), Domain,
        IsServer (Windows Server : ProductType différent de 1).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $info = [pscustomobject]@{
        Machine     = [System.Environment]::MachineName
        OS          = 'inconnu'
        User        = [System.Environment]::UserName
        DomainLabel = 'Domaine'
        Domain      = 'inconnu'
        IsServer    = $false
    }
    if (Test-TKIsWindows) {
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            $info.OS = ([string] $os.Caption).Trim()
            # ProductType : 1 poste de travail, 2 contrôleur de domaine, 3 serveur.
            $info.IsServer = ($null -ne $os.ProductType -and [int] $os.ProductType -ne 1)
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            if ($cs.PartOfDomain) {
                $info.Domain = [string] $cs.Domain
            }
            else {
                $info.DomainLabel = 'Groupe de travail'
                $info.Domain = [string] $cs.Workgroup
            }
        }
        catch {
            Write-Verbose -Message "Informations système illisibles : $($_.Exception.Message)"
        }
    }
    else {
        if (Test-Path -LiteralPath '/etc/os-release') {
            foreach ($ligne in Get-Content -LiteralPath '/etc/os-release') {
                if ($ligne -match '^PRETTY_NAME="?([^"]*)"?$') {
                    $info.OS = $Matches[1]
                }
            }
        }
        $info.Domain = 'aucun'
        $realm = Get-Command -Name realm -CommandType Application -ErrorAction SilentlyContinue
        if ($realm) {
            $nom = @(& $realm[0].Source list --name-only 2>$null) | Select-Object -First 1
            if ($nom) {
                $info.Domain = [string] $nom
            }
        }
    }
    return $info
}

function Format-TKBanner {
    <#
    .SYNOPSIS
        Lignes de la bannière encadrée (texte et couleur).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        $HostInfo,

        [Parameter(Mandatory = $true)]
        $Environnement,

        [bool] $Simulation,

        [bool] $Admin
    )

    # Attention : PowerShell ignore la casse, $droits ne doit pas s'appeler $admin.
    $droits = 'non'
    if ($Admin) {
        $droits = 'oui'
    }
    $contenu = New-Object -TypeName System.Collections.Generic.List[object]
    $ajouter = { param($Texte, $Couleur) $contenu.Add([pscustomobject]@{ Text = $Texte; Color = $Couleur }) }
    & $ajouter ("TechKnife $(Get-TKVersion) - boîte à outils du technicien") 'Cyan'
    & $ajouter '-' 'Cyan'
    & $ajouter ('Machine           : ' + $HostInfo.Machine) 'Gray'
    & $ajouter ('Système           : ' + $HostInfo.OS) 'Gray'
    if ($HostInfo.IsServer) {
        & $ajouter 'Type de machine   : Serveur (bilan rapide : santé du serveur incluse)' 'Gray'
    }
    & $ajouter ('Utilisateur       : ' + $HostInfo.User) 'Gray'
    & $ajouter (($HostInfo.DomainLabel).PadRight(18) + ': ' + $HostInfo.Domain) 'Gray'
    & $ajouter ('Droits admin      : ' + $droits) 'Gray'
    if ($Simulation) {
        & $ajouter '>>> SIMULATION ACTIVE : aucune modification du système <<<' 'Green'
    }
    else {
        & $ajouter 'Simulation        : inactive ([MODIFIE] demande confirmation)' 'Yellow'
    }
    & $ajouter ('Journaux          : ' + $Environnement.LogDir) 'Gray'
    if ($Environnement.IsFallback) {
        & $ajouter '(repli dans le dossier temporaire : clé en lecture seule)' 'Yellow'
    }
    & $ajouter ('Session           : ' + $Environnement.SessionId) 'Gray'

    # Largeur intérieure : le texte le plus long, entre 60 et 90 caractères.
    $largeur = 60
    foreach ($l in $contenu) {
        if ($l.Text.Length -gt $largeur) {
            $largeur = $l.Text.Length
        }
    }
    if ($largeur -gt 90) {
        $largeur = 90
    }
    $bord = '+' + ('-' * ($largeur + 4)) + '+'
    $lignes = New-Object -TypeName System.Collections.Generic.List[object]
    $lignes.Add([pscustomobject]@{ Text = $bord; Color = 'Cyan' })
    foreach ($l in $contenu) {
        if ($l.Text -eq '-') {
            $lignes.Add([pscustomobject]@{ Text = $bord; Color = 'Cyan' })
            continue
        }
        $texte = $l.Text
        if ($texte.Length -gt $largeur) {
            # Chemin trop long : on garde le début du libellé et la fin du chemin.
            $texte = $texte.Substring(0, 20) + '...' + $texte.Substring($texte.Length - ($largeur - 23))
        }
        $lignes.Add([pscustomobject]@{ Text = '|  ' + $texte.PadRight($largeur) + '  |'; Color = $l.Color })
    }
    $lignes.Add([pscustomobject]@{ Text = $bord; Color = 'Cyan' })
    return $lignes.ToArray()
}

function Format-TKMenu {
    <#
    .SYNOPSIS
        Lignes du menu : 0 Bilan rapide, puis modules par catégorie (numéros alignés).
    .DESCRIPTION
        Les modules [ADMIN] sont grisés (DarkGray) quand la session n'a pas les droits.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Modules = @(),

        [bool] $Admin
    )

    $lignes = New-Object -TypeName System.Collections.Generic.List[object]
    $lignes.Add([pscustomobject]@{ Text = ('{0,5}. ' -f 0) + 'Bilan rapide : toutes les vérifications N1, en lecture seule'; Color = 'Green' })
    $categorie = $null
    for ($i = 0; $i -lt $Modules.Count; $i++) {
        $info = $Modules[$i]
        if ($info.Category -ne $categorie) {
            $categorie = $info.Category
            $lignes.Add([pscustomobject]@{ Text = ''; Color = 'Gray' })
            $lignes.Add([pscustomobject]@{ Text = '  ' + $categorie; Color = 'Cyan' })
        }
        $texte = ('{0,5}. ' -f ($i + 1)) + '[' + $info.Level + '] ' + $info.Name
        if ($info.RequiresAdmin) {
            $texte += ' [ADMIN]'
        }
        if ($info.ModifiesSystem) {
            $texte += ' [MODIFIE]'
        }
        $couleur = 'Gray'
        if ($info.ModifiesSystem) {
            $couleur = 'Yellow'
        }
        if ($info.RequiresAdmin -and -not $Admin) {
            $couleur = 'DarkGray'
            $texte += ' (droits requis)'
        }
        $lignes.Add([pscustomobject]@{ Text = $texte; Color = $couleur })
    }
    $lignes.Add([pscustomobject]@{ Text = ''; Color = 'Gray' })
    return $lignes.ToArray()
}

function Write-TKLines {
    <#
    .SYNOPSIS
        Affiche des lignes { Text; Color } produites par les fonctions Format-*.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Affiche plusieurs lignes à la fois.')]
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Lines = @()
    )

    foreach ($l in $Lines) {
        Write-TKCheckText -Text $l.Text -Color $l.Color
    }
}

function Test-TKQuickScanModule {
    <#
    .SYNOPSIS
        Indique si un module fait partie du bilan rapide : catégorie Diagnostic, niveau N1,
        lecture seule, sans droits administrateur obligatoires.
    .DESCRIPTION
        Sur un Windows Server (-Server), les diagnostics dont l'en-tête porte
        « QuickScan: Server » s'ajoutent, quel que soit leur niveau.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $Info,

        [switch] $Server
    )

    if ($Info.Category -ne 'Diagnostic' -or $Info.RequiresAdmin -or $Info.ModifiesSystem) {
        return $false
    }
    return ($Info.Level -eq 'N1' -or ($Server -and $Info.QuickScan -eq 'Server'))
}

function Format-TKQuickScanTable {
    <#
    .SYNOPSIS
        Tableau de synthèse du bilan rapide : une ligne par module, comptes par statut.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Results
    )

    $lignes = New-Object -TypeName System.Collections.Generic.List[string]
    $lignes.Add('Module'.PadRight(30) + '  OK' + '  À surveiller' + '  Critique' + '  Non vérifiée')
    foreach ($r in $Results) {
        $checks = @($r.Checks)
        $titre = [string] $r.Title
        if ($titre.Length -gt 30) {
            $titre = $titre.Substring(0, 27) + '...'
        }
        $n = { param($s) @($checks | Where-Object { $_.Status -eq $s }).Count }
        $lignes.Add($titre.PadRight(30) + ('{0,4}' -f (& $n 'OK')) + ('{0,14}' -f (& $n 'Attention')) +
            ('{0,10}' -f (& $n 'Critique')) + ('{0,14}' -f (& $n 'NonVerifie')))
    }
    return $lignes.ToArray()
}

function Get-TKModuleResults {
    <#
    .SYNOPSIS
        Relit les résultats d'un module pour la session : JSON (PowerShell) ou TSV (Bash).
    .OUTPUTS
        Objet : ModuleId, Title, Reports, Checks ; $null si le module n'a rien produit.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Relit l''ensemble des résultats d''un module.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ModuleId,

        [Parameter(Mandatory = $true)]
        [string] $SessionId,

        [Parameter(Mandatory = $true)]
        [string] $LogDir
    )

    $base = Join-Path $LogDir ('resultats-' + ($ModuleId -replace '[^A-Za-z0-9-]', '-') + '-' + $SessionId)
    if (Test-Path -LiteralPath ($base + '.json') -PathType Leaf) {
        return (Read-TKCheckResults -Path ($base + '.json'))
    }
    if (-not (Test-Path -LiteralPath ($base + '.tsv') -PathType Leaf)) {
        return $null
    }
    $checks = @()
    foreach ($ligne in [System.IO.File]::ReadAllLines($base + '.tsv', $script:TKUtf8SansBom)) {
        $champs = $ligne.Split("`t")
        if ($champs.Count -lt 6 -or -not $script:TKStatuts.Contains($champs[1])) {
            continue
        }
        # Colonnes 7 et 8 (facultatives) : module de correction, module d'origine.
        $correction = ''
        if ($champs.Count -ge 7) {
            $correction = $champs[6]
        }
        $checks += [pscustomobject]@{
            PSTypeName = 'TechKnife.Check'; Id = $champs[0]; Status = $champs[1]; Category = $champs[2]; Name = $champs[0]
            Finding = $champs[3]; Explanation = $champs[4]; Advice = @($champs[5].Split('|') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            Data = $null; Reference = ''; Remediation = $correction; Module = $ModuleId
        }
    }
    $rapports = @()
    if (Test-Path -LiteralPath ($base + '.rapport') -PathType Leaf) {
        $rapports = @([System.IO.File]::ReadAllLines($base + '.rapport', $script:TKUtf8SansBom) | Where-Object { $_ })
    }
    return [pscustomobject]@{ ModuleId = $ModuleId; Title = $ModuleId; Reports = $rapports; Checks = $checks }
}

function Invoke-TKDiagnostic {
    <#
    .SYNOPSIS
        Lanceur commun des modules de diagnostic : vérifications, affichage, rapport, résultats.
    .DESCRIPTION
        1. Prépare l'environnement (session du launcher si elle existe).
        2. Exécute les vérifications (Invoke-TKChecks : chacune isolée, journalisée).
        3. Les affiche (pendant un bilan rapide, TK_QUICKSCAN=1 : le récapitulatif seul).
        4. Produit le rapport (sauf -Report None) et enregistre les résultats pour le launcher.
        Revérification après une correction : TK_ONLY_CHECK=<Id> n'exécute que cette vérification
        (ou ces vérifications : identifiants séparés par des virgules).
    .OUTPUTS
        Code retour du module : 0 (les problèmes trouvés sont des résultats, pas des erreurs),
        1 si le diagnostic n'a pas pu se dérouler.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter(Mandatory = $true)]
        [string] $ModuleId,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks,

        [ValidateSet('Html', 'Txt', 'Both', 'None')]
        [string] $Report = 'Html',

        [switch] $NoProgress
    )

    try {
        $racine = $env:TK_ROOT
        if (-not $racine) {
            $racine = $Root
        }
        $environnement = Initialize-TKEnvironment -Root $racine
        if ($env:TK_MODULE_ID) {
            $ModuleId = $env:TK_MODULE_ID
        }
        $bilan = $env:TK_QUICKSCAN -eq '1'
        if ($env:TK_ONLY_CHECK) {
            $seules = @($env:TK_ONLY_CHECK.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $Checks = @($Checks | Where-Object { $_ -is [System.Collections.IDictionary] -and $seules -contains $_.Id })
            if ($Checks.Count -eq 0) {
                throw "vérification inconnue : $($env:TK_ONLY_CHECK)"
            }
        }
        $resultats = @(Invoke-TKChecks -Checks $Checks -Activity $Title -NoProgress:($NoProgress -or $bilan))
        if ($bilan) {
            Write-TKCheckText -Text ('  ' + $Title + ' : ' + (Format-TKCheckSummary -Checks $resultats))
        }
        else {
            Write-TKCheckText -Text ''
            Write-TKCheckText -Text ('  ' + $Title) -Color 'Cyan'
            # Lancé par le launcher : c'est lui qui affiche le récapitulatif (et D / R).
            Show-TKCheckResults -Checks $resultats -NoSummary:($env:TK_LAUNCHER -eq '1')
        }
        $rapports = @()
        if ($Report -ne 'None') {
            $rapports = @(New-TKReport -Title $Title -Checks $resultats -Format $Report | ForEach-Object { $_.FullName })
        }
        $null = Save-TKCheckResults -Checks $resultats -ModuleId $ModuleId -Title $Title -SessionId $environnement.SessionId `
            -LogDir $environnement.LogDir -ReportPaths $rapports
        return 0
    }
    catch {
        Write-TKLog -Level Error -Message "Diagnostic « $Title » interrompu : $($_.Exception.Message)"
        return 1
    }
}
