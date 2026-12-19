<#
.SYNOPSIS
    Cherche les liens internes morts dans la documentation Markdown du dépôt.
.DESCRIPTION
    Parcourt les fichiers .md versionnés (racine, docs/, .github/) et vérifie chaque lien
    relatif [texte](cible) : le fichier ou le dossier cible existe, et l'ancre (#section)
    correspond à un titre du fichier visé, calculée comme GitHub (minuscules, ponctuation
    retirée, espaces remplacées par des tirets).
    Les liens externes (http, https, mailto) ne sont pas vérifiés : aucune connexion réseau.
    Les blocs de code (```) sont ignorés.
.PARAMETER Root
    Racine du dépôt. Par défaut : le dossier parent de tools/.
.EXAMPLE
    pwsh -NoProfile -File tools/Test-TKDocLinks.ps1
#>
[CmdletBinding()]
param(
    [string] $Root
)

Set-StrictMode -Version Latest

function ConvertTo-TKAnchor {
    <#
    .SYNOPSIS
        Ancre d'un titre Markdown, calculée comme GitHub.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string] $Title
    )
    $texte = $Title.Trim().ToLowerInvariant()
    # Lettres (accents compris), chiffres, espaces, tirets et soulignés seulement.
    $texte = [regex]::Replace($texte, '[^\p{L}\p{Nd}\s_-]', '')
    return [regex]::Replace($texte, '\s', '-')
}

function Get-TKMarkdownAnchor {
    <#
    .SYNOPSIS
        Ancres des titres d'un fichier Markdown (doublons numérotés -1, -2 comme GitHub).
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    $ancres = New-Object System.Collections.Generic.List[string]
    $compte = @{}
    $dansCode = $false
    foreach ($ligne in [System.IO.File]::ReadAllLines($Path)) {
        if ($ligne -match '^\s*```') {
            $dansCode = -not $dansCode
            continue
        }
        if ($dansCode -or $ligne -notmatch '^#{1,6}\s+(.+?)\s*#*\s*$') {
            continue
        }
        $base = ConvertTo-TKAnchor -Title $Matches[1]
        if ($compte.ContainsKey($base)) {
            $compte[$base]++
            $ancres.Add($base + '-' + $compte[$base])
        }
        else {
            $compte[$base] = 0
            $ancres.Add($base)
        }
    }
    return , $ancres.ToArray()
}

function Get-TKDeadDocLink {
    <#
    .SYNOPSIS
        Renvoie une phrase par lien interne mort : « fichier:ligne : cible (raison) ».
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Root,

        [Parameter(Mandatory = $true)]
        [string[]] $Files
    )
    $cacheAncres = @{}
    foreach ($relatif in $Files) {
        $fichier = [System.IO.Path]::Combine($Root, $relatif.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        $dossier = Split-Path -Parent $fichier
        $numero = 0
        $dansCode = $false
        foreach ($ligne in [System.IO.File]::ReadAllLines($fichier)) {
            $numero++
            if ($ligne -match '^\s*```') {
                $dansCode = -not $dansCode
                continue
            }
            if ($dansCode) {
                continue
            }
            # Code en ligne retiré : `[x](y)` n'est pas un lien.
            $texte = [regex]::Replace($ligne, '`[^`]*`', '')
            foreach ($m in [regex]::Matches($texte, '\]\(([^)\s]+)(?:\s+"[^"]*")?\)')) {
                $cible = $m.Groups[1].Value
                if ($cible -match '^(https?|mailto):') {
                    continue
                }
                $chemin = $cible
                $ancre = ''
                $diese = $cible.IndexOf('#')
                if ($diese -ge 0) {
                    $chemin = $cible.Substring(0, $diese)
                    $ancre = [System.Uri]::UnescapeDataString($cible.Substring($diese + 1))
                }
                $vise = $fichier
                if ($chemin) {
                    $vise = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($dossier, [System.Uri]::UnescapeDataString($chemin).Replace('/', [System.IO.Path]::DirectorySeparatorChar)))
                    if (-not (Test-Path -LiteralPath $vise)) {
                        "${relatif}:${numero} : $cible (fichier introuvable)"
                        continue
                    }
                }
                if ($ancre -and $vise -like '*.md') {
                    if (-not $cacheAncres.ContainsKey($vise)) {
                        $cacheAncres[$vise] = Get-TKMarkdownAnchor -Path $vise
                    }
                    if ($cacheAncres[$vise] -notcontains $ancre) {
                        "${relatif}:${numero} : $cible (section introuvable)"
                    }
                }
            }
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $Root) {
        $Root = Split-Path -Parent $PSScriptRoot
    }
    $fichiers = @()
    # git seulement dans un dépôt et s'il est installé (test-windows.sh copie le dépôt sans .git).
    if ((Test-Path -LiteralPath (Join-Path $Root '.git')) -and ($null -ne (Get-Command git -ErrorAction SilentlyContinue))) {
        $fichiers = @(& git -C $Root ls-files -- '*.md')
    }
    if ($fichiers.Count -eq 0) {
        # Hors dépôt git : les fichiers .md du disque, sans les dossiers cachés.
        $base = (Resolve-Path -LiteralPath $Root).ProviderPath.TrimEnd('\', '/')
        $fichiers = @(Get-ChildItem -LiteralPath $base -Recurse -File -Force -Filter '*.md' |
                ForEach-Object { $_.FullName.Substring($base.Length + 1).Replace('\', '/') } |
                Where-Object { $_ -notmatch '(^|/)\.(?!github/)' })
    }
    $morts = @(Get-TKDeadDocLink -Root $Root -Files $fichiers)
    if ($morts.Count -gt 0) {
        [Console]::Error.WriteLine('[X] Liens internes morts :')
        foreach ($m in $morts) {
            [Console]::Error.WriteLine('  - ' + $m)
        }
        exit 1
    }
    Write-Output ("Liens internes vérifiés : " + $fichiers.Count + " fichier(s) Markdown, aucun lien mort.")
    exit 0
}
