# TechKnife.Remediation : moteur commun des modules de correction (ModifiesSystem: true).
# Chargé par TechKnife.Core.psm1 (même module).
#
# Un module de correction décrit un plan (Get-TK<Nom>Plan) ; Invoke-TKRemediation applique
# toujours le même déroulé : prérequis, plan affiché avec l'impact de chaque étape,
# simulation ou confirmation, étapes par Invoke-TKAction (journal), mesure avant / après.

function Format-TKSize {
    <#
    .SYNOPSIS
        Taille lisible en français : « 4,2 Go », « 5 Mo », « 12 Ko ».
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [double] $Bytes
    )

    $unite = 'Ko'
    $valeur = $Bytes / 1KB
    if ([math]::Abs($Bytes) -ge 1GB) {
        $unite = 'Go'
        $valeur = $Bytes / 1GB
    }
    elseif ([math]::Abs($Bytes) -ge 1MB) {
        $unite = 'Mo'
        $valeur = $Bytes / 1MB
    }
    $texte = ([math]::Round($valeur, 1)).ToString([System.Globalization.CultureInfo]::InvariantCulture)
    return ($texte.Replace('.', ',') + ' ' + $unite)
}

function Get-TKTerminalServerSession {
    <#
    .SYNOPSIS
        $true si Windows indique une session Bureau à distance.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-TKIsWindows)) {
        return $false
    }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        return [bool] [System.Windows.Forms.SystemInformation]::TerminalServerSession
    }
    catch {
        return $false
    }
}

function Test-TKRemoteSession {
    <#
    .SYNOPSIS
        $true si TechKnife est utilisé à distance (Bureau à distance, SSH, PowerShell distant).
    .DESCRIPTION
        Sert de garde-fou aux corrections qui coupent le réseau. Les outils de prise en main
        tiers (session console partagée) ne sont pas détectables de façon fiable : le plan
        affiché avertit toujours de la coupure.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ([string] $env:SESSIONNAME -match '^RDP-') {
        return $true
    }
    if ($env:SSH_CONNECTION -or $env:SSH_CLIENT) {
        return $true
    }
    if (Get-Variable -Name PSSenderInfo -Scope Global -ErrorAction SilentlyContinue) {
        return $true
    }
    return (Get-TKTerminalServerSession)
}

function Invoke-TKNativeCommand {
    <#
    .SYNOPSIS
        Lance un programme externe et renvoie son code et ses lignes de sortie.
    .DESCRIPTION
        Les arguments sont une liste, transmise telle quelle au programme : aucune ligne de
        commande n'est construite à partir d'un texte.
    .PARAMETER OnLine
        Script appelé pour chaque ligne reçue (affichage de la progression).
    .PARAMETER InputText
        Réponse envoyée au programme s'il pose une question (ex. gpupdate).
    .PARAMETER Unicode
        Le programme écrit en UTF-16 (cas de sfc.exe).
    .OUTPUTS
        Objet : ExitCode, Lines.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $FilePath,

        [string[]] $ArgumentList = @(),

        [scriptblock] $OnLine,

        [string] $InputText = '',

        [switch] $Unicode
    )

    if (-not (Get-Command -Name $FilePath -CommandType Application -ErrorAction SilentlyContinue)) {
        throw "Programme introuvable : $FilePath"
    }
    # Le texte écrit sur la sortie d'erreur par un programme n'est pas une erreur PowerShell.
    $ErrorActionPreference = 'Continue'
    $lignes = New-Object -TypeName System.Collections.Generic.List[string]
    $encodage = $null
    try {
        if ($Unicode) {
            try {
                $encodage = [System.Console]::OutputEncoding
                [System.Console]::OutputEncoding = [System.Text.Encoding]::Unicode
            }
            catch {
                Write-Verbose -Message "Encodage de la console inchangé : $($_.Exception.Message)"
            }
        }
        # Sans réponse prévue, l'entrée est vide : un programme ne peut pas attendre indéfiniment.
        $InputText | & $FilePath @ArgumentList 2>&1 | ForEach-Object {
            $ligne = ([string] $_).Replace([string] [char] 0, '').Trim()
            if ($ligne) {
                $lignes.Add($ligne)
                if ($OnLine) {
                    $null = & $OnLine $ligne
                }
            }
        }
        $code = $LASTEXITCODE
    }
    finally {
        if ($encodage) {
            [System.Console]::OutputEncoding = $encodage
        }
    }
    return [pscustomobject]@{ ExitCode = $code; Lines = $lignes.ToArray() }
}

function Test-TKSafePath {
    <#
    .SYNOPSIS
        $true si un chemin peut être nettoyé ou renommé sans risque.
    .DESCRIPTION
        Refuse : un chemin vide ou relatif, une racine de disque, tout chemin hors des
        dossiers autorisés, et tout chemin qui est un lien symbolique ou une jonction, ou
        qui en traverse un à partir du dossier autorisé (celui-ci compris).
    .PARAMETER AllowedRoot
        Dossiers autorisés (jamais une racine de disque).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [AllowNull()]
        [string[]] $AllowedRoot
    )

    $separateurs = [char[]] @([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $comparaison = [System.StringComparison]::Ordinal
    if (Test-TKIsWindows) {
        $comparaison = [System.StringComparison]::OrdinalIgnoreCase
    }
    # Chemin complet normalisé (« .. » résolus), ou vide s'il est inacceptable.
    $normaliser = {
        param([string] $Chemin)
        if ([string]::IsNullOrWhiteSpace($Chemin) -or -not [System.IO.Path]::IsPathRooted($Chemin)) {
            return ''
        }
        $complet = [System.IO.Path]::GetFullPath($Chemin)
        $racine = [System.IO.Path]::GetPathRoot($complet)
        $court = $complet.TrimEnd($separateurs)
        if (-not $court -or $court -eq $racine.TrimEnd($separateurs)) {
            return ''
        }
        return $court
    }

    try {
        $cible = & $normaliser $Path
        if (-not $cible) {
            return $false
        }
        foreach ($autorise in $AllowedRoot) {
            $base = & $normaliser $autorise
            if (-not $base) {
                continue
            }
            $dedans = $cible.Equals($base, $comparaison) -or
                $cible.StartsWith($base + [System.IO.Path]::DirectorySeparatorChar, $comparaison)
            if (-not $dedans) {
                continue
            }
            # Chaque dossier, de la cible jusqu'au dossier autorisé compris.
            $courant = $cible
            while ($true) {
                $element = Get-Item -LiteralPath $courant -Force -ErrorAction SilentlyContinue
                if ($element -and ($element.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                    return $false
                }
                if ($courant.Length -le $base.Length) {
                    return $true
                }
                $courant = [System.IO.Path]::GetDirectoryName($courant)
            }
        }
        return $false
    }
    catch {
        # Chemin illisible ou mal formé : refusé.
        return $false
    }
}

function Get-TKOldFile {
    <#
    .SYNOPSIS
        Fichiers d'un dossier plus vieux que N jours, sans suivre les liens ni les jonctions.
    .DESCRIPTION
        L'âge se compte depuis la date la plus récente entre la création et la dernière
        écriture : un fichier copié hier est récent, même s'il porte une date ancienne.
        Les dossiers illisibles sont ignorés.
    .PARAMETER Exclude
        Chemins complets de dossiers à ne pas parcourir.
    .OUTPUTS
        Objet : Files (FileInfo), Directories (sous-dossiers parcourus), Bytes.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 3650)]
        [int] $Days,

        [string[]] $Exclude = @()
    )

    $limite = (Get-Date).AddDays(-$Days)
    $fichiers = New-Object -TypeName System.Collections.Generic.List[System.IO.FileInfo]
    $dossiers = New-Object -TypeName System.Collections.Generic.List[System.IO.DirectoryInfo]
    [double] $octets = 0
    $pile = New-Object -TypeName System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    if (Test-Path -LiteralPath $Path -PathType Container) {
        $pile.Push((New-Object -TypeName System.IO.DirectoryInfo -ArgumentList $Path))
    }
    while ($pile.Count -gt 0) {
        $dossier = $pile.Pop()
        try {
            $elements = $dossier.GetFileSystemInfos()
        }
        catch {
            Write-Verbose -Message "Dossier illisible, ignoré : $($dossier.FullName)"
            continue
        }
        foreach ($e in $elements) {
            if ($e.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                continue
            }
            if ($e -is [System.IO.DirectoryInfo]) {
                if ($Exclude -notcontains $e.FullName) {
                    $dossiers.Add($e)
                    $pile.Push($e)
                }
                continue
            }
            if ($e.LastWriteTime -le $limite -and $e.CreationTime -le $limite) {
                $fichiers.Add($e)
                $octets += $e.Length
            }
        }
    }
    return [pscustomobject]@{ Files = $fichiers.ToArray(); Directories = $dossiers.ToArray(); Bytes = $octets }
}

function Remove-TKOldFile {
    <#
    .SYNOPSIS
        Supprime les fichiers d'un dossier plus vieux que N jours, dans un dossier autorisé.
    .DESCRIPTION
        Seule fonction de suppression à la disposition des modules de correction.
        Le dossier doit passer Test-TKSafePath, sinon erreur et rien n'est supprimé. Chaque
        sous-dossier est revérifié juste avant d'y supprimer un fichier. Un fichier en cours
        d'utilisation ou protégé est ignoré et compté. Les sous-dossiers anciens devenus vides
        sont retirés ; le dossier de départ est conservé.
    .OUTPUTS
        Objet : Deleted, Skipped, Bytes (octets supprimés), Resume (phrase pour le journal).
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string[]] $AllowedRoot,

        [Parameter(Mandatory = $true)]
        [ValidateRange(0, 3650)]
        [int] $Days,

        [string[]] $Exclude = @()
    )

    if (-not (Test-TKSafePath -Path $Path -AllowedRoot $AllowedRoot)) {
        throw "Chemin refusé par sécurité : « $Path »"
    }
    $supprimes = 0
    $ignores = 0
    [double] $octets = 0
    if ($PSCmdlet.ShouldProcess($Path, "Supprimer les fichiers de plus de $Days jour(s)")) {
        $limite = (Get-Date).AddDays(-$Days)
        $trouves = Get-TKOldFile -Path $Path -Days $Days -Exclude $Exclude
        $surs = @{}
        foreach ($f in $trouves.Files) {
            $parent = $f.DirectoryName
            if (-not $surs.ContainsKey($parent)) {
                $surs[$parent] = Test-TKSafePath -Path $parent -AllowedRoot $AllowedRoot
            }
            if (-not $surs[$parent]) {
                $ignores++
                continue
            }
            try {
                $taille = $f.Length
                [System.IO.File]::Delete($f.FullName)
                $supprimes++
                $octets += $taille
            }
            catch {
                # Fichier utilisé par un programme ou protégé : normal dans un dossier TEMP.
                $ignores++
            }
        }
        # Les plus profonds d'abord ; Delete sans récursion échoue si le dossier n'est pas vide.
        foreach ($d in @($trouves.Directories | Sort-Object -Property { $_.FullName.Length } -Descending)) {
            if ($d.CreationTime -gt $limite -or -not (Test-TKSafePath -Path $d.FullName -AllowedRoot $AllowedRoot)) {
                continue
            }
            try {
                [System.IO.Directory]::Delete($d.FullName, $false)
            }
            catch {
                Write-Verbose -Message "Dossier conservé : $($d.FullName)"
            }
        }
    }
    $resume = "$supprimes fichier(s) supprimé(s), $(Format-TKSize -Bytes $octets) libérés"
    if ($ignores -gt 0) {
        $resume += ", $ignores ignoré(s) car utilisé(s) ou protégé(s)"
    }
    return [pscustomobject]@{ Deleted = $supprimes; Skipped = $ignores; Bytes = $octets; Resume = $resume }
}

function Show-TKRemediationPlan {
    <#
    .SYNOPSIS
        Affiche ce qu'une correction va faire : étapes numérotées, impact, retour en arrière.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary] $Plan,

        [switch] $DryRun
    )

    Write-TKCheckText -Text ''
    $titre = $Plan.Title
    if ($DryRun) {
        $titre += ' - SIMULATION, rien ne sera modifié'
    }
    Write-TKCheckText -Text ('  ' + $titre) -Color 'Cyan'
    Write-TKCheckText -Text '  Ce qui va être fait :'
    $n = 0
    foreach ($etape in $Plan.Steps) {
        $n++
        Write-TKCheckText -Text ('    {0}. {1}' -f $n, $etape.Description)
        if ($etape.Impact) {
            Write-TKCheckText -Text ('       Impact : ' + $etape.Impact) -Color 'Yellow'
        }
        if ($etape.SeparateConfirm) {
            Write-TKCheckText -Text '       Cette étape demande une confirmation à part.'
        }
        if ($etape.Preview) {
            try {
                $arguments = @($etape.Arguments | Where-Object { $null -ne $_ })
                foreach ($ligne in @(& $etape.Preview @arguments)) {
                    Write-TKCheckText -Text ('       ' + [string] $ligne)
                }
            }
            catch {
                Write-TKCheckText -Text ('       Aperçu indisponible : ' + $_.Exception.Message)
            }
        }
    }
    if ($Plan.NextStep) {
        Write-TKCheckText -Text ('  Ensuite : ' + $Plan.NextStep) -Color 'Yellow'
    }
    if ($Plan.Rollback) {
        Write-TKCheckText -Text ('  Retour en arrière : ' + $Plan.Rollback)
    }
    Write-TKCheckText -Text ''
}

function Invoke-TKRemediation {
    <#
    .SYNOPSIS
        Lanceur commun des modules de correction : applique un plan en respectant le contrat.
    .DESCRIPTION
        1. Prérequis : OS, service... (code 2, même en simulation), droits administrateur et
           session à distance (code 2, simple avertissement en simulation).
        2. Affiche le plan : étapes, impact, aperçu, retour en arrière.
        3. Simulation (-DryRun) ou confirmation unique (-Force : sans question).
        4. Chaque étape passe par Invoke-TKAction, donc par le journal d'intervention.
        5. Mesure avant / après et compare.
        Clés du plan : Title ; Steps ; et en option RequireAdmin, RemoteRisk (coupe le réseau),
        Prerequisite (script qui renvoie les raisons de ne pas continuer), Measure (script qui
        renvoie un dictionnaire), Compare (script : avant, après → phrase), Rollback, NextStep.
        Clés d'une étape : Description ; Script ; et en option Cible, Impact, Arguments,
        Preview (aperçu), Skip (renvoie une raison si l'étape est inutile), OnError ('Stop' par
        défaut, ou 'Continue'), Always (exécutée même après un échec : remise en service),
        Id et SeparateConfirm (question posée à part ; avec -Force, l'étape n'est exécutée que
        si son Id figure dans -Accept).
    .OUTPUTS
        Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary] $Plan,

        [Parameter(Mandatory = $true)]
        [string] $Root,

        [switch] $DryRun,

        [switch] $Force,

        [string[]] $Accept = @(),

        [ValidateSet('Html', 'Txt', 'Both', 'None')]
        [string] $Report = 'Html'
    )

    $moduleAvant = $env:TK_MODULE
    try {
        $racine = $env:TK_ROOT
        if (-not $racine) {
            $racine = $Root
        }
        $null = Initialize-TKEnvironment -Root $racine
        if (-not $env:TK_MODULE) {
            $env:TK_MODULE = $Plan.Title
        }

        # 1. Prérequis
        if ($Plan.Prerequisite) {
            $raisons = @(& $Plan.Prerequisite | Where-Object { $_ })
            if ($raisons.Count -gt 0) {
                foreach ($r in $raisons) {
                    Write-TKLog -Level Warning -Message "Correction impossible : $r"
                }
                Write-TKIntervention -Action 'Vérification des prérequis' -Cible $Plan.Title -Type Consultation -Resultat ($raisons -join ' ')
                return 2
            }
        }
        if ($Plan.RequireAdmin -and -not (Test-TKAdmin)) {
            if (-not $DryRun) {
                Write-TKLog -Level Warning -Message 'Droits administrateur requis : relancez TechKnife en tant qu''administrateur.'
                return 2
            }
            Write-TKLog -Level Warning -Message 'Pour appliquer cette correction, il faudra relancer TechKnife en tant qu''administrateur.'
        }
        if ($Plan.RemoteRisk -and (Test-TKRemoteSession)) {
            Write-TKLog -Level Warning -Message 'Session à distance détectée : cette correction coupe le réseau, vous allez perdre la main sur la machine.'
            if (-not $DryRun -and -not $Force) {
                Write-TKLog -Level Warning -Message 'Correction refusée. Faites-la sur place, ou relancez le module avec -Force si quelqu''un peut reprendre la main.'
                return 2
            }
        }

        # Mesure : jamais bloquante.
        $mesurer = {
            param([string] $Moment)
            if (-not $Plan.Measure) {
                return $null
            }
            try {
                $m = & $Plan.Measure
                $texte = @($m.Keys | ForEach-Object { "$_ : $($m[$_])" }) -join ' ; '
                Write-TKIntervention -Action "Mesure $Moment correction" -Cible $Plan.Title -Type Consultation -Resultat $texte
                return $m
            }
            catch {
                Write-TKLog -Level Warning -Message "Mesure $Moment correction impossible : $($_.Exception.Message)"
                return $null
            }
        }
        $avant = & $mesurer 'avant'

        # 2. Plan ; 3. confirmation
        Show-TKRemediationPlan -Plan $Plan -DryRun:$DryRun
        if (-not $DryRun -and -not (Confirm-TKAction -Message "Appliquer « $($Plan.Title) » ?" -Force:$Force)) {
            Write-TKLog -Level Info -Message 'Correction annulée : rien n''a été modifié.'
            return 2
        }

        # 4. Étapes
        $bilan = @()
        $echec = $false
        $partiel = $false
        $arret = $false
        $execute = $false
        foreach ($etape in $Plan.Steps) {
            $ignoree = ''
            $arguments = @($etape.Arguments | Where-Object { $null -ne $_ })
            if ($arret -and -not $etape.Always) {
                $ignoree = 'une étape précédente a échoué'
            }
            else {
                if ($etape.Skip) {
                    $ignoree = [string] (@(& $etape.Skip @arguments | Where-Object { $_ }) | Select-Object -First 1)
                }
                if (-not $DryRun -and -not $ignoree -and $etape.SeparateConfirm -and $Accept -notcontains $etape.Id) {
                    if ($Force) {
                        $ignoree = "confirmation à part nécessaire (option -Accept $($etape.Id))"
                    }
                    elseif (-not (Confirm-TKAction -Message $etape.SeparateConfirm)) {
                        $ignoree = 'refusée par le technicien'
                    }
                }
            }
            if ($ignoree) {
                Write-TKLog -Level Info -Message "Étape ignorée - $($etape.Description) : $ignoree"
                $bilan += [pscustomobject]@{ 'Étape' = $etape.Description; 'Résultat' = "Ignorée : $ignoree" }
                continue
            }
            # La confirmation a déjà été donnée (plan ou question à part) : -Force évite de la redemander.
            $r = Invoke-TKAction -Description $etape.Description -Cible ([string] $etape.Cible) -ScriptBlock $etape.Script `
                -ArgumentList $arguments -DryRun:$DryRun -Force
            $texte = 'Simulée'
            if ($r.Executed) {
                $execute = $true
                $texte = 'Faite'
                if ($r.Summary) {
                    $texte += " : $($r.Summary)"
                }
                if ($r.Status -eq 'Partiel') {
                    $partiel = $true
                    $texte = 'Réussite partielle'
                    if ($r.Summary) {
                        $texte += " : $($r.Summary)"
                    }
                    $texte += " - non fait : $($r.Detail)"
                }
                if (-not $r.Success) {
                    $texte = "Échec : $($r.Error)"
                    $echec = $true
                    if ($etape.OnError -ne 'Continue') {
                        $arret = $true
                    }
                }
            }
            $bilan += [pscustomobject]@{ 'Étape' = $etape.Description; 'Résultat' = $texte }
        }

        # 5. Après
        $comparaison = ''
        $apres = $null
        if (-not $DryRun -and $execute) {
            $apres = & $mesurer 'après'
            if ($Plan.Compare -and $avant -and $apres) {
                try {
                    $comparaison = [string] (& $Plan.Compare $avant $apres)
                }
                catch {
                    Write-TKLog -Level Warning -Message "Comparaison impossible : $($_.Exception.Message)"
                }
            }
            if ($comparaison) {
                Write-TKLog -Level Success -Message "Résultat : $comparaison"
            }
            if ($Plan.NextStep) {
                Write-TKLog -Level Warning -Message "À faire : $($Plan.NextStep)"
            }
        }

        if ($Report -ne 'None') {
            $fichiers = New-TKRemediationReport -Plan $Plan -Steps $bilan -Before $avant -After $apres -Comparison $comparaison `
                -Failed:$echec -Partial:$partiel -DryRun:$DryRun -Format $Report -Confirm:$false
            foreach ($f in $fichiers) {
                Write-TKLog -Level Info -Message "Rapport : $($f.FullName)"
            }
        }
        if ($echec) {
            return 1
        }
        if ($partiel) {
            Write-TKLog -Level Warning -Message 'Correction appliquée avec une réussite partielle : voir le détail ci-dessus, puis revérifier.'
        }
        return 0
    }
    catch {
        Write-TKLog -Level Error -Message "Correction « $($Plan.Title) » interrompue : $($_.Exception.Message)"
        return 1
    }
    finally {
        $env:TK_MODULE = $moduleAvant
    }
}

function New-TKRemediationReport {
    <#
    .SYNOPSIS
        Rapport d'une correction : étapes et résultats, avant / après, retour en arrière.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary] $Plan,

        [object[]] $Steps = @(),

        $Before,

        $After,

        [string] $Comparison = '',

        [switch] $Failed,

        [switch] $Partial,

        [switch] $DryRun,

        [string] $Format = 'Html'
    )

    $statut = 'OK'
    $titre = 'Correction : ' + $Plan.Title
    $resume = 'Toutes les étapes prévues se sont déroulées sans erreur.'
    if ($DryRun) {
        $titre = 'Simulation : ' + $Plan.Title
        $resume = 'Simulation : rien n''a été modifié. Voici ce qui serait fait.'
    }
    elseif ($Failed) {
        $statut = 'Attention'
        $resume = 'Au moins une étape a échoué : voir le détail.'
    }
    elseif ($Partial) {
        $statut = 'Attention'
        $resume = 'Correction appliquée en partie : une étape n''a pas tout fait (voir le détail). La revérification dira si le problème est réglé.'
    }
    $sections = @(@{ Title = 'Étapes'; Summary = $resume; Data = $Steps; Status = $statut })
    if ($Before) {
        $lignes = @($Before.Keys | ForEach-Object {
                $valeurApres = '-'
                if ($After) {
                    $valeurApres = [string] $After[$_]
                }
                [pscustomobject]@{ 'Mesure' = [string] $_; 'Avant' = [string] $Before[$_]; 'Après' = $valeurApres }
            })
        $phrase = $Comparison
        if (-not $phrase) {
            $phrase = 'État relevé sur la machine.'
        }
        $sections += @{ Title = 'Avant et après'; Summary = $phrase; Data = $lignes; Status = 'OK' }
    }
    $suite = [ordered]@{}
    if ($Plan.Rollback) {
        $suite['Retour en arrière'] = $Plan.Rollback
    }
    if ($Plan.NextStep) {
        $suite['À faire ensuite'] = $Plan.NextStep
    }
    if ($suite.Count -gt 0) {
        $sections += @{ Title = 'Et ensuite'; Summary = 'Ce qu''il faut savoir après cette correction.'; Data = $suite; Status = 'OK' }
    }
    if ($PSCmdlet.ShouldProcess($titre, 'Créer le rapport')) {
        New-TKReport -Title $titre -Sections $sections -Format $Format -Confirm:$false
    }
}
