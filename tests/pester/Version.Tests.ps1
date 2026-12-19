# Version : une seule source (fichier VERSION), reprise par le CHANGELOG.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Version = ([System.IO.File]::ReadAllText((Join-Path $script:Racine 'VERSION'))).Trim()
    $script:Changelog = [System.IO.File]::ReadAllText((Join-Path $script:Racine 'CHANGELOG.md'))
}

Describe 'Version de TechKnife' {
    It 'le fichier VERSION contient une version SemVer (MAJEUR.MINEUR.CORRECTIF)' {
        $script:Version | Should -Match '^\d+\.\d+\.\d+$'
    }

    It 'le CHANGELOG a une section datée pour cette version' {
        $script:Changelog | Should -Match ('(?m)^## \[' + [regex]::Escape($script:Version) + '\] - \d{4}-\d{2}-\d{2}\s*$')
    }

    It 'la section de cette version n''est pas vide' {
        $m = [regex]::Match($script:Changelog, '(?ms)^## \[' + [regex]::Escape($script:Version) + '\][^\n]*\n(.*?)(?=^## \[|\z)')
        $m.Success | Should -BeTrue
        $m.Groups[1].Value | Should -Match '(?m)^- '
    }

    It 'la section « Non publié » reste en tête, au-dessus de la dernière version' {
        $nonPublie = $script:Changelog.IndexOf('## [Non publié]')
        $nonPublie | Should -BeGreaterOrEqual 0
        $nonPublie | Should -BeLessThan $script:Changelog.IndexOf('## [' + $script:Version + ']')
    }
}
