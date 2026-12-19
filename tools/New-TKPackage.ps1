<#
.SYNOPSIS
    Construit le paquet pour clé USB : dist/TechKnife-<version>.zip et dist/SHA256SUMS.
.DESCRIPTION
    Le paquet contient seulement ce qui sert sur le terrain, dans un dossier TechKnife/ :
    launchers, core/, modules/, config/, templates/, documentation utilisateur, README,
    LICENSE, THIRD_PARTY, CHANGELOG, SECURITY et VERSION.

    Les fichiers viennent de « git ls-files » : seuls les fichiers versionnés entrent dans le
    paquet, jamais un journal, un rapport ou un fichier local. Leurs octets sont copiés tels
    quels (BOM et fins de ligne préservés).

    Contrôles avant d'écrire le zip (code 1 en cas d'anomalie) :
      - taille totale sous 50 Mo ;
      - noms compatibles FAT32 et exFAT (sans : * ? " < > |, sans point ni espace final,
        sans doublon qui ne diffère que par la casse) ;
      - chemins de moins de 200 caractères ;
      - aucun fichier exclu (tests, outils, CI, notes, fichiers cachés) ni lien symbolique.
.PARAMETER OutputDirectory
    Dossier de sortie. Par défaut : dist/ à la racine du dépôt.
.EXAMPLE
    pwsh -NoProfile -File tools/New-TKPackage.ps1
#>
[CmdletBinding()]
param(
    [string] $OutputDirectory
)

Set-StrictMode -Version Latest

# Ce qui entre dans le paquet : fichiers de la racine, dossiers entiers, documentation utilisateur.
$script:TKPaquetFichiers = @('Launch.cmd', 'Launch.ps1', 'launch.sh', 'VERSION', 'README.md', 'LICENSE',
    'THIRD_PARTY.md', 'CHANGELOG.md', 'SECURITY.md')
$script:TKPaquetDossiers = @('core/', 'modules/', 'config/', 'templates/', 'docs/exemples/')
$script:TKPaquetDocs = @('docs/guide-utilisateur.md', 'docs/faq.md', 'docs/usage-responsable.md',
    'docs/installation-cle-usb.md', 'docs/corrections.md', 'docs/catalogue-des-verifications.md')
$script:TKPaquetTailleMax = 50MB
$script:TKPaquetCheminMax = 200

function Test-TKPackageSelection {
    <#
    .SYNOPSIS
        Indique si un fichier versionné (chemin relatif, séparateur /) entre dans le paquet.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    if ($script:TKPaquetFichiers -contains $Path -or $script:TKPaquetDocs -contains $Path) {
        return $true
    }
    foreach ($d in $script:TKPaquetDossiers) {
        if ($Path.StartsWith($d, [System.StringComparison]::Ordinal)) {
            return $true
        }
    }
    return $false
}

function Test-TKPackageEntry {
    <#
    .SYNOPSIS
        Contrôle le contenu prévu du paquet ; renvoie une phrase par anomalie (rien si conforme).
    .PARAMETER Entries
        Objets { Path ; Length } : chemin dans le zip (séparateur /) et taille en octets.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]] $Entries
    )
    $total = [long] 0
    $vus = @{}
    foreach ($e in $Entries) {
        $chemin = [string] $e.Path
        $total += [long] $e.Length
        $relatif = $chemin
        if ($chemin.StartsWith('TechKnife/', [System.StringComparison]::Ordinal)) {
            $relatif = $chemin.Substring('TechKnife/'.Length)
        }
        foreach ($partie in $relatif.Split('/')) {
            if ($partie.IndexOfAny([char[]] ':*?"<>|') -ge 0 -or $partie -match '[\x00-\x1f]') {
                "Nom interdit sur FAT32 ou exFAT : $chemin"
            }
            elseif ($partie -match '[ .]$') {
                "Nom terminé par un point ou une espace (refusé par Windows) : $chemin"
            }
        }
        if ($chemin.Length -ge $script:TKPaquetCheminMax) {
            "Chemin de $($chemin.Length) caractères (limite : moins de $($script:TKPaquetCheminMax) caractères) : $chemin"
        }
        if ($relatif -match '^(tests|tools|\.github|\.notes|dist|logs|reports)/' -or $relatif -match '(^|/)\.') {
            "Fichier exclu du paquet (tests, outils, CI, notes ou fichier caché) : $chemin"
        }
        $cle = $chemin.ToLowerInvariant()
        if ($vus.ContainsKey($cle)) {
            "Deux noms ne diffèrent que par la casse (confondus sur FAT32) : $($vus[$cle]) et $chemin"
        }
        else {
            $vus[$cle] = $chemin
        }
    }
    if ($total -ge $script:TKPaquetTailleMax) {
        "Paquet trop gros : $([math]::Round($total / 1MB, 1)) Mo (limite : 50 Mo)"
    }
}

function Get-TKPackageFile {
    <#
    .SYNOPSIS
        Liste les fichiers versionnés du paquet : { Path (dans le zip) ; Source ; Length }.
    .DESCRIPTION
        Dans un dépôt git : les fichiers versionnés (git ls-files). Sinon (copie sans .git, zip
        téléchargé) : les fichiers du disque, avec la même sélection.
        Lève une erreur si un fichier retenu est un lien symbolique (incompatible FAT32).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root
    )
    if (-not (Test-TKGitRepository -Root $Root)) {
        Get-TKPackageFileFromDisk -Root $Root
        return
    }
    $lignes = @(& git -C $Root ls-files -s -z)
    if ($LASTEXITCODE -ne 0) {
        throw "git ls-files a échoué dans $Root : le paquet se construit depuis un dépôt git."
    }
    $chemins = New-Object System.Collections.Generic.List[string]
    foreach ($ligne in (($lignes -join '') -split "`0")) {
        if (-not $ligne) {
            continue
        }
        # Format : <mode> <objet> <étape><TAB><chemin>
        $tab = $ligne.IndexOf("`t")
        $mode = $ligne.Substring(0, 6)
        $chemin = $ligne.Substring($tab + 1)
        if (-not (Test-TKPackageSelection -Path $chemin)) {
            continue
        }
        if ($mode -eq '120000') {
            throw "Lien symbolique refusé dans le paquet (incompatible FAT32) : $chemin"
        }
        $chemins.Add($chemin)
    }
    $tries = $chemins.ToArray()
    [Array]::Sort($tries, [StringComparer]::Ordinal)
    foreach ($c in $tries) {
        $source = [System.IO.Path]::Combine($Root, $c.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        [pscustomobject]@{ Path = 'TechKnife/' + $c; Source = $source; Length = (Get-Item -LiteralPath $source).Length }
    }
}

function Test-TKGitRepository {
    <#
    .SYNOPSIS
        Vrai si Root est un dépôt git ET si git est installé (sinon : lecture du disque).
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root
    )
    return ((Test-Path -LiteralPath (Join-Path $Root '.git')) -and ($null -ne (Get-Command git -ErrorAction SilentlyContinue)))
}

function Get-TKPackageFileFromDisk {
    <#
    .SYNOPSIS
        Même sélection que Get-TKPackageFile, à partir des fichiers du disque (hors dépôt git).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root
    )
    $base = (Resolve-Path -LiteralPath $Root).ProviderPath.TrimEnd('\', '/')
    $retenus = @{}
    foreach ($f in (Get-ChildItem -LiteralPath $base -Recurse -File -Force)) {
        $chemin = $f.FullName.Substring($base.Length + 1).Replace('\', '/')
        if ($chemin -match '(^|/)\.' -or -not (Test-TKPackageSelection -Path $chemin)) {
            continue
        }
        if ($f.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            throw "Lien symbolique refusé dans le paquet (incompatible FAT32) : $chemin"
        }
        $retenus[$chemin] = $f
    }
    $tries = @($retenus.Keys)
    [Array]::Sort($tries, [StringComparer]::Ordinal)
    foreach ($c in $tries) {
        [pscustomobject]@{ Path = 'TechKnife/' + $c; Source = $retenus[$c].FullName; Length = $retenus[$c].Length }
    }
}

function New-TKPackageArchive {
    <#
    .SYNOPSIS
        Écrit le zip (entrées triées, séparateur /, date fixe) et renvoie son chemin.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Files,

        [Parameter(Mandatory = $true)]
        [string] $Destination,

        [Parameter(Mandatory = $true)]
        [datetime] $Date
    )
    if (-not $PSCmdlet.ShouldProcess($Destination, 'Créer le paquet')) {
        return
    }
    Add-Type -AssemblyName System.IO.Compression
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Force
    }
    $flux = [System.IO.File]::Open($Destination, [System.IO.FileMode]::CreateNew)
    try {
        $archive = New-Object System.IO.Compression.ZipArchive($flux, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            foreach ($f in $Files) {
                $entree = $archive.CreateEntry($f.Path, [System.IO.Compression.CompressionLevel]::Optimal)
                $entree.LastWriteTime = $Date
                $sortie = $entree.Open()
                try {
                    $octets = [System.IO.File]::ReadAllBytes($f.Source)
                    $sortie.Write($octets, 0, $octets.Length)
                }
                finally {
                    $sortie.Dispose()
                }
            }
        }
        finally {
            $archive.Dispose()
        }
    }
    finally {
        $flux.Dispose()
    }
    return $Destination
}

function Invoke-TKPackage {
    <#
    .SYNOPSIS
        Construit le paquet et SHA256SUMS ; affiche le chemin, la taille et la somme.
    .DESCRIPTION
        Lève une erreur (rien n'est écrit) si la version est invalide ou si un contrôle échoue.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root,

        [string] $OutputDirectory
    )
    if (-not $OutputDirectory) {
        $OutputDirectory = Join-Path $Root 'dist'
    }
    $version = ([System.IO.File]::ReadAllText((Join-Path $Root 'VERSION'))).Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+$') {
        throw "Version invalide dans VERSION : « $version »."
    }
    $fichiers = @(Get-TKPackageFile -Root $Root)
    $anomalies = @(Test-TKPackageEntry -Entries $fichiers)
    if ($anomalies.Count -gt 0) {
        throw ("Paquet non conforme :`n  - " + ($anomalies -join "`n  - "))
    }

    # Date fixe : celle du dernier commit (zip identique pour un même commit et un même moteur) ;
    # hors dépôt git (ou sans git installé), celle du fichier VERSION.
    $date = (Get-Item -LiteralPath (Join-Path $Root 'VERSION')).LastWriteTimeUtc
    if (Test-TKGitRepository -Root $Root) {
        $epoque = [long] (& git -C $Root log -1 --format=%ct)
        $date = [System.DateTimeOffset]::FromUnixTimeSeconds($epoque).UtcDateTime
    }
    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $OutputDirectory -Force
    }
    $nom = 'TechKnife-' + $version + '.zip'
    $zip = New-TKPackageArchive -Files $fichiers -Destination (Join-Path $OutputDirectory $nom) -Date $date
    $taille = (Get-Item -LiteralPath $zip).Length
    if ($taille -ge $script:TKPaquetTailleMax) {
        Remove-Item -LiteralPath $zip -Force
        throw "Paquet trop gros : $([math]::Round($taille / 1MB, 1)) Mo (limite : 50 Mo)."
    }
    $somme = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
    # Format de sha256sum (deux espaces), fin de ligne LF : « sha256sum -c SHA256SUMS » fonctionne.
    [System.IO.File]::WriteAllText((Join-Path $OutputDirectory 'SHA256SUMS'), ($somme + '  ' + $nom + "`n"),
        (New-Object System.Text.UTF8Encoding($false)))

    Write-Output ('Paquet : ' + $zip)
    Write-Output ('Fichiers : ' + $fichiers.Count + ' - taille : ' + [math]::Round($taille / 1KB) + ' Ko (' +
        [math]::Round(($fichiers | Measure-Object -Property Length -Sum).Sum / 1KB) + ' Ko décompressé)')
    Write-Output ('SHA-256 : ' + $somme)
}

if ($MyInvocation.InvocationName -ne '.') {
    try {
        Invoke-TKPackage -Root (Split-Path -Parent $PSScriptRoot) -OutputDirectory $OutputDirectory
    }
    catch {
        [Console]::Error.WriteLine('[X] ' + $_.Exception.Message)
        exit 1
    }
    exit 0
}
