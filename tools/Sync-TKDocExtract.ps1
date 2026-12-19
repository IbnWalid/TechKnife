<#
.SYNOPSIS
    Recopie dans la documentation les extraits de code tirés des vrais fichiers du dépôt.
.DESCRIPTION
    Dans un fichier Markdown, une ligne
        <!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 entete -->
    suivie d'un bloc de code (```) est remplie avec la région « entete » du fichier indiqué,
    c'est-à-dire les lignes comprises entre « # region extrait entete » et « # endregion extrait ».
    Ainsi, le code montré dans le guide est toujours celui qui est testé.
    Avec -Check : ne modifie rien et renvoie 1 si un extrait est périmé ou introuvable.
    La source d'un extrait doit être un fichier du dépôt : un chemin absolu ou qui sort du
    dépôt (..) est refusé, pour qu'un marqueur ne puisse pas recopier un fichier privé.
.PARAMETER Root
    Racine du dépôt. Par défaut : le dossier parent de tools/.
.PARAMETER Check
    Vérifie seulement que les extraits sont à jour (utilisé par les tests et la CI).
.EXAMPLE
    pwsh -NoProfile -File tools/Sync-TKDocExtract.ps1
#>
[CmdletBinding()]
param(
    [string] $Root,

    [switch] $Check
)

$ErrorActionPreference = 'Stop'
$racine = $Root
if (-not $racine) {
    $racine = Split-Path -Parent $PSScriptRoot
}
$racine = [System.IO.Path]::GetFullPath($racine).TrimEnd('\', '/')

function Get-TKDocRegion {
    <# .SYNOPSIS Lignes d'une région « # region extrait <nom> » d'un fichier du dépôt. #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path,

        [Parameter(Mandatory = $true)]
        [string] $Name
    )
    $lignes = [System.IO.File]::ReadAllLines($Path)
    $debut = -1
    for ($i = 0; $i -lt $lignes.Count; $i++) {
        if ($debut -lt 0 -and $lignes[$i].Trim() -eq "# region extrait $Name") {
            $debut = $i + 1
        }
        elseif ($debut -ge 0 -and $lignes[$i].Trim() -eq '# endregion extrait') {
            if ($i -eq $debut) {
                return , @()
            }
            return , [string[]] $lignes[$debut..($i - 1)]
        }
    }
    throw "région « $Name » introuvable dans $Path"
}

$documents = @(Get-ChildItem -LiteralPath (Join-Path $racine 'docs') -Filter '*.md' -File)
$documents += @(Get-ChildItem -LiteralPath $racine -Filter '*.md' -File)
$problemes = New-Object -TypeName System.Collections.Generic.List[string]
$total = 0
foreach ($doc in $documents) {
    $lignes = [System.IO.File]::ReadAllLines($doc.FullName)
    $sortie = New-Object -TypeName System.Collections.Generic.List[string]
    $i = 0
    while ($i -lt $lignes.Count) {
        $ligne = $lignes[$i]
        $sortie.Add($ligne)
        $i++
        if ($ligne -notmatch '^<!-- extrait : (\S+) (\S+) -->$') {
            continue
        }
        $total++
        $source = $Matches[1]
        $region = $Matches[2]
        if ($i -ge $lignes.Count -or $lignes[$i] -notmatch '^```') {
            $problemes.Add("$($doc.Name) : bloc de code attendu après l'extrait $source $region")
            continue
        }
        $sortie.Add($lignes[$i])
        $i++
        # Ancien contenu du bloc, jusqu'à la clôture.
        while ($i -lt $lignes.Count -and $lignes[$i] -ne '```') {
            $i++
        }
        $chemin = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($racine, $source))
        $dansDepot = $chemin.StartsWith($racine + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
        if ([System.IO.Path]::IsPathRooted($source) -or -not $dansDepot) {
            $problemes.Add("$($doc.Name) : source hors du dépôt refusée : $source")
            if ($i -lt $lignes.Count) {
                $sortie.Add($lignes[$i])
                $i++
            }
            continue
        }
        try {
            foreach ($l in (Get-TKDocRegion -Path $chemin -Name $region)) {
                $sortie.Add($l)
            }
        }
        catch {
            $problemes.Add("$($doc.Name) : $($_.Exception.Message)")
        }
        if ($i -lt $lignes.Count) {
            $sortie.Add($lignes[$i])
            $i++
        }
    }
    $nouveau = ($sortie -join "`n") + "`n"
    $actuel = [System.IO.File]::ReadAllText($doc.FullName) -replace "`r`n", "`n"
    if ($nouveau -ne $actuel) {
        if ($Check) {
            $problemes.Add("$($doc.Name) : extraits périmés")
        }
        else {
            [System.IO.File]::WriteAllText($doc.FullName, $nouveau, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
            Write-Output "Extraits mis à jour : $($doc.Name)"
        }
    }
}

if ($problemes.Count -gt 0) {
    $problemes | ForEach-Object { Write-Output $_ }
    Write-Output 'Extraits périmés : lancez « pwsh -NoProfile -File tools/Sync-TKDocExtract.ps1 ».'
    exit 1
}
Write-Output "Extraits à jour : $total extrait(s)."
exit 0
