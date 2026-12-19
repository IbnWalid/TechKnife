# TechKnife.Checks : moteur de vérifications commun (constat, explication, conseil).
# Chargé par TechKnife.Core.psm1 (dot-sourcing) ; compatible 5.1 et 7.
# Une vérification est un objet TechKnife.Check :
#   Id, Category, Name, Status (OK, Info, Attention, Critique, NonVerifie),
#   Finding (constat), Explanation (pourquoi), Advice (étapes), Data, Reference,
#   Remediation (identifiant du module de correction, ou vide), Module.

# Pastilles ASCII (la console 5.1 affiche mal les emojis) et couleurs par statut.
$script:TKStatuts = [ordered]@{
    OK         = @{ Pastille = '[ OK ]'; Couleur = 'Green'; Libelle = 'OK'; Classe = 'ok' }
    Info       = @{ Pastille = '[ i ]'; Couleur = 'Cyan'; Libelle = 'INFO'; Classe = 'info' }
    Attention  = @{ Pastille = '[ ! ]'; Couleur = 'Yellow'; Libelle = 'À SURVEILLER'; Classe = 'attention' }
    Critique   = @{ Pastille = '[ X ]'; Couleur = 'Red'; Libelle = 'CRITIQUE'; Classe = 'critique' }
    NonVerifie = @{ Pastille = '[ ? ]'; Couleur = 'DarkGray'; Libelle = 'NON VÉRIFIÉ'; Classe = 'nonverifie' }
}
# Seuils lus une seule fois par session (config/seuils.psd1).
$script:TKSeuils = $null

function New-TKCheck {
    <#
    .SYNOPSIS
        Crée une vérification au format commun de TechKnife.
    .DESCRIPTION
        Objet en mémoire uniquement (rien n'est écrit ni modifié).
        Finding : le constat (« Le disque C: est plein à 94 % »).
        Explanation : pourquoi c'est un problème, en une ou deux phrases simples.
        Advice : quoi faire, en étapes concrètes pour un N1 (escalade N2 si besoin).
        NonVerifie : la vérification n'a pas pu se faire ; Finding dit pourquoi.
        Remediation : identifiant (nom de fichier sans extension) du module de correction
        adapté à ce constat ; le launcher le propose avec la touche C.
    .EXAMPLE
        New-TKCheck -Id 'stockage-c' -Category 'Stockage' -Name 'Espace sur C:' -Status Critique `
            -Finding 'Le disque C: est plein à 94 %.' -Explanation '...' -Advice 'Étape 1', 'Étape 2'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Crée un objet en mémoire : aucun changement d''état du système.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Category,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('OK', 'Info', 'Attention', 'Critique', 'NonVerifie')]
        [string] $Status,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Finding,

        [string] $Explanation = '',

        [string[]] $Advice = @(),

        $Data = $null,

        [string] $Reference = '',

        [string] $Remediation = ''
    )

    $module = $env:TK_MODULE
    if (-not $module) {
        $module = 'TechKnife'
    }
    return [pscustomobject]@{
        PSTypeName  = 'TechKnife.Check'
        Id          = $Id
        Category    = $Category
        Name        = $Name
        Status      = $Status
        Finding     = $Finding
        Explanation = $Explanation
        Advice      = @($Advice | Where-Object { $_ })
        Data        = $Data
        Reference   = $Reference
        Remediation = $Remediation
        Module      = $module
    }
}

function Test-TKCheckObject {
    <#
    .SYNOPSIS
        Indique si un objet est une vérification TechKnife valide.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        $InputObject
    )

    if ($null -eq $InputObject -or $InputObject -is [string] -or $InputObject -is [System.ValueType]) {
        return $false
    }
    foreach ($nom in 'Id', 'Status', 'Finding') {
        if (-not $InputObject.PSObject.Properties[$nom]) {
            return $false
        }
    }
    return $script:TKStatuts.Contains([string] $InputObject.Status)
}

function Invoke-TKChecks {
    <#
    .SYNOPSIS
        Exécute une liste de vérifications, chacune isolée dans son propre try/catch.
    .DESCRIPTION
        Chaque élément est un scriptblock, ou une table @{ Id; Category; Name; Script;
        Arguments } (forme recommandée : l'Id et le nom restent connus si la vérification
        plante ; Arguments est passé au scriptblock, sans fermeture lexicale).
        Une vérification qui plante, ou qui ne produit qu'une erreur, devient NonVerifie
        avec la raison, sans erreur rouge à l'écran et sans casser les suivantes.
        Chaque résultat est inscrit au journal d'intervention comme « Consultation ».
        Une barre de progression (Write-Progress) accompagne les listes longues.
    .PARAMETER Checks
        Scriptblocks ou tables de définition.
    .PARAMETER Activity
        Libellé de la barre de progression.
    .PARAMETER NoProgress
        N'affiche pas de barre de progression (tests, sortie redirigée).
    .OUTPUTS
        Objets TechKnife.Check.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Nom public du moteur de vérifications : exécute plusieurs vérifications.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks,

        [string] $Activity = 'Vérifications TechKnife',

        [switch] $NoProgress
    )

    $total = $Checks.Count
    $resultats = New-Object -TypeName System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $total; $i++) {
        $element = $Checks[$i]
        $id = 'verification-' + ($i + 1)
        $categorie = 'Général'
        $nom = 'Vérification ' + ($i + 1)
        $script = $element
        $arguments = @()
        if ($element -is [System.Collections.IDictionary]) {
            if ($element.Arguments) { $arguments = @($element.Arguments) }
            if ($element.Id) { $id = [string] $element.Id }
            if ($element.Category) { $categorie = [string] $element.Category }
            if ($element.Name) { $nom = [string] $element.Name }
            $script = $element.Script
        }
        if (-not $NoProgress -and $total -gt 1) {
            Write-Progress -Activity $Activity -Status $nom -PercentComplete ([int] (100 * $i / $total))
        }

        $produits = @()
        $raison = $null
        if ($script -isnot [scriptblock]) {
            $raison = 'définition invalide (scriptblock attendu)'
        }
        else {
            try {
                # 2>&1 : les erreurs non bloquantes deviennent des objets, jamais du rouge à l'écran.
                $sortie = @(& $script @arguments 2>&1)
                $erreurs = @($sortie | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
                $produits = @($sortie | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
                foreach ($erreur in $erreurs) {
                    Write-TKLog -Level Debug -NoConsole -Message "Vérification « $nom » : $($erreur.Exception.Message)"
                }
                if ($produits.Count -eq 0 -and $erreurs.Count -gt 0) {
                    $raison = $erreurs[0].Exception.Message
                }
            }
            catch {
                $raison = $_.Exception.Message
                $produits = @()
            }
        }
        $invalides = @($produits | Where-Object { -not (Test-TKCheckObject -InputObject $_) })
        if ($invalides.Count -gt 0) {
            $raison = 'résultat inattendu de la vérification'
            $produits = @()
        }
        if ($produits.Count -eq 0) {
            if (-not $raison) {
                $raison = 'aucun résultat produit'
            }
            $produits = @(New-TKCheck -Id $id -Category $categorie -Name $nom -Status NonVerifie `
                    -Finding "Vérification impossible : $raison" `
                    -Advice 'Relancer TechKnife en administrateur si l''accès est refusé.', 'Sinon, noter le message et escalader en N2.')
        }
        foreach ($c in $produits) {
            Write-TKIntervention -Action ('Vérification : ' + $c.Name) -Cible $c.Id -Type Consultation `
                -Resultat ($c.Status + ' - ' + $c.Finding)
            $resultats.Add($c)
        }
    }
    if (-not $NoProgress -and $total -gt 1) {
        Write-Progress -Activity $Activity -Completed
    }
    return $resultats.ToArray()
}

function Test-TKColor {
    <#
    .SYNOPSIS
        Indique si la console peut afficher des couleurs.
    .DESCRIPTION
        Non si la variable NO_COLOR est définie (convention https://no-color.org)
        ou si la sortie est redirigée vers un fichier ou un autre programme.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($env:NO_COLOR) {
        return $false
    }
    try {
        if ([System.Console]::IsOutputRedirected) {
            return $false
        }
    }
    catch {
        return $false
    }
    return $true
}

function Format-TKCheckLine {
    <#
    .SYNOPSIS
        Ligne de console d'une vérification : pastille ASCII alignée, puis le constat.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        $Check
    )

    $pastille = $script:TKStatuts[[string] $Check.Status].Pastille
    return $pastille.PadRight(6) + ' ' + $Check.Finding
}

function Format-TKCheckDetail {
    <#
    .SYNOPSIS
        Lignes de détail d'une vérification : explication et conseils numérotés.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        $Check
    )

    $retrait = ' ' * 7
    $lignes = New-Object -TypeName System.Collections.Generic.List[string]
    if ($Check.Explanation) {
        $lignes.Add($retrait + 'Pourquoi : ' + $Check.Explanation)
    }
    $n = 0
    foreach ($conseil in @($Check.Advice)) {
        if ($conseil) {
            $n++
            $lignes.Add($retrait + $n + '. ' + $conseil)
        }
    }
    return $lignes.ToArray()
}

function Format-TKCheckSummary {
    <#
    .SYNOPSIS
        Récapitulatif sur une ligne : « 12 OK · 2 à surveiller · 1 critique · 1 non vérifiée ».
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks
    )

    $n = @{}
    foreach ($s in $script:TKStatuts.Keys) {
        $n[$s] = @($Checks | Where-Object { $_.Status -eq $s }).Count
    }
    $pluriel = { param($Nombre, $Mot) if ($Nombre -gt 1) { $Mot + 's' } else { $Mot } }
    $morceaux = @(
        "$($n.OK) OK",
        "$($n.Attention) à surveiller",
        "$($n.Critique) $(& $pluriel $n.Critique 'critique')",
        "$($n.NonVerifie) non $(& $pluriel $n.NonVerifie 'vérifiée')"
    )
    if ($n.Info -gt 0) {
        $morceaux += "$($n.Info) info"
    }
    return ($morceaux -join ' · ')
}

function Write-TKCheckText {
    <#
    .SYNOPSIS
        Écrit un texte en couleur (fonction d'affichage), sans couleur si Test-TKColor est faux.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
        Justification = 'Fonction d''affichage des résultats : seul usage de Write-Host du moteur de vérifications.')]
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string] $Text = '',

        [string] $Color = '',

        [switch] $NoNewline
    )

    if ($Color -and (Test-TKColor)) {
        Write-Host -Object $Text -ForegroundColor $Color -NoNewline:$NoNewline
    }
    else {
        Write-Host -Object $Text -NoNewline:$NoNewline
    }
}

function Show-TKCheckResults {
    <#
    .SYNOPSIS
        Affiche les vérifications en console, groupées par catégorie, avec pastilles.
    .PARAMETER Checks
        Vérifications à afficher.
    .PARAMETER Detail
        Affiche aussi l'explication et les conseils des points qui ne sont pas OK.
    .PARAMETER NoSummary
        N'affiche pas la ligne de récapitulatif.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Nom public du moteur de vérifications : affiche plusieurs résultats.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks,

        [switch] $Detail,

        [switch] $NoSummary
    )

    $categorie = $null
    foreach ($c in $Checks) {
        if ($c.Category -ne $categorie) {
            $categorie = $c.Category
            Write-TKCheckText -Text ''
            Write-TKCheckText -Text ('  ' + $categorie) -Color 'Cyan'
        }
        $statut = $script:TKStatuts[[string] $c.Status]
        Write-TKCheckText -Text '  ' -NoNewline
        Write-TKCheckText -Text $statut.Pastille.PadRight(6) -Color $statut.Couleur -NoNewline
        Write-TKCheckText -Text (' ' + $c.Finding)
        if ($Detail -and $c.Status -ne 'OK') {
            foreach ($ligne in (Format-TKCheckDetail -Check $c)) {
                Write-TKCheckText -Text ('  ' + $ligne) -Color 'Gray'
            }
        }
    }
    if (-not $NoSummary) {
        Write-TKCheckText -Text ''
        Write-TKCheckText -Text ('  Bilan : ' + (Format-TKCheckSummary -Checks $Checks))
    }
}

function Get-TKThreshold {
    <#
    .SYNOPSIS
        Lit un seuil de config/seuils.psd1 (aucun seuil n'est codé en dur dans les modules).
    .PARAMETER Name
        Nom du seuil (ex. DisqueLibreCritiquePct).
    .PARAMETER Default
        Valeur si le seuil est absent du fichier ; sans elle, un seuil absent lève une erreur.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Nullable[int]] $Default
    )

    if ($null -eq $script:TKSeuils) {
        $fichier = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'config') 'seuils.psd1'
        $script:TKSeuils = @{}
        if (Test-Path -LiteralPath $fichier -PathType Leaf) {
            $script:TKSeuils = Import-PowerShellDataFile -Path $fichier
        }
    }
    if ($script:TKSeuils.ContainsKey($Name)) {
        return [int] $script:TKSeuils[$Name]
    }
    if ($null -ne $Default) {
        return [int] $Default
    }
    throw "Seuil inconnu : $Name (à ajouter dans config/seuils.psd1 et config/seuils.conf)."
}

function Save-TKCheckResults {
    <#
    .SYNOPSIS
        Enregistre les vérifications d'un module (logs/resultats-<module>-<session>.json),
        pour que le launcher affiche le récapitulatif, le détail et le bilan rapide.
    .OUTPUTS
        Chemin du fichier écrit.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Enregistre l''ensemble des résultats d''un module.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks,

        [Parameter(Mandatory = $true)]
        [string] $ModuleId,

        [Parameter(Mandatory = $true)]
        [string] $Title,

        [string] $SessionId,

        [string] $LogDir,

        [string[]] $ReportPaths = @()
    )

    if (-not $SessionId -and $script:TKEnvironnement) {
        $SessionId = $script:TKEnvironnement.SessionId
    }
    if (-not $LogDir -and $script:TKEnvironnement) {
        $LogDir = $script:TKEnvironnement.LogDir
    }
    if (-not $SessionId -or -not $LogDir) {
        throw 'Session inconnue : initialisez l''environnement (Initialize-TKEnvironment).'
    }
    $idSur = ($ModuleId -replace '[^A-Za-z0-9-]', '-')
    $contenu = [pscustomobject]@{
        ModuleId = $ModuleId
        Title    = $Title
        Reports  = @($ReportPaths)
        Checks   = @($Checks | ForEach-Object {
                [pscustomobject]@{
                    Id = $_.Id; Category = $_.Category; Name = $_.Name; Status = $_.Status; Finding = $_.Finding
                    Explanation = $_.Explanation; Advice = @($_.Advice); Data = $_.Data; Reference = $_.Reference
                    Remediation = [string] $_.Remediation; Module = $_.Module
                }
            })
    }
    $fichier = Join-Path $LogDir ('resultats-' + $idSur + '-' + $SessionId + '.json')
    $json = ConvertTo-Json -InputObject $contenu -Depth 6
    [System.IO.File]::WriteAllText($fichier, $json, $script:TKUtf8SansBom)
    return $fichier
}

function Read-TKCheckResults {
    <#
    .SYNOPSIS
        Relit un fichier de résultats écrit par Save-TKCheckResults.
    .OUTPUTS
        Objet : ModuleId, Title, Reports, Checks (objets TechKnife.Check).
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Relit l''ensemble des résultats d''un module.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $brut = [System.IO.File]::ReadAllText($Path, $script:TKUtf8SansBom) | ConvertFrom-Json
    $checks = @()
    foreach ($c in @($brut.Checks)) {
        if ($null -eq $c) {
            continue
        }
        $c.PSObject.TypeNames.Insert(0, 'TechKnife.Check')
        $c.Advice = @($c.Advice | Where-Object { $_ })
        if (-not $c.PSObject.Properties['Remediation']) {
            # Fichier écrit avant l'ajout des corrections.
            Add-Member -InputObject $c -MemberType NoteProperty -Name Remediation -Value ''
        }
        $checks += $c
    }
    return [pscustomobject]@{
        ModuleId = [string] $brut.ModuleId
        Title    = [string] $brut.Title
        Reports  = @($brut.Reports | Where-Object { $_ })
        Checks   = $checks
    }
}

function Select-TKCorrectableCheck {
    <#
    .SYNOPSIS
        Points non OK pour lesquels un module de correction est disponible sur cette machine.
    .PARAMETER Checks
        Vérifications d'un diagnostic ou du bilan rapide.
    .PARAMETER Modules
        Modules découverts (Get-TKModules) : la correction doit y figurer et être déclarée
        « ModifiesSystem: true ».
    .OUTPUTS
        Objets : Check (la vérification), Module (le module de correction).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowEmptyCollection()]
        [object[]] $Checks = @(),

        [AllowEmptyCollection()]
        [object[]] $Modules = @()
    )

    foreach ($c in $Checks) {
        if ($c.Status -eq 'OK' -or -not $c.Remediation) {
            continue
        }
        $module = @($Modules | Where-Object { $_.Id -eq $c.Remediation -and $_.ModifiesSystem }) | Select-Object -First 1
        if ($module) {
            [pscustomobject]@{ Check = $c; Module = $module }
        }
    }
}

function Get-TKRemediationLink {
    <#
    .SYNOPSIS
        Vérifications que traite une correction, d'après core/liens-corrections.tsv.
    .DESCRIPTION
        Le fichier est généré par tools/New-TKCatalog.ps1 à partir des champs Remediation des
        diagnostics (un test vérifie qu'il est à jour). Le launcher le lit pour proposer la
        revérification après une correction lancée seule : aucune ligne de code des
        diagnostics n'est chargée pour cela. Lignes « correction, module, vérification, nom »
        séparées par des tabulations ; lignes « # » et lignes incomplètes ignorées.
    .OUTPUTS
        Objets Correction, Module, CheckId, Name. Rien si le fichier est absent.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root,

        [Parameter(Mandatory = $true)]
        [string] $Correction
    )
    $fichier = [System.IO.Path]::Combine($Root, 'core', 'liens-corrections.tsv')
    if (-not (Test-Path -LiteralPath $fichier -PathType Leaf)) {
        return
    }
    foreach ($ligne in [System.IO.File]::ReadAllLines($fichier)) {
        if (-not $ligne -or $ligne.StartsWith('#')) {
            continue
        }
        $champs = $ligne.Split("`t")
        if ($champs.Count -lt 4 -or $champs[0] -ne $Correction) {
            continue
        }
        [pscustomobject]@{ Correction = $champs[0]; Module = $champs[1]; CheckId = $champs[2]; Name = $champs[3] }
    }
}

function Get-TKExecutiveSummary {
    <#
    .SYNOPSIS
        Phrase de résumé pour le dirigeant (nombre de points critiques et à surveiller).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Checks
    )

    $total = $Checks.Count
    $crit = @($Checks | Where-Object { $_.Status -eq 'Critique' }).Count
    $att = @($Checks | Where-Object { $_.Status -eq 'Attention' }).Count
    $nv = @($Checks | Where-Object { $_.Status -eq 'NonVerifie' }).Count
    if ($crit -eq 0 -and $att -eq 0) {
        $phrase = "Sur $total points vérifiés, aucun point critique ni à surveiller."
    }
    else {
        $morceaux = @()
        if ($crit -gt 0) {
            $s = ''
            if ($crit -gt 1) { $s = 's' }
            $morceaux += "$crit point$s critique$s"
        }
        if ($att -gt 0) {
            $s = ''
            if ($att -gt 1) { $s = 's' }
            $morceaux += "$att point$s à surveiller"
        }
        $phrase = "Sur $total points vérifiés : " + ($morceaux -join ' et ') + '.'
        if ($crit -gt 0) {
            $phrase += ' Les points critiques demandent une action rapide.'
        }
    }
    if ($nv -gt 0) {
        $phrase += " $nv point(s) n'ont pas pu être vérifiés."
    }
    return $phrase
}
