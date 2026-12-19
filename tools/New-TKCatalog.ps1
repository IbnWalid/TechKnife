<#
.SYNOPSIS
    Génère docs/catalogue-des-verifications.md à partir des modules de diagnostic.
.DESCRIPTION
    Modules PowerShell : chaque module est chargé par dot-sourcing (son point d'entrée ne
    s'exécute pas, aucune lecture du système) et sa fonction Get-TK*Checks fournit la liste
    des vérifications (Id, Category, Name, Admin, Remediation).
    Modules Bash : lignes « # .CHECK id | catégorie | ce qui est vérifié | droits | correction »
    (correction facultative) de l'en-tête (un test vérifie qu'elles correspondent aux appels tk_check du module).
    Écrit aussi core/liens-corrections.tsv (correction, module, vérification, nom) : le
    launcher le lit pour proposer la revérification après une correction lancée seule.
    Avec -Check : ne modifie rien, compare aux fichiers existants et renvoie 1 s'ils sont périmés.
.PARAMETER Check
    Vérifie seulement que le catalogue est à jour (utilisé par les tests et la CI).
.EXAMPLE
    pwsh -NoProfile -File tools/New-TKCatalog.ps1
#>
[CmdletBinding()]
param(
    [switch] $Check
)

$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
Import-Module -Name (Join-Path (Join-Path $racine 'core') 'TechKnife.Core.psm1') -Force
$cible = Join-Path (Join-Path $racine 'docs') 'catalogue-des-verifications.md'
$cibleLiens = Join-Path (Join-Path $racine 'core') 'liens-corrections.tsv'

function Get-TKCatalogPowerShell {
    <# .SYNOPSIS Vérifications déclarées par un module PowerShell (sans l'exécuter). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    # Portée enfant : les fonctions du module disparaissent après l'appel.
    & {
        param($Chemin)
        . $Chemin
        $fonction = Get-Command -CommandType Function -Name 'Get-TK*Checks' |
            Where-Object { $_.ScriptBlock.File -eq $Chemin } | Select-Object -First 1
        if (-not $fonction) {
            throw "Aucune fonction Get-TK*Checks dans $Chemin"
        }
        $arguments = @{}
        if ($fonction.Parameters.ContainsKey('Days')) {
            $arguments.Days = 7
        }
        foreach ($d in @(& $fonction @arguments)) {
            [pscustomobject]@{ Id = [string] $d.Id; Category = [string] $d.Category; Name = [string] $d.Name; Admin = [bool] $d.Admin; Remediation = @($d.Remediation | Where-Object { $_ }) }
        }
    } $Path
}

function Get-TKCatalogBash {
    <# .SYNOPSIS Vérifications déclarées par les lignes « # .CHECK » d'un module Bash. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    foreach ($ligne in [System.IO.File]::ReadAllLines($Path)) {
        if ($ligne -match '^# \.CHECK (.+)$') {
            $champs = @($Matches[1] -split '\s*\|\s*')
            $corrections = @()
            if ($champs.Count -ge 5) {
                $corrections = @($champs[4] -split '\s*,\s*' | Where-Object { $_ })
            }
            [pscustomobject]@{ Id = $champs[0].Trim(); Category = $champs[1]; Name = $champs[2]; AdminText = $champs[3]; Remediation = $corrections }
        }
    }
}

function ConvertTo-TKCell {
    <# .SYNOPSIS Texte sûr dans une cellule de tableau Markdown. #>
    param([string] $Text)
    return ($Text -replace '\|', '\|')
}

$fichiers = @(Get-ChildItem -LiteralPath (Join-Path $racine 'modules') -Recurse -File -Include '*.ps1', '*.sh' | Sort-Object -Property FullName)
$modules = @()
# Identifiant et nom de chaque module qui modifie le système : cibles possibles d'une correction.
$nomsModules = @{}
foreach ($f in $fichiers) {
    $info = Get-TKModuleInfo -Path $f.FullName
    if ($info -and $info.ModifiesSystem) {
        $nomsModules[$info.Id] = $info.Name
    }
    if ($null -eq $info -or $info.Category -ne 'Diagnostic') {
        continue
    }
    $verifs = @()
    if ($f.Extension -eq '.ps1') {
        $verifs = @(Get-TKCatalogPowerShell -Path $f.FullName)
    }
    else {
        $verifs = @(Get-TKCatalogBash -Path $f.FullName)
    }
    $modules += [pscustomobject]@{ Info = $info; Checks = $verifs }
}
$ordrePlateforme = @{ Windows = 0; Linux = 1 }
$modules = @($modules | Sort-Object -Property @{ Expression = { $ordrePlateforme[[string] $_.Info.Platform] } }, @{ Expression = { $_.Info.Level } }, @{ Expression = { $_.Info.Name } })
$total = ($modules | ForEach-Object { $_.Checks.Count } | Measure-Object -Sum).Sum

$l = New-Object -TypeName System.Collections.Generic.List[string]
$l.Add('# Catalogue des vérifications')
$l.Add('')
$l.Add('> Fichier généré par `tools/New-TKCatalog.ps1` à partir des modules : ne pas le modifier à la main.')
$l.Add('> Pour le mettre à jour : `pwsh -NoProfile -File tools/New-TKCatalog.ps1` (un test signale un catalogue périmé).')
$l.Add('')
$l.Add("TechKnife compte $($modules.Count) modules de diagnostic et $total vérifications, toutes en lecture seule.")
$l.Add('Chaque vérification donne un statut (OK, Info, À surveiller, Critique, Non vérifiée), un constat,')
$l.Add('une explication et des conseils. Sans les droits indiqués, elle reste utile mais devient partielle ou « non vérifiée » : elle ne plante jamais.')
$l.Add('')
$l.Add('Colonne « Droits admin » : *non* (lecture normale), *recommandés* (lecture complète avec droits administrateur ou root), *oui* (module réservé aux administrateurs).')
$l.Add('')
$l.Add('Colonne « Correction disponible » : module proposé par la touche `C` quand le point n''est pas OK. Il se lance d''abord en simulation, puis demande une confirmation. Ce que fait chaque correction : [corrections.md](corrections.md).')
foreach ($m in $modules) {
    $i = $m.Info
    $bilan = 'non'
    if (Test-TKQuickScanModule -Info $i) {
        $bilan = 'oui'
    }
    elseif (Test-TKQuickScanModule -Info $i -Server) {
        $bilan = 'sur un Windows Server'
    }
    $l.Add('')
    $l.Add("## $($i.Name)")
    $l.Add('')
    $l.Add("``$([System.IO.Path]::GetFileName($i.Path))`` · $($i.Platform) · niveau $($i.Level) · bilan rapide : $bilan")
    $l.Add('')
    $l.Add('| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |')
    $l.Add('|----|-----------|--------------------|--------------|-----------------------|')
    foreach ($c in $m.Checks) {
        $droits = 'non'
        if ($i.RequiresAdmin) { $droits = 'oui' }
        elseif ($c.PSObject.Properties['AdminText']) { $droits = $c.AdminText }
        elseif ($c.Admin) { $droits = 'recommandés' }
        $correction = '-'
        if ($c.Remediation.Count -gt 0) {
            $correction = @($c.Remediation | ForEach-Object {
                    if (-not $nomsModules.ContainsKey($_)) {
                        throw "Module de correction introuvable : $_ (vérification $($c.Id))"
                    }
                    "$($nomsModules[$_]) (``$_``)"
                }) -join ', '
        }
        $l.Add('| `' + $c.Id + '` | ' + (ConvertTo-TKCell $c.Category) + ' | ' + (ConvertTo-TKCell $c.Name) + ' | ' +
            (ConvertTo-TKCell $droits) + ' | ' + (ConvertTo-TKCell $correction) + ' |')
    }
}
$texte = ($l -join "`n") + "`n"

# Liens correction → vérifications, triés pour un fichier stable.
$liens = New-Object -TypeName System.Collections.Generic.List[string]
$liens.Add('# Liens entre corrections et vérifications : fichier généré par tools/New-TKCatalog.ps1, ne pas le modifier à la main.')
$liens.Add('# Colonnes séparées par des tabulations : correction, module de diagnostic, vérification, nom de la vérification.')
$lignesLiens = foreach ($m in $modules) {
    foreach ($c in $m.Checks) {
        foreach ($r in $c.Remediation) {
            ($r, $m.Info.Id, $c.Id, $c.Name) -join "`t"
        }
    }
}
# Tri ordinal : même ordre quelle que soit la culture (Windows 5.1, PowerShell 7, Linux).
$tries = [string[]] @($lignesLiens)
[System.Array]::Sort($tries, [System.StringComparer]::Ordinal)
$tries | ForEach-Object { $liens.Add($_) }
$texteLiens = ($liens -join "`n") + "`n"

if ($Check) {
    $perime = $false
    foreach ($paire in @(@($cible, $texte), @($cibleLiens, $texteLiens))) {
        $actuel = ''
        if (Test-Path -LiteralPath $paire[0]) {
            $actuel = [System.IO.File]::ReadAllText($paire[0]) -replace "`r`n", "`n"
        }
        if ($actuel -ne $paire[1]) {
            $perime = $true
        }
    }
    if ($perime) {
        Write-Output 'Catalogue périmé : lancez « pwsh -NoProfile -File tools/New-TKCatalog.ps1 ».'
        exit 1
    }
    Write-Output "Catalogue à jour : $total vérifications."
    exit 0
}
[System.IO.File]::WriteAllText($cibleLiens, $texteLiens, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
[System.IO.File]::WriteAllText($cible, $texte, (New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $false))
Write-Output "Catalogue écrit : $cible ($total vérifications)."
