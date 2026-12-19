# TechKnife.Core : fonctions communes du socle TechKnife.
# Compatible Windows PowerShell 5.1 et PowerShell 7.x (Windows et Linux).

function Read-TKVersionFile {
    <#
    .SYNOPSIS
        Lit la version dans le fichier VERSION de la racine (source unique de la version).
    .DESCRIPTION
        Renvoie « inconnue » si le fichier manque ou ne contient pas une version
        MAJEUR.MINEUR.CORRECTIF : TechKnife fonctionne quand même.
    .PARAMETER Root
        Racine de TechKnife (dossier qui contient VERSION).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root
    )
    $fichier = Join-Path $Root 'VERSION'
    if (Test-Path -LiteralPath $fichier -PathType Leaf) {
        $texte = ([System.IO.File]::ReadAllText($fichier)).Trim()
        if ($texte -match '^\d+\.\d+\.\d+$') {
            return $texte
        }
    }
    return 'inconnue'
}

$script:TKVersion = Read-TKVersionFile -Root (Split-Path -Parent $PSScriptRoot)
# Environnement de la session courante, renseigné par Initialize-TKEnvironment.
$script:TKEnvironnement = $null
# Encodage des journaux : UTF-8 sans BOM (lisible par les outils de collecte).
$script:TKUtf8SansBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false
# Moteur de vérifications (New-TKCheck, Invoke-TKChecks...) : fichier séparé, même module.
. (Join-Path $PSScriptRoot 'TechKnife.Checks.ps1')
# Interface en ligne de commande et lanceur commun des diagnostics.
. (Join-Path $PSScriptRoot 'TechKnife.Interface.ps1')
# Évaluations partagées par plusieurs modules (espace disque, services, démarrage).
. (Join-Path $PSScriptRoot 'TechKnife.Evaluations.ps1')
# Moteur commun des corrections (plan, simulation, confirmation, avant / après).
. (Join-Path $PSScriptRoot 'TechKnife.Remediation.ps1')

function Test-TKIsWindows {
    <#
    .SYNOPSIS
        Indique si la session PowerShell tourne sous Windows.
    .DESCRIPTION
        Windows PowerShell 5.1 (édition Desktop) n'existe que sous Windows et ne connaît
        pas la variable automatique $IsWindows ; PowerShell 7 (édition Core) la fournit.
        Cette fonction remplace $IsWindows partout dans TechKnife.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (Test-TKIsWindows) { Get-CimInstance -ClassName Win32_OperatingSystem }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($PSVersionTable.PSEdition -ne 'Core') {
        return $true
    }
    $variable = Get-Variable -Name IsWindows -ValueOnly -ErrorAction SilentlyContinue
    return [bool] $variable
}

function Get-TKUnixUid {
    <#
    .SYNOPSIS
        UID de l'utilisateur courant hors Windows (id -u), ou $null s'il est illisible.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param()

    try {
        $sortie = & id -u 2>$null
        if ($sortie -match '^\d+$') {
            return [int] $sortie
        }
    }
    catch {
        Write-Verbose -Message "UID illisible : $($_.Exception.Message)"
    }
    return $null
}

function Get-TKUnixOwner {
    <#
    .SYNOPSIS
        UID du propriétaire d'un fichier hors Windows (stat -c %u), ou $null.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    try {
        $sortie = & stat -c '%u' -- $Path 2>$null
        if ($sortie -match '^\d+$') {
            return [int] $sortie
        }
    }
    catch {
        Write-Verbose -Message "Propriétaire illisible : $($_.Exception.Message)"
    }
    return $null
}

function Test-TKAdmin {
    <#
    .SYNOPSIS
        Indique si la session a les droits administrateur (Windows) ou root (UID 0, Linux).
    .DESCRIPTION
        Lecture seule : ne demande jamais d'élévation. Si le rôle ou l'UID ne peut pas
        être lu, renvoie $false sans erreur.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (-not (Test-TKAdmin)) { Write-Warning 'Droits administrateur requis.' }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-TKIsWindows)) {
        $uid = Get-TKUnixUid
        return ($null -ne $uid -and $uid -eq 0)
    }
    $estAdmin = $false
    try {
        $identite = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object -TypeName System.Security.Principal.WindowsPrincipal -ArgumentList $identite
        $estAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        Write-Verbose -Message "Rôle administrateur illisible : $($_.Exception.Message)"
    }
    return [bool] $estAdmin
}

function Initialize-TKEnvironment {
    <#
    .SYNOPSIS
        Prépare les dossiers de travail de TechKnife (journaux et rapports).
    .DESCRIPTION
        Crée logs/ et reports/ sous le dossier de TechKnife si besoin, puis vérifie
        qu'on peut y écrire (fichier sonde aussitôt supprimé).
        Si le dossier n'est pas inscriptible (clé USB verrouillée en écriture), se replie
        dans le dossier temporaire : TEMP\TechKnife sous Windows ; sous Linux, dossier
        privé ${TMPDIR:-/tmp}/TechKnife-<uid> (droits 700, propriétaire vérifié, lien
        symbolique refusé, DEC-014). Le repli est signalé par un avertissement.
    .PARAMETER Root
        Dossier de TechKnife (racine de la clé USB ou du dossier copié).
    .PARAMETER SessionId
        Identifiant de session à réutiliser (format AAAAMMJJ-HHMMSS-xxxxxx). Par défaut :
        TK_SESSION_ID s'il est bien formé (module lancé par le launcher), sinon un nouveau.
    .OUTPUTS
        Objet TechKnife.Environnement : Root, LogDir, ReportDir, IsFallback, SessionId.
        SessionId = horodatage + aléa court (ex. 20261213-154210-a3f9c1), valide en FAT32.
    .EXAMPLE
        $environnement = Initialize-TKEnvironment -Root $PSScriptRoot
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Root,

        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string] $SessionId
    )

    # Prépare logs/ et reports/ sous $Base ; renvoie $true si on peut y écrire.
    $preparer = {
        param([string] $Base)
        foreach ($nom in @('logs', 'reports')) {
            $dossier = Join-Path $Base $nom
            $sonde = Join-Path $dossier ('.tk-sonde-' + [guid]::NewGuid().ToString('N') + '.tmp')
            try {
                if (-not (Test-Path -LiteralPath $dossier -PathType Container)) {
                    $null = New-Item -ItemType Directory -Path $dossier -Force -ErrorAction Stop
                }
                Set-Content -LiteralPath $sonde -Value 'TechKnife' -ErrorAction Stop
            }
            catch {
                Write-Verbose -Message "Écriture impossible dans $dossier : $($_.Exception.Message)"
                return $false
            }
            finally {
                if (Test-Path -LiteralPath $sonde) {
                    Remove-Item -LiteralPath $sonde -Force -ErrorAction SilentlyContinue
                }
            }
        }
        return $true
    }

    $racine = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Root)
    $estRepli = $false

    if (-not (& $preparer $racine)) {
        if (Test-TKIsWindows) {
            $baseTemp = $env:TEMP
        }
        else {
            $baseTemp = $env:TMPDIR
            if (-not $baseTemp) {
                $baseTemp = '/tmp'
            }
        }
        if (-not $baseTemp) {
            $baseTemp = [System.IO.Path]::GetTempPath()
        }
        if (Test-TKIsWindows) {
            # TEMP est déjà propre à chaque utilisateur sous Windows.
            $repli = Join-Path $baseTemp 'TechKnife'
        }
        else {
            # /tmp est partagé sous Linux : repli privé par utilisateur (DEC-014).
            $uid = Get-TKUnixUid
            $nomUid = 'inconnu'
            if ($null -ne $uid) {
                $nomUid = [string] $uid
            }
            $repli = Join-Path $baseTemp ('TechKnife-' + $nomUid)
            $element = Get-Item -LiteralPath $repli -Force -ErrorAction SilentlyContinue
            if ($element -and ($element.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                throw "Repli refusé : $repli est un lien symbolique."
            }
            if (-not $element) {
                & mkdir -m 700 -- $repli 2>$null
            }
            if (Test-Path -LiteralPath $repli -PathType Container) {
                $proprietaire = Get-TKUnixOwner -Path $repli
                if ($null -eq $proprietaire -or $proprietaire -ne $uid) {
                    throw "Repli refusé : $repli appartient à un autre utilisateur."
                }
                & chmod 700 -- $repli 2>$null
            }
        }
        if (-not (& $preparer $repli)) {
            throw "Aucun dossier inscriptible : ni $racine ni le repli $repli."
        }
        Write-Warning -Message "Dossier TechKnife non inscriptible ($racine) : journaux et rapports écrits dans $repli."
        $racine = $repli
        $estRepli = $true
    }

    # Session transmise par le launcher (variable d'environnement) si elle est bien formée.
    if (-not $SessionId -and $env:TK_SESSION_ID -match '^\d{8}-\d{6}-[0-9a-f]{6}$') {
        $SessionId = $env:TK_SESSION_ID
    }
    if (-not $SessionId) {
        $horodatage = Get-Date -Format 'yyyyMMdd-HHmmss'
        $alea = [guid]::NewGuid().ToString('N').Substring(0, 6)
        $SessionId = "$horodatage-$alea"
    }

    $script:TKEnvironnement = [pscustomobject]@{
        PSTypeName = 'TechKnife.Environnement'
        Root       = $racine
        LogDir     = Join-Path $racine 'logs'
        ReportDir  = Join-Path $racine 'reports'
        IsFallback = $estRepli
        SessionId  = $SessionId
    }
    # Mémorisé pour les journaux et rapports de la session.
    return $script:TKEnvironnement
}

function Get-TKEnvironment {
    <#
    .SYNOPSIS
        Environnement de la session en cours (dossiers, identifiant), ou $null avant Initialize-TKEnvironment.
    #>
    [CmdletBinding()]
    param()

    return $script:TKEnvironnement
}

function Write-TKConsole {
    <#
    .SYNOPSIS
        Affiche un message coloré dans la console (fonction d'interface).
    .DESCRIPTION
        Seule fonction du socle autorisée à utiliser Write-Host : l'affichage console
        est destiné au technicien et ne doit pas polluer le flux de sortie des fonctions.
    .PARAMETER Message
        Texte à afficher.
    .PARAMETER Level
        Info, Warning, Error, Success ou Debug : détermine le préfixe et la couleur.
    .EXAMPLE
        Write-TKConsole -Message 'Diagnostic terminé' -Level Success
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '',
        Justification = 'Fonction d''affichage console : seul usage autorisé de Write-Host dans TechKnife.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Message,

        [ValidateSet('Info', 'Warning', 'Error', 'Success', 'Debug')]
        [string] $Level = 'Info'
    )

    $styles = @{
        Info    = @{ Prefixe = '[i]'; Couleur = 'Gray' }
        Warning = @{ Prefixe = '[!]'; Couleur = 'Yellow' }
        Error   = @{ Prefixe = '[X]'; Couleur = 'Red' }
        Success = @{ Prefixe = '[OK]'; Couleur = 'Green' }
        Debug   = @{ Prefixe = '[.]'; Couleur = 'DarkGray' }
    }
    $style = $styles[$Level]
    Write-Host -Object ($style.Prefixe + ' ' + $Message) -ForegroundColor $style.Couleur
}

function Write-TKLog {
    <#
    .SYNOPSIS
        Écrit un message dans le journal technique de TechKnife.
    .DESCRIPTION
        Ajoute une ligne « horodatage ISO 8601 [NIVEAU] message » dans
        logs/techknife-AAAAMMJJ.log (UTF-8 sans BOM) et l'affiche dans la console
        via Write-TKConsole. Le niveau Debug n'est affiché que si TK_DEBUG vaut 1.
        Si le fichier ne peut pas être écrit (ou si l'environnement n'est pas
        initialisé), la fonction ne plante jamais : le message reste affiché.
    .PARAMETER Message
        Texte à journaliser.
    .PARAMETER Level
        Info (par défaut), Warning, Error, Success ou Debug.
    .PARAMETER NoConsole
        N'affiche rien dans la console (écriture dans le fichier seulement).
    .EXAMPLE
        Write-TKLog -Message 'Lecture des disques' -Level Info
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Message,

        [ValidateSet('Info', 'Warning', 'Error', 'Success', 'Debug')]
        [string] $Level = 'Info',

        [switch] $NoConsole
    )

    $horodatage = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fffK', [System.Globalization.CultureInfo]::InvariantCulture)
    $ligne = $horodatage + ' [' + $Level.ToUpperInvariant() + '] ' + $Message

    if ($script:TKEnvironnement) {
        $nomFichier = 'techknife-' + (Get-Date -Format 'yyyyMMdd') + '.log'
        $fichier = Join-Path $script:TKEnvironnement.LogDir $nomFichier
        try {
            [System.IO.File]::AppendAllText($fichier, $ligne + [System.Environment]::NewLine, $script:TKUtf8SansBom)
        }
        catch {
            Write-Verbose -Message "Journal non écrit ($fichier) : $($_.Exception.Message)"
        }
    }

    $afficher = -not $NoConsole
    if ($Level -eq 'Debug' -and $env:TK_DEBUG -ne '1') {
        $afficher = $false
    }
    if ($afficher) {
        Write-TKConsole -Message $Message -Level $Level
    }
}

function Write-TKIntervention {
    <#
    .SYNOPSIS
        Ajoute une entrée au journal d'intervention (destiné au client).
    .DESCRIPTION
        Écrit une ligne JSON (format JSON Lines) dans logs/intervention-<SessionId>.jsonl :
        horodatage, machine, utilisateur, module, action, cible, type, résultat.
        Ce journal dit en clair ce qui a été consulté, modifié ou seulement simulé.
        Si l'environnement n'est pas initialisé ou si l'écriture échoue, un avertissement
        est émis et la fonction ne plante pas.
    .PARAMETER Action
        Ce qui a été fait, en français (ex. « Lecture des disques »).
    .PARAMETER Cible
        Sur quoi porte l'action (ex. « C: », « Client DNS »).
    .PARAMETER Type
        Consultation, Modification ou Simulation.
    .PARAMETER Resultat
        Résultat en quelques mots (ex. « OK », « 2 disques », « Non exécuté »).
    .PARAMETER Module
        Nom du module. Par défaut : variable d'environnement TK_MODULE, sinon « TechKnife ».
    .EXAMPLE
        Write-TKIntervention -Action 'Lecture des disques' -Cible 'C:' -Type Consultation -Resultat 'OK'
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Action,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Cible,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Consultation', 'Modification', 'Simulation')]
        [string] $Type,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Resultat,

        [string] $Module
    )

    if (-not $script:TKEnvironnement) {
        Write-Warning -Message 'Journal d''intervention indisponible : environnement non initialisé (Initialize-TKEnvironment).'
        return
    }
    if (-not $Module) {
        $Module = $env:TK_MODULE
    }
    if (-not $Module) {
        $Module = 'TechKnife'
    }

    $entree = [ordered]@{
        horodatage  = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss.fffK', [System.Globalization.CultureInfo]::InvariantCulture)
        machine     = [System.Environment]::MachineName
        utilisateur = [System.Environment]::UserName
        module      = $Module
        action      = $Action
        cible       = $Cible
        type        = $Type
        resultat    = $Resultat
    }
    $ligne = ConvertTo-Json -InputObject $entree -Compress -Depth 5
    $fichier = Join-Path $script:TKEnvironnement.LogDir ('intervention-' + $script:TKEnvironnement.SessionId + '.jsonl')
    try {
        [System.IO.File]::AppendAllText($fichier, $ligne + "`n", $script:TKUtf8SansBom)
    }
    catch {
        Write-Warning -Message "Journal d'intervention non écrit ($fichier) : $($_.Exception.Message)"
    }
}

function Export-TKIntervention {
    <#
    .SYNOPSIS
        Produit le résumé lisible du journal d'intervention d'une session.
    .DESCRIPTION
        Lit logs/intervention-<SessionId>.jsonl et écrit un résumé en français pour le
        client, en texte ou en HTML autonome (sans script ni ressource externe), dans
        l'ordre : ce qui a été consulté, ce qui a été modifié, ce qui a été seulement simulé.
    .PARAMETER SessionId
        Identifiant de session (format AAAAMMJJ-HHMMSS-xxxxxx).
    .PARAMETER Format
        Txt ou Html.
    .PARAMETER LogDir
        Dossier des journaux. Par défaut : celui de la session initialisée.
    .PARAMETER OutputDirectory
        Dossier de sortie. Par défaut : le dossier des rapports de la session initialisée.
    .OUTPUTS
        System.IO.FileInfo du résumé produit.
    .EXAMPLE
        Export-TKIntervention -SessionId $environnement.SessionId -Format Html
    #>
    [CmdletBinding()]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^\d{8}-\d{6}-[0-9a-f]{6}$')]
        [string] $SessionId,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Txt', 'Html')]
        [string] $Format,

        [string] $LogDir,

        [string] $OutputDirectory
    )

    if (-not $LogDir -and $script:TKEnvironnement) {
        $LogDir = $script:TKEnvironnement.LogDir
    }
    if (-not $OutputDirectory -and $script:TKEnvironnement) {
        $OutputDirectory = $script:TKEnvironnement.ReportDir
    }
    if (-not $LogDir -or -not $OutputDirectory) {
        throw 'Dossiers inconnus : initialisez l''environnement (Initialize-TKEnvironment) ou précisez -LogDir et -OutputDirectory.'
    }

    $source = Join-Path $LogDir ('intervention-' + $SessionId + '.jsonl')
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        Write-Error -Message "Journal d'intervention introuvable : $source"
        return
    }

    $entrees = @()
    foreach ($ligne in [System.IO.File]::ReadAllLines($source, $script:TKUtf8SansBom)) {
        if (-not $ligne.Trim()) {
            continue
        }
        try {
            $entrees += ($ligne | ConvertFrom-Json)
        }
        catch {
            Write-Verbose -Message "Ligne ignorée (JSON invalide) : $ligne"
        }
    }

    $categories = @(
        @{ Type = 'Consultation'; Titre = 'Ce qui a été consulté' },
        @{ Type = 'Modification'; Titre = 'Ce qui a été modifié' },
        @{ Type = 'Simulation'; Titre = 'Ce qui a été seulement simulé' }
    )
    $machine = [System.Environment]::MachineName
    $utilisateur = [System.Environment]::UserName
    if ($entrees.Count -gt 0) {
        $machine = [string] $entrees[0].machine
        $utilisateur = [string] $entrees[0].utilisateur
    }
    $date = Get-Date -Format 'dd/MM/yyyy HH:mm'
    # Actions réussies en partie : signalées en tête de « Ce qui a été modifié ».
    $partielles = @($entrees | Where-Object { $_.type -eq 'Modification' -and ([string] $_.resultat) -like 'Réussite partielle*' }).Count
    $avertissement = ''
    if ($partielles -gt 0) {
        $avertissement = "Attention : $partielles action(s) n'ont réussi qu'en partie. Ce qui n'a pas été fait est indiqué après « non fait »."
    }

    # Heure HH:mm:ss : ConvertFrom-Json renvoie une chaîne en 5.1, un DateTime en 7.
    $heureDe = {
        param($Valeur)
        if ($Valeur -is [datetime]) {
            return $Valeur.ToString('HH:mm:ss')
        }
        $texte = [string] $Valeur
        if ($texte.Length -ge 19) {
            return $texte.Substring(11, 8)
        }
        return $texte
    }

    if ($Format -eq 'Txt') {
        $lignes = New-Object -TypeName System.Collections.Generic.List[string]
        $lignes.Add('Journal d''intervention TechKnife')
        $lignes.Add("Machine : $machine - Utilisateur : $utilisateur")
        $lignes.Add("Session : $SessionId - Résumé établi le $date")
        foreach ($categorie in $categories) {
            $lignes.Add('')
            $lignes.Add($categorie.Titre)
            $lignes.Add(('-' * $categorie.Titre.Length))
            $selection = @($entrees | Where-Object { $_.type -eq $categorie.Type })
            if ($selection.Count -eq 0) {
                $lignes.Add('Rien.')
            }
            if ($categorie.Type -eq 'Modification' -and $avertissement) {
                $lignes.Add($avertissement)
            }
            foreach ($e in $selection) {
                $heure = & $heureDe $e.horodatage
                $lignes.Add("- $heure : $($e.action) - $($e.cible) - $($e.resultat) ($($e.module))")
            }
        }
        $contenu = ($lignes -join [System.Environment]::NewLine) + [System.Environment]::NewLine
        $sortie = Join-Path $OutputDirectory ('intervention-' + $SessionId + '.txt')
    }
    else {
        $enc = { param($Texte) [System.Net.WebUtility]::HtmlEncode([string] $Texte) }
        $sb = New-Object -TypeName System.Text.StringBuilder
        $null = $sb.AppendLine('<!DOCTYPE html>')
        $null = $sb.AppendLine('<html lang="fr"><head><meta charset="utf-8">')
        $null = $sb.AppendLine('<title>Journal d''intervention TechKnife</title>')
        $null = $sb.AppendLine('<style>body{font-family:Segoe UI,Arial,sans-serif;max-width:900px;margin:2em auto;color:#222}' +
            'h1{font-size:1.5em}h2{font-size:1.15em;border-bottom:1px solid #999;margin-top:1.6em}' +
            'table{border-collapse:collapse;width:100%}td,th{border:1px solid #ccc;padding:4px 8px;text-align:left}' +
            '.meta{color:#555}.partiel{color:#8a5a00}@media print{body{margin:0}}</style>')
        $null = $sb.AppendLine('</head><body>')
        $null = $sb.AppendLine('<h1>Journal d''intervention TechKnife</h1>')
        $null = $sb.AppendLine('<p class="meta">Machine : ' + (& $enc $machine) + ' - Utilisateur : ' + (& $enc $utilisateur) +
            '<br>Session : ' + (& $enc $SessionId) + ' - Résumé établi le ' + (& $enc $date) + '</p>')
        foreach ($categorie in $categories) {
            # Titres : constantes du code, sans donnée externe (HtmlEncode transformerait les accents en entités).
            $null = $sb.AppendLine('<h2>' + $categorie.Titre + '</h2>')
            $selection = @($entrees | Where-Object { $_.type -eq $categorie.Type })
            if ($selection.Count -eq 0) {
                $null = $sb.AppendLine('<p>Rien.</p>')
                continue
            }
            if ($categorie.Type -eq 'Modification' -and $avertissement) {
                $null = $sb.AppendLine('<p class="partiel"><strong>' + (& $enc $avertissement) + '</strong></p>')
            }
            $null = $sb.AppendLine('<table><tr><th>Heure</th><th>Action</th><th>Cible</th><th>Résultat</th><th>Module</th></tr>')
            foreach ($e in $selection) {
                $heure = & $heureDe $e.horodatage
                $null = $sb.AppendLine('<tr><td>' + (& $enc $heure) + '</td><td>' + (& $enc $e.action) + '</td><td>' +
                    (& $enc $e.cible) + '</td><td>' + (& $enc $e.resultat) + '</td><td>' + (& $enc $e.module) + '</td></tr>')
            }
            $null = $sb.AppendLine('</table>')
        }
        $null = $sb.AppendLine('</body></html>')
        $contenu = $sb.ToString()
        $sortie = Join-Path $OutputDirectory ('intervention-' + $SessionId + '.html')
    }

    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $OutputDirectory -Force
    }
    # UTF-8 avec BOM : affichage correct des accents dans les éditeurs Windows anciens.
    $utf8AvecBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
    [System.IO.File]::WriteAllText($sortie, $contenu, $utf8AvecBom)
    return (Get-Item -LiteralPath $sortie)
}

function Get-TKModuleInfo {
    <#
    .SYNOPSIS
        Lit l'en-tête .TOOLKIT d'un module TechKnife (.ps1 ou .sh).
    .DESCRIPTION
        L'en-tête est un bloc de lignes « # Clé: valeur » entre « # .TOOLKIT » et
        « # .ENDTOOLKIT », dans les 30 premières lignes, hors bloc de commentaire multiligne.
        Name, Category et Platform sont obligatoires. Level vaut N1 ou N2 (N2 par défaut),
        Platform vaut Windows, Linux ou All. RequiresAdmin et ModifiesSystem valent
        true ou false ; par prudence, un ModifiesSystem absent est considéré comme vrai.
        QuickScan (facultatif) vaut Server pour un diagnostic en lecture seule à ajouter au
        bilan rapide sur un Windows Server ; toute autre valeur est ignorée.
        En cas d'en-tête absent, incomplet ou invalide, ou de fichier illisible, la
        fonction renvoie $null et écrit un avertissement dans le journal.
    .PARAMETER Path
        Chemin du fichier de module.
    .OUTPUTS
        Objet TechKnife.ModuleInfo : Id, Name, Category, Level, Platform, RequiresAdmin,
        ModifiesSystem, QuickScan, Description, Path, Type (PowerShell ou Bash).
    .EXAMPLE
        Get-TKModuleInfo -Path .\modules\diagnostic\Get-TKSystemInfo.ps1
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    $rejeter = {
        param([string] $Raison)
        Write-TKLog -Level Warning -NoConsole -Message "Module ignoré ($Path) : $Raison"
    }

    try {
        $lignes = @(Get-Content -LiteralPath $Path -TotalCount 30 -Encoding UTF8 -ErrorAction Stop)
    }
    catch {
        & $rejeter "fichier illisible ($($_.Exception.Message))"
        return $null
    }

    $champs = @{}
    $dansBloc = $false
    $debut = $false
    $fin = $false
    foreach ($brute in $lignes) {
        $ligne = ([string] $brute).Trim()
        if ($dansBloc) {
            if ($ligne.Contains('#>')) {
                $dansBloc = $false
            }
            continue
        }
        if ($ligne.StartsWith('<#')) {
            if (-not $ligne.Substring(2).Contains('#>')) {
                $dansBloc = $true
            }
            continue
        }
        if (-not $debut) {
            if ($ligne -match '^#\s*\.TOOLKIT\s*$') {
                $debut = $true
            }
            continue
        }
        if ($ligne -match '^#\s*\.ENDTOOLKIT\s*$') {
            $fin = $true
            break
        }
        if ($ligne -match '^#\s*([A-Za-z]+)\s*:\s*(.*)$') {
            $champs[$Matches[1]] = $Matches[2].Trim()
        }
    }

    if (-not ($debut -and $fin)) {
        & $rejeter 'en-tête .TOOLKIT absent des 30 premières lignes'
        return $null
    }
    foreach ($obligatoire in @('Name', 'Category', 'Platform')) {
        if (-not $champs[$obligatoire]) {
            & $rejeter "champ obligatoire manquant : $obligatoire"
            return $null
        }
    }

    $niveau = 'N2'
    if ($champs['Level']) {
        $niveau = $champs['Level'].ToUpperInvariant()
    }
    if (@('N1', 'N2') -notcontains $niveau) {
        & $rejeter "Level invalide : $($champs['Level']) (attendu N1 ou N2)"
        return $null
    }

    $plateforme = $null
    foreach ($valide in @('Windows', 'Linux', 'All')) {
        if ($champs['Platform'] -eq $valide) {
            $plateforme = $valide
        }
    }
    if (-not $plateforme) {
        & $rejeter "Platform invalide : $($champs['Platform']) (attendu Windows, Linux ou All)"
        return $null
    }

    $booleens = @{ RequiresAdmin = $false; ModifiesSystem = $true }
    foreach ($cle in @('RequiresAdmin', 'ModifiesSystem')) {
        $valeur = $champs[$cle]
        if (-not $valeur) {
            continue
        }
        if ($valeur -eq 'true') {
            $booleens[$cle] = $true
        }
        elseif ($valeur -eq 'false') {
            $booleens[$cle] = $false
        }
        else {
            & $rejeter "$cle invalide : $valeur (attendu true ou false)"
            return $null
        }
    }

    $type = 'PowerShell'
    if ([System.IO.Path]::GetExtension($Path) -eq '.sh') {
        $type = 'Bash'
    }

    $bilan = ''
    if ($champs['QuickScan'] -eq 'Server') {
        $bilan = 'Server'
    }

    return [pscustomobject]@{
        PSTypeName     = 'TechKnife.ModuleInfo'
        Id             = [System.IO.Path]::GetFileNameWithoutExtension($Path)
        Name           = $champs['Name']
        Category       = $champs['Category']
        Level          = $niveau
        Platform       = $plateforme
        RequiresAdmin  = [bool] $booleens['RequiresAdmin']
        ModifiesSystem = [bool] $booleens['ModifiesSystem']
        QuickScan      = $bilan
        Description    = [string] $champs['Description']
        Path           = $Path
        Type           = $type
    }
}

function Get-TKModules {
    <#
    .SYNOPSIS
        Découvre les modules TechKnife disponibles pour une plateforme.
    .DESCRIPTION
        Parcourt récursivement <Root>/modules à la recherche de fichiers .ps1 et .sh,
        lit leur en-tête .TOOLKIT, garde ceux de la plateforme demandée (ou « All »)
        et les trie par catégorie puis par nom. Un fichier illisible ou sans en-tête
        valide est ignoré (avertissement dans le journal) sans arrêter la découverte.
    .PARAMETER Root
        Dossier de TechKnife (celui qui contient modules/).
    .PARAMETER Platform
        Windows ou Linux. Par défaut : la plateforme courante.
    .OUTPUTS
        Objets TechKnife.ModuleInfo (voir Get-TKModuleInfo).
    .EXAMPLE
        Get-TKModules -Root $PSScriptRoot -Platform Windows
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Nom imposé par la spécification du socle : la fonction renvoie la liste des modules.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root,

        [ValidateSet('Windows', 'Linux')]
        [string] $Platform
    )

    if (-not $Platform) {
        $Platform = 'Linux'
        if (Test-TKIsWindows) {
            $Platform = 'Windows'
        }
    }

    $dossierModules = Join-Path $Root 'modules'
    if (-not (Test-Path -LiteralPath $dossierModules -PathType Container)) {
        Write-TKLog -Level Warning -NoConsole -Message "Dossier des modules introuvable : $dossierModules"
        return
    }

    $fichiers = @(Get-ChildItem -LiteralPath $dossierModules -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { @('.ps1', '.sh') -contains $_.Extension.ToLowerInvariant() })

    $modules = @()
    foreach ($fichier in $fichiers) {
        $info = Get-TKModuleInfo -Path $fichier.FullName
        if ($info -and ($info.Platform -eq $Platform -or $info.Platform -eq 'All')) {
            $modules += $info
        }
    }
    # Les corrections viennent après les autres catégories : on diagnostique d'abord.
    $modules | Sort-Object -Property { $_.Category -eq 'Correction' }, Category, Name
}

function Test-TKInteractive {
    <#
    .SYNOPSIS
        Indique si la session peut poser une question à l'utilisateur.
    .DESCRIPTION
        Renvoie $false si la session n'est pas interactive (service, tâche planifiée),
        si PowerShell a été lancé avec -NonInteractive ou si l'entrée est redirigée.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (-not (Test-TKInteractive)) { return }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not [System.Environment]::UserInteractive) {
        return $false
    }
    foreach ($argument in [System.Environment]::GetCommandLineArgs()) {
        if ($argument -match '^-noni') {
            return $false
        }
    }
    try {
        if ([System.Console]::IsInputRedirected) {
            return $false
        }
    }
    catch {
        Write-Verbose -Message "État de la console illisible : $($_.Exception.Message)"
    }
    return $true
}

function Read-TKHost {
    <#
    .SYNOPSIS
        Pose une question dans la console et renvoie la réponse.
    .DESCRIPTION
        Simple enveloppe de Read-Host, pour pouvoir la remplacer (mock) dans les tests.
    .PARAMETER Prompt
        Question affichée.
    .OUTPUTS
        System.String
    .EXAMPLE
        $reponse = Read-TKHost -Prompt 'Continuer ? (o/N)'
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Prompt
    )

    return (Read-Host -Prompt $Prompt)
}

function Confirm-TKAction {
    <#
    .SYNOPSIS
        Demande une confirmation explicite avant une action.
    .DESCRIPTION
        Accepte o, oui, y ou yes (sans tenir compte de la casse) ; toute autre réponse,
        y compris une réponse vide, vaut refus. Avec -Force, renvoie $true sans rien
        demander. En session non interactive sans -Force, renvoie $false sans attendre.
    .PARAMETER Message
        Question posée au technicien.
    .PARAMETER Force
        Confirme sans poser la question.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (Confirm-TKAction -Message 'Vider le cache DNS ?') { Clear-DnsClientCache }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Message,

        [switch] $Force
    )

    if ($Force) {
        return $true
    }
    if (-not (Test-TKInteractive)) {
        Write-TKLog -Level Warning -Message "Confirmation impossible (session non interactive) : action refusée. $Message"
        return $false
    }
    $reponse = [string] (Read-TKHost -Prompt "$Message (o/N)")
    return (@('o', 'oui', 'y', 'yes') -contains $reponse.Trim().ToLowerInvariant())
}

function Invoke-TKAction {
    <#
    .SYNOPSIS
        Exécute une action qui modifie le système, protégée par simulation et confirmation.
    .DESCRIPTION
        Avec -DryRun : n'exécute jamais le script, écrit une entrée « Simulation » dans le
        journal d'intervention. Sinon : demande confirmation (sauf -Force), exécute le
        script dans un try/catch (les erreurs non bloquantes comptent comme des échecs)
        et écrit une entrée « Modification » avec le résultat.
    .PARAMETER Description
        Ce que fait l'action, en français (ex. « Vider le cache DNS »).
    .PARAMETER ScriptBlock
        Le code qui modifie le système.
    .PARAMETER Cible
        Sur quoi porte l'action (ex. « Client DNS »), pour le journal d'intervention.
    .PARAMETER ArgumentList
        Arguments transmis au script.
    .PARAMETER DryRun
        Mode simulation : rien n'est exécuté.
    .PARAMETER Force
        Exécute sans demander de confirmation.
    .OUTPUTS
        Objet : Description, Executed, Success, Status, Error, Summary, Detail.
        Status : Simulé, Annulé, Réussi, Partiel ou Échec. Summary est la phrase de bilan du
        script, s'il renvoie un objet avec une propriété « Resume » ; elle est journalisée.
        Réussite partielle : le script renvoie aussi une propriété « Partiel » qui dit ce qui
        n'a pas pu être fait. Success reste vrai (la suite peut continuer), Status vaut
        « Partiel », Detail reprend ce texte, et le journal écrit « Réussite partielle ».
    .EXAMPLE
        Invoke-TKAction -Description 'Vider le cache DNS' -Cible 'Client DNS' -ScriptBlock { Clear-DnsClientCache } -DryRun
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Description,

        [Parameter(Mandatory = $true)]
        [scriptblock] $ScriptBlock,

        [object[]] $ArgumentList = @(),

        [string] $Cible = '',

        [switch] $DryRun,

        [switch] $Force
    )

    $resultat = [pscustomobject]@{
        Description = $Description
        Executed    = $false
        Success     = $false
        Status      = 'Échec'
        Error       = $null
        Summary     = ''
        Detail      = ''
    }

    if ($DryRun) {
        Write-TKLog -Level Info -Message "[SIMULATION] $Description : rien n'est exécuté."
        Write-TKIntervention -Action $Description -Cible $Cible -Type Simulation -Resultat 'Non exécuté (simulation)'
        $resultat.Success = $true
        $resultat.Status = 'Simulé'
        return $resultat
    }

    if (-not (Confirm-TKAction -Message "Confirmer : $Description ?" -Force:$Force)) {
        Write-TKLog -Level Info -Message "Action annulée : $Description"
        $resultat.Error = 'Action annulée par l''utilisateur.'
        $resultat.Status = 'Annulé'
        return $resultat
    }

    $resultat.Executed = $true
    try {
        # 2>&1 : les erreurs non bloquantes du script sont récupérées au lieu d'être ignorées.
        $flux = @(& $ScriptBlock @ArgumentList 2>&1)
        $erreurs = @($flux | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] })
        if ($erreurs.Count -gt 0) {
            $resultat.Error = $erreurs[0].Exception.Message
        }
        else {
            $resultat.Success = $true
            $resultat.Status = 'Réussi'
            $bilan = @($flux | Where-Object {
                    $_ -is [pscustomobject] -and ($_.PSObject.Properties['Resume'] -or $_.PSObject.Properties['Partiel'])
                }) | Select-Object -Last 1
            if ($bilan) {
                if ($bilan.PSObject.Properties['Resume']) {
                    $resultat.Summary = [string] $bilan.Resume
                }
                if ($bilan.PSObject.Properties['Partiel'] -and [string] $bilan.Partiel) {
                    $resultat.Status = 'Partiel'
                    $resultat.Detail = [string] $bilan.Partiel
                }
            }
        }
    }
    catch {
        $resultat.Error = $_.Exception.Message
    }

    if ($resultat.Status -eq 'Partiel') {
        $texte = 'Réussite partielle'
        if ($resultat.Summary) {
            $texte += " : $($resultat.Summary)"
        }
        $texte += " - non fait : $($resultat.Detail)"
        Write-TKLog -Level Warning -Message "$Description : $($texte.Substring(0, 1).ToLowerInvariant() + $texte.Substring(1))."
        Write-TKIntervention -Action $Description -Cible $Cible -Type Modification -Resultat $texte
    }
    elseif ($resultat.Success) {
        $texte = 'Réussi'
        if ($resultat.Summary) {
            $texte = "Réussi : $($resultat.Summary)"
        }
        Write-TKLog -Level Success -Message "$Description : $($texte.Substring(0, 1).ToLowerInvariant() + $texte.Substring(1))."
        Write-TKIntervention -Action $Description -Cible $Cible -Type Modification -Resultat $texte
    }
    else {
        Write-TKLog -Level Error -Message "$Description : échec ($($resultat.Error))"
        Write-TKIntervention -Action $Description -Cible $Cible -Type Modification -Resultat ('Échec : ' + $resultat.Error)
    }
    return $resultat
}

function New-TKReport {
    <#
    .SYNOPSIS
        Produit un rapport TechKnife en HTML autonome et/ou en texte.
    .DESCRIPTION
        Chaque section est une table de hachage @{ Title; Summary; Data; Status } :
        Summary est une phrase compréhensible par un dirigeant de PME ; Data peut être
        un texte, un dictionnaire (tableau clé/valeur), un objet ou une liste d'objets
        (tableau) ; Status vaut OK, Attention ou Critique.
        Le HTML est sobre et imprimable : CSS intégré, aucun JavaScript ni ressource
        externe, toutes les valeurs échappées. L'en-tête indique la machine, la date,
        la version de TechKnife et la session ; le pied de page renvoie vers le journal
        d'intervention. Les noms de fichiers sont compatibles FAT32.
    .PARAMETER Title
        Titre du rapport.
    .PARAMETER Sections
        Tableau de sections (voir la description).
    .PARAMETER Checks
        Liste de vérifications (New-TKCheck). Le rapport commence alors par un résumé pour
        le dirigeant, puis les points critiques, les points à surveiller et le détail.
    .PARAMETER Format
        Html, Txt ou Both.
    .PARAMETER OutputDirectory
        Dossier de sortie. Par défaut : le dossier des rapports de la session.
    .OUTPUTS
        System.IO.FileInfo pour chaque fichier créé.
    .EXAMPLE
        New-TKReport -Title 'Fiche système' -Sections $sections -Format Both
    #>
    [CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = 'Sections')]
    [OutputType([System.IO.FileInfo])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Title,

        [Parameter(Mandatory = $true, ParameterSetName = 'Sections')]
        [hashtable[]] $Sections,

        [Parameter(Mandatory = $true, ParameterSetName = 'Checks')]
        [AllowEmptyCollection()]
        [object[]] $Checks,

        [ValidateSet('Html', 'Txt', 'Both')]
        [string] $Format = 'Html',

        [string] $OutputDirectory
    )

    $statuts = @{
        OK        = @{ Classe = 'ok'; Libelle = 'OK' }
        Attention = @{ Classe = 'attention'; Libelle = 'ATTENTION' }
        Critique  = @{ Classe = 'critique'; Libelle = 'CRITIQUE' }
    }
    $avecChecks = $PSCmdlet.ParameterSetName -eq 'Checks'
    if ($avecChecks) {
        $Sections = @()
    }
    foreach ($section in $Sections) {
        if (-not $section.Title) {
            throw 'Section sans Title.'
        }
        if (-not $section.Status -or -not $statuts.ContainsKey([string] $section.Status)) {
            throw "Status invalide pour la section « $($section.Title) » : « $($section.Status) » (attendu OK, Attention ou Critique)."
        }
    }

    if (-not $OutputDirectory) {
        if (-not $script:TKEnvironnement) {
            throw 'Dossier de sortie inconnu : initialisez l''environnement (Initialize-TKEnvironment) ou précisez -OutputDirectory.'
        }
        $OutputDirectory = $script:TKEnvironnement.ReportDir
    }
    if (-not $PSCmdlet.ShouldProcess($OutputDirectory, "Créer le rapport « $Title »")) {
        return
    }
    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $OutputDirectory -Force
    }

    $session = $null
    if ($script:TKEnvironnement) {
        $session = $script:TKEnvironnement.SessionId
    }
    $suffixe = $session
    if (-not $suffixe) {
        $suffixe = Get-Date -Format 'yyyyMMdd-HHmmss'
    }

    # Nom de fichier FAT32 : sans accents, minuscules, lettres, chiffres et tirets seulement.
    $decompose = $Title.Normalize([System.Text.NormalizationForm]::FormD)
    $sansAccents = -join ($decompose.ToCharArray() | Where-Object {
            [System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark
        })
    $slug = ($sansAccents.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($slug.Length -gt 50) {
        $slug = $slug.Substring(0, 50).Trim('-')
    }
    if (-not $slug) {
        $slug = 'rapport'
    }
    $base = 'rapport-' + $slug + '-' + $suffixe

    $machine = [System.Environment]::MachineName
    $date = Get-Date -Format 'dd/MM/yyyy HH:mm'
    $version = $script:TKVersion
    $sessionAffichee = $session
    if (-not $sessionAffichee) {
        $sessionAffichee = '(aucune)'
    }

    # Convertit Data en lignes de tableau : @{ Colonnes = @(...); Lignes = @(@(...)) } ou un texte.
    $normaliser = {
        param($Donnees)
        if ($null -eq $Donnees) {
            return $null
        }
        if ($Donnees -is [string] -or $Donnees -is [System.ValueType]) {
            return [string] $Donnees
        }
        if ($Donnees -is [System.Collections.IDictionary]) {
            $lignes = @()
            foreach ($cle in $Donnees.Keys) {
                $lignes += , @([string] $cle, [string] $Donnees[$cle])
            }
            return @{ Colonnes = @('Élément', 'Valeur'); Lignes = $lignes; Cle = $true }
        }
        $elements = @($Donnees)
        if ($elements.Count -eq 0) {
            return $null
        }
        $premier = $elements[0]
        if ($premier -is [string] -or $premier -is [System.ValueType]) {
            return @{ Colonnes = @('Valeur'); Lignes = @($elements | ForEach-Object { , @([string] $_) }); Cle = $false }
        }
        $colonnes = @($premier.PSObject.Properties | ForEach-Object { $_.Name })
        $lignes = @()
        foreach ($element in $elements) {
            $valeurs = @()
            foreach ($colonne in $colonnes) {
                $valeurs += [string] $element.$colonne
            }
            $lignes += , $valeurs
        }
        return @{ Colonnes = $colonnes; Lignes = $lignes; Cle = $false }
    }

    $comptes = @{ OK = 0; Attention = 0; Critique = 0 }
    foreach ($section in $Sections) {
        $comptes[[string] $section.Status]++
    }
    $bilan = "$($comptes.OK) OK, $($comptes.Attention) à surveiller, $($comptes.Critique) critique(s)"
    if ($avecChecks) {
        $bilan = Format-TKCheckSummary -Checks $Checks
        $resumeDirigeant = Get-TKExecutiveSummary -Checks $Checks
        $plusieursModules = (@($Checks | ForEach-Object { $_.Module } | Where-Object { $_ } | Select-Object -Unique).Count -gt 1)
        $critiques = @($Checks | Where-Object { $_.Status -eq 'Critique' })
        $aSurveiller = @($Checks | Where-Object { $_.Status -eq 'Attention' })
    }
    $utf8AvecBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
    $fichiers = @()

    if ($Format -eq 'Html' -or $Format -eq 'Both') {
        $enc = { param($Texte) [System.Net.WebUtility]::HtmlEncode([string] $Texte) }
        $sb = New-Object -TypeName System.Text.StringBuilder
        $null = $sb.AppendLine('<!DOCTYPE html>')
        $null = $sb.AppendLine('<html lang="fr"><head><meta charset="utf-8">')
        $null = $sb.AppendLine('<title>' + (& $enc $Title) + '</title>')
        $null = $sb.AppendLine('<style>' +
            'body{font-family:Segoe UI,Arial,sans-serif;max-width:960px;margin:2em auto;color:#222;line-height:1.4}' +
            'header{border-bottom:2px solid #333;margin-bottom:1em}h1{font-size:1.6em;margin:.2em 0}' +
            '.meta{color:#555;font-size:.9em}section{margin:1.2em 0;page-break-inside:avoid}' +
            'h2{font-size:1.2em;margin:.2em 0}.resume{font-weight:600}' +
            'table{border-collapse:collapse;width:100%;margin:.4em 0}td,th{border:1px solid #ccc;padding:4px 8px;text-align:left;vertical-align:top}' +
            'th{background:#f2f2f2}.statut{display:inline-block;padding:1px 8px;border:1px solid;border-radius:3px;font-size:.85em;font-weight:700}' +
            '.ok{color:#1e6b1e}.attention{color:#8a5a00}.critique{color:#a01818}.info{color:#0b5f73}.nonverifie{color:#666}' +
            '.dirigeant{border:2px solid #333;padding:.4em 1em;background:#fafafa}.verif{border-left:4px solid #ccc;padding-left:.8em}' +
            'footer{border-top:1px solid #999;margin-top:2em;padding-top:.5em;color:#555;font-size:.9em}' +
            '@media print{body{margin:0;max-width:none}}' +
            '</style>')
        $null = $sb.AppendLine('</head><body>')
        $null = $sb.AppendLine('<header><h1>' + (& $enc $Title) + '</h1>')
        $null = $sb.AppendLine('<p class="meta">Machine : ' + (& $enc $machine) + ' - Date : ' + (& $enc $date) +
            ' - TechKnife ' + (& $enc $version) + ' - Session : ' + (& $enc $sessionAffichee) + '</p>')
        $null = $sb.AppendLine('<p>Bilan : ' + (& $enc $bilan) + '.</p></header>')
        if ($avecChecks) {
            # Bloc complet d'une vérification : statut, nom, constat, pourquoi, que faire, données.
            $blocVerif = {
                param($Check)
                $st = $script:TKStatuts[[string] $Check.Status]
                $null = $sb.AppendLine('<div class="verif"><h3><span class="statut ' + $st.Classe + '">' + $st.Libelle + '</span> ' +
                    (& $enc $Check.Name) + '</h3>')
                $null = $sb.AppendLine('<p class="resume">' + (& $enc $Check.Finding) + '</p>')
                if ($Check.Explanation) {
                    $null = $sb.AppendLine('<p><strong>Pourquoi :</strong> ' + (& $enc $Check.Explanation) + '</p>')
                }
                $conseils = @($Check.Advice | Where-Object { $_ })
                if ($conseils.Count -gt 0) {
                    $null = $sb.Append('<p><strong>Que faire :</strong></p><ol>')
                    foreach ($conseil in $conseils) {
                        $null = $sb.Append('<li>' + (& $enc $conseil) + '</li>')
                    }
                    $null = $sb.AppendLine('</ol>')
                }
                $donneesVerif = & $normaliser $Check.Data
                if ($donneesVerif -is [string]) {
                    $null = $sb.AppendLine('<p>' + (& $enc $donneesVerif) + '</p>')
                }
                elseif ($donneesVerif) {
                    $null = $sb.Append('<table><tr>')
                    foreach ($colonne in $donneesVerif.Colonnes) {
                        $null = $sb.Append('<th>' + (& $enc $colonne) + '</th>')
                    }
                    $null = $sb.AppendLine('</tr>')
                    foreach ($ligne in $donneesVerif.Lignes) {
                        $null = $sb.Append('<tr>')
                        foreach ($valeur in $ligne) {
                            $null = $sb.Append('<td>' + (& $enc $valeur) + '</td>')
                        }
                        $null = $sb.AppendLine('</tr>')
                    }
                    $null = $sb.AppendLine('</table>')
                }
                if ($Check.Reference) {
                    $null = $sb.AppendLine('<p class="meta">Référence : ' + (& $enc $Check.Reference) + '</p>')
                }
                $null = $sb.AppendLine('</div>')
            }
            # Phrase construite par TechKnife (nombres et texte constant) : pas d'encodage, accents lisibles.
            $null = $sb.AppendLine('<section class="dirigeant"><h2>Résumé pour le dirigeant</h2><p>' + $resumeDirigeant + '</p></section>')
            foreach ($groupe in @(@{ Titre = 'Points critiques'; Liste = $critiques }, @{ Titre = 'Points à surveiller'; Liste = $aSurveiller })) {
                if ($groupe.Liste.Count -eq 0) {
                    continue
                }
                $null = $sb.AppendLine('<section><h2>' + $groupe.Titre + '</h2>')
                foreach ($c in $groupe.Liste) {
                    & $blocVerif $c
                }
                $null = $sb.AppendLine('</section>')
            }
            $null = $sb.AppendLine('<section><h2>Détail des vérifications</h2>')
            # Rapport qui réunit plusieurs modules (bilan rapide) : colonne Module en plus.
            $colonneModule = ''
            if ($plusieursModules) {
                $colonneModule = '<th>Module</th>'
            }
            $null = $sb.AppendLine('<table><tr><th>Statut</th>' + $colonneModule + '<th>Catégorie</th><th>Vérification</th><th>Constat</th></tr>')
            foreach ($c in $Checks) {
                $st = $script:TKStatuts[[string] $c.Status]
                $celluleModule = ''
                if ($plusieursModules) {
                    $celluleModule = '<td>' + (& $enc $c.Module) + '</td>'
                }
                $null = $sb.AppendLine('<tr><td><span class="statut ' + $st.Classe + '">' + $st.Libelle + '</span></td>' + $celluleModule + '<td>' +
                    (& $enc $c.Category) + '</td><td>' + (& $enc $c.Name) + '</td><td>' + (& $enc $c.Finding) + '</td></tr>')
            }
            $null = $sb.AppendLine('</table>')
            foreach ($c in @($Checks | Where-Object { $_.Status -eq 'Info' -or $_.Status -eq 'NonVerifie' })) {
                & $blocVerif $c
            }
            $null = $sb.AppendLine('</section>')
        }
        foreach ($section in $Sections) {
            $statut = $statuts[[string] $section.Status]
            $null = $sb.AppendLine('<section>')
            $null = $sb.AppendLine('<h2><span class="statut ' + $statut.Classe + '">' + $statut.Libelle + '</span> ' + (& $enc $section.Title) + '</h2>')
            if ($section.Summary) {
                $null = $sb.AppendLine('<p class="resume">' + (& $enc $section.Summary) + '</p>')
            }
            $donnees = & $normaliser $section.Data
            if ($donnees -is [string]) {
                $null = $sb.AppendLine('<p>' + (& $enc $donnees) + '</p>')
            }
            elseif ($donnees) {
                $null = $sb.Append('<table><tr>')
                foreach ($colonne in $donnees.Colonnes) {
                    $null = $sb.Append('<th>' + (& $enc $colonne) + '</th>')
                }
                $null = $sb.AppendLine('</tr>')
                foreach ($ligne in $donnees.Lignes) {
                    $null = $sb.Append('<tr>')
                    foreach ($valeur in $ligne) {
                        $null = $sb.Append('<td>' + (& $enc $valeur) + '</td>')
                    }
                    $null = $sb.AppendLine('</tr>')
                }
                $null = $sb.AppendLine('</table>')
            }
            $null = $sb.AppendLine('</section>')
        }
        if ($session) {
            $journal = 'intervention-' + $session + '.html'
            $null = $sb.AppendLine('<footer>Ce qui a été consulté, modifié ou simulé pendant cette session : voir le journal d''intervention <a href="' +
                (& $enc $journal) + '">' + (& $enc $journal) + '</a> (même dossier).</footer>')
        }
        else {
            $null = $sb.AppendLine('<footer>Journal d''intervention : non disponible (session non initialisée).</footer>')
        }
        $null = $sb.AppendLine('</body></html>')
        $cheminHtml = Join-Path $OutputDirectory ($base + '.html')
        [System.IO.File]::WriteAllText($cheminHtml, $sb.ToString(), $utf8AvecBom)
        $fichiers += Get-Item -LiteralPath $cheminHtml
    }

    if ($Format -eq 'Txt' -or $Format -eq 'Both') {
        $lignesTxt = New-Object -TypeName System.Collections.Generic.List[string]
        $lignesTxt.Add($Title)
        $lignesTxt.Add(('=' * $Title.Length))
        $lignesTxt.Add("Machine : $machine - Date : $date - TechKnife $version - Session : $sessionAffichee")
        $lignesTxt.Add("Bilan : $bilan.")
        if ($avecChecks) {
            $lignesTxt.Add('')
            $lignesTxt.Add('Résumé : ' + $resumeDirigeant)
            $texteVerif = {
                param($Check)
                $st = $script:TKStatuts[[string] $Check.Status]
                $lignesTxt.Add('')
                $lignesTxt.Add('[' + $st.Libelle + '] ' + $Check.Name + ' : ' + $Check.Finding)
                if ($Check.Explanation) {
                    $lignesTxt.Add('  Pourquoi : ' + $Check.Explanation)
                }
                $n = 0
                foreach ($conseil in @($Check.Advice | Where-Object { $_ })) {
                    $n++
                    $lignesTxt.Add('  ' + $n + '. ' + $conseil)
                }
            }
            foreach ($groupe in @(@{ Titre = 'POINTS CRITIQUES'; Liste = $critiques }, @{ Titre = 'POINTS À SURVEILLER'; Liste = $aSurveiller })) {
                if ($groupe.Liste.Count -eq 0) {
                    continue
                }
                $lignesTxt.Add('')
                $lignesTxt.Add($groupe.Titre)
                foreach ($c in $groupe.Liste) {
                    & $texteVerif $c
                }
            }
            $lignesTxt.Add('')
            $lignesTxt.Add('DÉTAIL DES VÉRIFICATIONS')
            foreach ($c in $Checks) {
                $origine = $c.Category
                if ($plusieursModules) {
                    $origine = "$($c.Module) - $($c.Category)"
                }
                $lignesTxt.Add('  ' + (Format-TKCheckLine -Check $c) + ' (' + $origine + ')')
            }
        }
        foreach ($section in $Sections) {
            $statut = $statuts[[string] $section.Status]
            $lignesTxt.Add('')
            $lignesTxt.Add('[' + $statut.Libelle + '] ' + $section.Title)
            if ($section.Summary) {
                $lignesTxt.Add([string] $section.Summary)
            }
            $donnees = & $normaliser $section.Data
            if ($donnees -is [string]) {
                $lignesTxt.Add('  ' + $donnees)
            }
            elseif ($donnees -and $donnees.Cle) {
                foreach ($ligne in $donnees.Lignes) {
                    $lignesTxt.Add('  ' + $ligne[0] + ' : ' + $ligne[1])
                }
            }
            elseif ($donnees) {
                $lignesTxt.Add('  ' + ($donnees.Colonnes -join ' | '))
                foreach ($ligne in $donnees.Lignes) {
                    $lignesTxt.Add('  ' + ($ligne -join ' | '))
                }
            }
        }
        $lignesTxt.Add('')
        if ($session) {
            $lignesTxt.Add("Journal d'intervention : intervention-$session.txt ou .html (même dossier).")
        }
        $cheminTxt = Join-Path $OutputDirectory ($base + '.txt')
        [System.IO.File]::WriteAllText($cheminTxt, (($lignesTxt -join [System.Environment]::NewLine) + [System.Environment]::NewLine), $utf8AvecBom)
        $fichiers += Get-Item -LiteralPath $cheminTxt
    }

    return $fichiers
}

function Get-TKVersion {
    <#
    .SYNOPSIS
        Renvoie la version de TechKnife.
    .OUTPUTS
        System.String
    .EXAMPLE
        "TechKnife $(Get-TKVersion)"
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    return $script:TKVersion
}

function Open-TKPath {
    <#
    .SYNOPSIS
        Ouvre un dossier ou un rapport avec l'application par défaut (Explorateur ou
        navigateur sous Windows, xdg-open en session graphique Linux) ; sinon affiche
        seulement son chemin. Action demandée par le technicien, rien n'est modifié.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )

    if (Test-TKIsWindows) {
        Invoke-Item -LiteralPath $Path
        return
    }
    $xdg = Get-Command -Name xdg-open -CommandType Application -ErrorAction SilentlyContinue
    if ($xdg -and ($env:DISPLAY -or $env:WAYLAND_DISPLAY)) {
        $null = Start-Process -FilePath $xdg[0].Source -ArgumentList @('"' + $Path + '"')
        return
    }
    Write-TKConsole -Message "Ouvrez ce fichier ou ce dossier : $Path"
}

function Invoke-TKFallbackCleanup {
    <#
    .SYNOPSIS
        Fin de session : propose d'ouvrir puis de supprimer le dossier de repli.
    .DESCRIPTION
        Uniquement si la session s'est repliée dans le dossier temporaire (clé en lecture
        seule) : affiche le chemin, propose d'ouvrir le dossier pour copier les rapports,
        puis propose sa suppression, avec confirmation. Rien n'est supprimé quand on
        travaille sur la clé. Garde-fous : seul un dossier TechKnife (ou TechKnife-<uid>)
        placé directement dans le dossier temporaire, et qui n'est pas un lien, est supprimé.
    .PARAMETER Environnement
        Environnement de la session (Initialize-TKEnvironment).
    .OUTPUTS
        $true si le dossier a été supprimé, sinon $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        $Environnement
    )

    if (-not $Environnement.IsFallback) {
        return $false
    }
    $dossier = [string] $Environnement.Root
    Write-TKConsole -Level Warning -Message ("Journaux et rapports de cette session : $dossier " +
        '(dossier temporaire, la clé était en lecture seule).')
    if (Confirm-TKAction -Message 'Ouvrir ce dossier pour copier les rapports ?') {
        Open-TKPath -Path $dossier
    }

    $temp = $env:TEMP
    if (-not (Test-TKIsWindows)) {
        $temp = $env:TMPDIR
        if (-not $temp) {
            $temp = '/tmp'
        }
    }
    $parent = ''
    $element = Get-Item -LiteralPath $dossier -Force -ErrorAction SilentlyContinue
    if ($element) {
        $parent = $element.Parent.FullName.TrimEnd('\', '/')
    }
    $tempNormalise = ''
    if ($temp -and (Test-Path -LiteralPath $temp -PathType Container)) {
        $tempNormalise = (Get-Item -LiteralPath $temp -Force).FullName.TrimEnd('\', '/')
    }
    $sur = $element -and $element.PSIsContainer -and
        -not ($element.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and
        $tempNormalise -and $parent -eq $tempNormalise -and
        $element.Name -match '^TechKnife(-(\d+|inconnu))?$'
    if (-not $sur) {
        Write-Warning -Message "Suppression refusée : $dossier n'est pas un dossier de repli TechKnife."
        return $false
    }
    if (-not (Confirm-TKAction -Message "Supprimer ce dossier et tout son contenu ($dossier) ?")) {
        return $false
    }
    # Plus aucun journal n'est écrit ensuite : le dossier des journaux disparaît.
    Remove-Item -LiteralPath $dossier -Recurse -Force
    Write-TKConsole -Level Success -Message "Dossier de repli supprimé : $dossier"
    return $true
}

function Get-TKPendingReboot {
    <#
    .SYNOPSIS
        Indique pourquoi Windows attend un redémarrage (lecture seule du registre et de SCCM).
    .DESCRIPTION
        Renvoie la liste des sources trouvées (vide si aucun redémarrage n'est attendu) :
          CBS          : composants Windows (Component Based Servicing\RebootPending)
          WindowsUpdate : Windows Update (Auto Update\RebootRequired)
          FileRename   : fichiers à remplacer au démarrage (PendingFileRenameOperations),
                         souvent laissés par un simple programme d'installation
          SCCM         : client Configuration Manager, s'il est installé
        Hors Windows : liste vide.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    if (-not (Test-TKIsWindows)) {
        return @()
    }
    $sources = @()
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
        $sources += 'CBS'
    }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $sources += 'WindowsUpdate'
    }
    $renommages = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations' -ErrorAction SilentlyContinue
    if ($renommages -and @($renommages.PendingFileRenameOperations | Where-Object { $_ }).Count -gt 0) {
        $sources += 'FileRename'
    }
    try {
        $sccm = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending' -ErrorAction Stop
        if ($sccm -and ($sccm.RebootPending -or $sccm.IsHardRebootPending)) {
            $sources += 'SCCM'
        }
    }
    catch {
        Write-TKLog -Level Debug -Message "Client SCCM absent ou illisible : $($_.Exception.Message)" -NoConsole
    }
    return $sources
}

function Get-TKBitLockerState {
    <#
    .SYNOPSIS
        État BitLocker de volumes (lecture seule) : Drive, Code, Label, Detail.
    .DESCRIPTION
        Avec droits administrateur : Get-BitLockerVolume (Code 1 si protection active,
        2 si entièrement déchiffré, -1 sinon, avec le détail). Sans droits : propriété
        « System.Volume.BitLockerProtection » de l'Explorateur, lisible par tout utilisateur
        (1 activé, 2 désactivé, 3 chiffrement en cours, 4 déchiffrement en cours,
        5 protection suspendue, 6 activé et verrouillé, 0 non chiffrable).
    .PARAMETER Drive
        Lettres des volumes, ex. 'C:'.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Drive
    )

    $libelles = @{
        0 = 'non chiffrable'; 1 = 'activé'; 2 = 'désactivé'; 3 = 'chiffrement en cours'
        4 = 'déchiffrement en cours'; 5 = 'protection suspendue'; 6 = 'activé (verrouillé)'
    }
    $etats = @()
    if ((Test-TKAdmin) -and (Get-Command -Name Get-BitLockerVolume -ErrorAction SilentlyContinue)) {
        foreach ($v in @(Get-BitLockerVolume -MountPoint $Drive -ErrorAction Stop)) {
            $code = -1
            if ([string] $v.ProtectionStatus -eq 'On') { $code = 1 } elseif ([string] $v.VolumeStatus -eq 'FullyDecrypted') { $code = 2 }
            $etats += [pscustomobject]@{ Drive = [string] $v.MountPoint; Code = $code; Detail = "$($v.VolumeStatus), protection $($v.ProtectionStatus)" }
        }
    }
    else {
        $shell = New-Object -ComObject Shell.Application
        foreach ($lecteur in $Drive) {
            $valeur = $shell.NameSpace($lecteur + '\').Self.ExtendedProperty('System.Volume.BitLockerProtection')
            $code = -1
            if ($null -ne $valeur) { $code = [int] $valeur }
            $etats += [pscustomobject]@{ Drive = $lecteur; Code = $code; Detail = '' }
        }
    }
    foreach ($e in $etats) {
        $libelle = $libelles[[int] $e.Code]
        if (-not $libelle) { $libelle = 'inconnu' }
        if ($e.Detail) { $libelle = "$libelle ($($e.Detail))" }
        $e | Add-Member -NotePropertyName Label -NotePropertyValue $libelle -PassThru
    }
}

function Test-TKLaptop {
    <#
    .SYNOPSIS
        $true si la machine a une batterie (portable ou tablette). Hors Windows : $false.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-TKIsWindows)) {
        return $false
    }
    return (@(Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0)
}

Export-ModuleMember -Function @(
    'Test-TKIsWindows',
    'Test-TKAdmin',
    'Initialize-TKEnvironment',
    'Write-TKConsole',
    'Write-TKLog',
    'Write-TKIntervention',
    'Export-TKIntervention',
    'Get-TKModuleInfo',
    'Get-TKModules',
    'Test-TKInteractive',
    'Read-TKHost',
    'Confirm-TKAction',
    'Invoke-TKAction',
    'New-TKReport',
    'Get-TKVersion',
    'Open-TKPath',
    'Invoke-TKFallbackCleanup',
    'New-TKCheck',
    'Invoke-TKChecks',
    'Test-TKColor',
    'Format-TKCheckLine',
    'Format-TKCheckDetail',
    'Format-TKCheckSummary',
    'Write-TKCheckText',
    'Show-TKCheckResults',
    'Get-TKThreshold',
    'Save-TKCheckResults',
    'Read-TKCheckResults',
    'Select-TKCorrectableCheck',
    'Get-TKRemediationLink',
    'Get-TKExecutiveSummary',
    'Get-TKHostInfo',
    'Format-TKBanner',
    'Format-TKMenu',
    'Write-TKLines',
    'Test-TKQuickScanModule',
    'Format-TKQuickScanTable',
    'Get-TKModuleResults',
    'Invoke-TKDiagnostic',
    'Get-TKPendingReboot',
    'Get-TKBitLockerState',
    'Test-TKLaptop',
    'Get-TKUptimeCheck',
    'Get-TKAutoServiceCheck',
    'Get-TKVolumeSpaceCheck',
    'Get-TKEnvironment',
    'Get-TKDomainMembership',
    'Get-TKTimeSource',
    'Get-TKTimeStripchart',
    'Get-TKTimeOffset',
    'ConvertFrom-TKStripchart',
    'Get-TKLastPolicyDate',
    'Format-TKSize',
    'Test-TKRemoteSession',
    'Invoke-TKNativeCommand',
    'Test-TKSafePath',
    'Get-TKOldFile',
    'Remove-TKOldFile',
    'Invoke-TKRemediation'
)
