# TechKnife.Core : fonctions communes du socle TechKnife.
# Compatible Windows PowerShell 5.1 et PowerShell 7.x (Windows et Linux).

$script:TKVersion = '0.1.0'
# Environnement de la session courante, renseigné par Initialize-TKEnvironment.
$script:TKEnvironnement = $null
# Encodage des journaux : UTF-8 sans BOM (lisible par les outils de collecte).
$script:TKUtf8SansBom = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false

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

function Test-TKAdmin {
    <#
    .SYNOPSIS
        Indique si la session PowerShell a les droits administrateur Windows.
    .DESCRIPTION
        Lecture seule : ne demande jamais d'élévation. Hors Windows, ou si le rôle
        ne peut pas être lu, renvoie $false sans erreur.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (-not (Test-TKAdmin)) { Write-Warning 'Droits administrateur requis.' }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-TKIsWindows)) {
        return $false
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
        dans un sous-dossier TechKnife du dossier temporaire : TEMP sous Windows,
        ${TMPDIR:-/tmp} sous Linux. Le repli est signalé par un avertissement.
    .PARAMETER Root
        Dossier de TechKnife (racine de la clé USB ou du dossier copié).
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
        [string] $Root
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
        $repli = Join-Path $baseTemp 'TechKnife'
        if (-not (& $preparer $repli)) {
            throw "Aucun dossier inscriptible : ni $racine ni le repli $repli."
        }
        Write-Warning -Message "Dossier TechKnife non inscriptible ($racine) : journaux et rapports écrits dans $repli."
        $racine = $repli
        $estRepli = $true
    }

    $horodatage = Get-Date -Format 'yyyyMMdd-HHmmss'
    $alea = [guid]::NewGuid().ToString('N').Substring(0, 6)

    $script:TKEnvironnement = [pscustomobject]@{
        PSTypeName = 'TechKnife.Environnement'
        Root       = $racine
        LogDir     = Join-Path $racine 'logs'
        ReportDir  = Join-Path $racine 'reports'
        IsFallback = $estRepli
        SessionId  = "$horodatage-$alea"
    }
    # Mémorisé pour les journaux et rapports de la session.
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

Export-ModuleMember -Function @(
    'Test-TKIsWindows',
    'Test-TKAdmin',
    'Initialize-TKEnvironment',
    'Write-TKConsole',
    'Write-TKLog',
    'Write-TKIntervention'
)
