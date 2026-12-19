# Tests du catalogue des vérifications (tools/New-TKCatalog.ps1, docs/catalogue-des-verifications.md).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Outil = Join-Path (Join-Path $script:Racine 'tools') 'New-TKCatalog.ps1'
    $script:Catalogue = Join-Path (Join-Path $script:Racine 'docs') 'catalogue-des-verifications.md'
    $script:Moteur = (Get-Process -Id $PID).Path
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

Describe 'Catalogue des vérifications' {
    It 'est à jour par rapport aux modules (sinon : relancer tools/New-TKCatalog.ps1)' {
        $sortie = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Outil -Check 2>&1
        ($sortie -join ' ') | Should -Match 'Catalogue à jour'
        $LASTEXITCODE | Should -Be 0
    }

    It 'liens correction → vérifications (core/liens-corrections.tsv) : générés avec le catalogue, cohérents avec lui' {
        $fichier = [System.IO.Path]::Combine($script:Racine, 'core', 'liens-corrections.tsv')
        $lignes = @([System.IO.File]::ReadAllLines($fichier) | Where-Object { $_ -and -not $_.StartsWith('#') })
        $lignes | Should -Contain ("Clear-TKDnsCache`tTest-TKNetworkDiagnostic`treseau-resolution-internet`tRésolution de noms Internet")
        $lignes | Should -Contain ("tk-cleanup`ttk-server-health`tlinux-disques`tEspace libre des systèmes de fichiers locaux")
        # Les deux corrections proposées par les plantages d'applications y figurent.
        @($lignes | Where-Object { $_ -like "*`tevenements-plantages-applications`t*" } | ForEach-Object { $_.Split("`t")[0] } | Sort-Object) |
            Should -Be @('Repair-TKSystemFiles', 'Restart-TKExplorer')
        # Chaque lien correspond à une case « Correction disponible » du catalogue.
        $catalogue = [System.IO.File]::ReadAllText($script:Catalogue)
        foreach ($l in $lignes) {
            $c = $l.Split("`t")
            $catalogue | Should -Match ('\| `' + [regex]::Escape($c[2]) + '` \|[^\n]*`' + [regex]::Escape($c[0]) + '`')
        }
    }

    It 'chaque identifiant de vérification est unique' {
        $ids = @([System.IO.File]::ReadAllLines($script:Catalogue) | Where-Object { $_ -match '^\| `([^`]+)`' } | ForEach-Object { $Matches[1] })
        $ids.Count | Should -BeGreaterThan 50
        @($ids | Group-Object | Where-Object { $_.Count -gt 1 } | ForEach-Object { $_.Name }) | Should -BeNullOrEmpty
    }

    It 'chaque module Bash déclare en .CHECK exactement les vérifications qu''il enregistre' {
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $script:Racine 'modules') 'linux') -Filter '*.sh')) {
            $lignes = [System.IO.File]::ReadAllLines($f.FullName)
            # Seuls les diagnostics enregistrent des vérifications (une correction peut citer « linux-image »).
            if (-not ($lignes -match 'tk_diagnostic_begin')) {
                continue
            }
            $declares = @($lignes | Where-Object { $_ -match '^# \.CHECK ([a-z0-9-]+)' } | ForEach-Object { $Matches[1] } | Sort-Object -Unique)
            $code = ($lignes | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
            $utilises = @([regex]::Matches($code, '\blinux-[a-z0-9-]+\b') | ForEach-Object { $_.Value } | Sort-Object -Unique)
            if ($utilises.Count -eq 0) {
                continue
            }
            ($declares -join ',') | Should -Be ($utilises -join ',') -Because $f.Name
        }
    }

    It 'chaque correction déclarée (Remediation) correspond exactement à celles que le module peut proposer' {
        # Dans le code : argument de -Remediation (ou clé Remediation d'une règle) ; au catalogue :
        # clé Remediation des définitions. Les deux listes doivent être identiques, par module.
        $corrections = @(Get-ChildItem -LiteralPath (Join-Path $script:Racine 'modules') -Recurse -File |
                ForEach-Object { Get-TKModuleInfo -Path $_.FullName } | Where-Object { $_ -and $_.ModifiesSystem } | ForEach-Object { $_.Id })
        $catalogue = [System.IO.File]::ReadAllText($script:Catalogue)
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') -Filter '*.ps1')) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref] $null, [ref] $null)
            $textes = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true) |
                    Where-Object { $corrections -contains $_.Value } | ForEach-Object { $_.Value } | Sort-Object -Unique)
            $section = [regex]::Match($catalogue, '(?s)`' + [regex]::Escape($f.Name) + '`.*?(?=\n## |\z)').Value
            $affiches = @([regex]::Matches($section, '\(`([A-Za-z-]+)`\)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
            ($affiches -join ',') | Should -Be ($textes -join ',') -Because $f.Name
        }
    }

    It 'chaque correction Bash déclarée en .CHECK est celle que le module passe à tk_check' {
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path (Join-Path $script:Racine 'modules') 'linux') -Filter '*.sh')) {
            $lignes = [System.IO.File]::ReadAllLines($f.FullName)
            $declares = @($lignes | Where-Object { $_ -match '^# \.CHECK ([^|]+\|){4}\s*(\S+)' } | ForEach-Object { $Matches[2] } | Sort-Object -Unique)
            $code = ($lignes | Where-Object { $_ -notmatch '^\s*#' }) -join "`n"
            $utilises = @([regex]::Matches($code, '"(tk-[a-z-]+)"') | ForEach-Object { $_.Groups[1].Value } |
                    Where-Object { $_ -ne $f.BaseName } | Sort-Object -Unique)
            ($declares -join ',') | Should -Be ($utilises -join ',') -Because $f.Name
        }
    }
}
