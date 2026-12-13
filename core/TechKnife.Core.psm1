# TechKnife.Core : fonctions communes du socle TechKnife.
# Compatible Windows PowerShell 5.1 et PowerShell 7.x (Windows et Linux).

$script:TKVersion = '0.1.0'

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

    return [pscustomobject]@{
        PSTypeName = 'TechKnife.Environnement'
        Root       = $racine
        LogDir     = Join-Path $racine 'logs'
        ReportDir  = Join-Path $racine 'reports'
        IsFallback = $estRepli
        SessionId  = "$horodatage-$alea"
    }
}

Export-ModuleMember -Function @(
    'Test-TKIsWindows',
    'Test-TKAdmin',
    'Initialize-TKEnvironment'
)
