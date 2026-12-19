# Liens internes de la documentation (tools/Test-TKDocLinks.ps1).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Outil = [System.IO.Path]::Combine($script:Racine, 'tools', 'Test-TKDocLinks.ps1')
    . $script:Outil
    $script:Moteur = (Get-Process -Id $PID).Path
}

Describe 'Ancres calculées comme GitHub' {
    It 'minuscules, accents gardés, ponctuation retirée, espaces en tirets' {
        ConvertTo-TKAnchor -Title 'DEC-015 — Moteur de vérifications commun : constat, explication, conseil' |
            Should -Be 'dec-015--moteur-de-vérifications-commun--constat-explication-conseil'
        ConvertTo-TKAnchor -Title 'Pourquoi `Launch.cmd` contient-il `-ExecutionPolicy Bypass` ?' |
            Should -Be 'pourquoi-launchcmd-contient-il--executionpolicy-bypass-'
        ConvertTo-TKAnchor -Title "3. Protéger les données personnelles du client" |
            Should -Be '3-protéger-les-données-personnelles-du-client'
    }
}

Describe 'Détection des liens morts' {
    BeforeAll {
        $script:Docs = Join-Path $TestDrive 'depot'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Docs 'docs') -Force
        Set-Content -LiteralPath (Join-Path (Join-Path $script:Docs 'docs') 'cible.md') -Encoding UTF8 -Value @(
            '# Titre', '', '## Section accentuée', '', '## Doublon', '', '## Doublon', '```', '## Pas un titre', '```')
        Set-Content -LiteralPath (Join-Path $script:Docs 'README.md') -Encoding UTF8 -Value @(
            '[bon](docs/cible.md) [ancre](docs/cible.md#section-accentuée) [doublon](docs/cible.md#doublon-1)',
            '[mort](docs/absent.md)',
            '[ancre morte](docs/cible.md#inexistante)',
            '[titre dans du code](docs/cible.md#pas-un-titre)',
            '[externe](https://example.com/absent) [locale](#lien-local)',
            '`[en code](docs/absent2.md)`',
            '```', '[dans un bloc](docs/absent3.md)', '```',
            '## Lien local')
        $script:Morts = @(Get-TKDeadDocLink -Root $script:Docs -Files @('README.md', 'docs/cible.md'))
    }

    It 'signale un fichier introuvable' {
        ($script:Morts -join "`n") | Should -Match 'README\.md:2 : docs/absent\.md \(fichier introuvable\)'
    }

    It 'signale une section introuvable, y compris un « titre » écrit dans un bloc de code' {
        ($script:Morts -join "`n") | Should -Match 'README\.md:3 : docs/cible\.md#inexistante \(section introuvable\)'
        ($script:Morts -join "`n") | Should -Match 'README\.md:4 : docs/cible\.md#pas-un-titre'
    }

    It 'accepte les bons liens, les ancres accentuées, les doublons numérotés et les ancres locales' {
        $script:Morts.Count | Should -Be 3
    }

    It 'ignore les liens externes et le code (en ligne ou en bloc)' {
        ($script:Morts -join "`n") | Should -Not -Match 'example\.com|absent2|absent3'
    }
}

Describe 'Documentation du dépôt' {
    It 'ne contient aucun lien interne mort' {
        $sortie = (& $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Outil -Root $script:Racine 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0 -Because $sortie
        $sortie | Should -Match 'aucun lien mort'
    }
}
