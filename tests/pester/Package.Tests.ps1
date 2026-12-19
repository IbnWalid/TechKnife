# Paquet pour clé USB (tools/New-TKPackage.ps1) : contenu, octets préservés, contrôles, extraction.

BeforeDiscovery {
    # Le launcher Bash n'est testé qu'hors Windows (sous Windows, bash peut être celui de WSL).
    $script:BashTestable = ([System.IO.Path]::DirectorySeparatorChar -eq '/') -and ($null -ne (Get-Command bash -ErrorAction SilentlyContinue))
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Outil = [System.IO.Path]::Combine($script:Racine, 'tools', 'New-TKPackage.ps1')
    . $script:Outil
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $script:Version = ([System.IO.File]::ReadAllText((Join-Path $script:Racine 'VERSION'))).Trim()
    $script:Moteur = (Get-Process -Id $PID).Path
    $script:Dist = Join-Path $TestDrive 'dist'
    $script:Sortie = (& $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Outil -OutputDirectory $script:Dist 2>&1) -join "`n"
    $script:Code = $LASTEXITCODE
    $script:Zip = Join-Path $script:Dist ('TechKnife-' + $script:Version + '.zip')
    $script:Entrees = @()
    if (Test-Path -LiteralPath $script:Zip) {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($script:Zip)
        try {
            $script:Entrees = @($archive.Entries | ForEach-Object { $_.FullName })
        }
        finally {
            $archive.Dispose()
        }
    }

    function Read-TKZipEntryByte {
        param([string] $Nom)
        $archive = [System.IO.Compression.ZipFile]::OpenRead($script:Zip)
        try {
            $flux = $archive.GetEntry($Nom).Open()
            $memoire = New-Object System.IO.MemoryStream
            $flux.CopyTo($memoire)
            $flux.Dispose()
            return , $memoire.ToArray()
        }
        finally {
            $archive.Dispose()
        }
    }
}

Describe 'Construction du paquet' {
    It 'produit TechKnife-<version>.zip et SHA256SUMS (code 0)' {
        $script:Code | Should -Be 0 -Because $script:Sortie
        Test-Path -LiteralPath $script:Zip | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Dist 'SHA256SUMS') | Should -BeTrue
    }

    It 'SHA256SUMS donne la bonne somme, au format de sha256sum' {
        $ligne = ([System.IO.File]::ReadAllText((Join-Path $script:Dist 'SHA256SUMS'))).TrimEnd("`n")
        $attendu = (Get-FileHash -LiteralPath $script:Zip -Algorithm SHA256).Hash.ToLowerInvariant()
        $ligne | Should -Be ($attendu + '  TechKnife-' + $script:Version + '.zip')
    }

    It 'annonce la taille et la somme du paquet' {
        $script:Sortie | Should -Match 'TechKnife-\d+\.\d+\.\d+\.zip'
        $script:Sortie | Should -Match 'SHA-256 : [0-9a-f]{64}'
    }
}

Describe 'Contenu du paquet' {
    It 'tout est rangé dans un dossier TechKnife/' {
        @($script:Entrees | Where-Object { $_ -notlike 'TechKnife/*' }) | Should -BeNullOrEmpty
    }

    It 'contient les fichiers d''exécution et la documentation utilisateur' {
        foreach ($f in @('Launch.cmd', 'Launch.ps1', 'launch.sh', 'VERSION', 'README.md', 'LICENSE', 'THIRD_PARTY.md',
                'CHANGELOG.md', 'core/TechKnife.Core.psm1', 'core/techknife-core.sh', 'core/liens-corrections.tsv',
                'modules/diagnostic/Test-TKNetworkDiagnostic.ps1', 'modules/linux/tk-system-info.sh', 'config/seuils.psd1',
                'templates/Module-Template.ps1', 'docs/guide-utilisateur.md', 'docs/faq.md', 'docs/usage-responsable.md',
                'docs/installation-cle-usb.md')) {
            $script:Entrees | Should -Contain ('TechKnife/' + $f)
        }
    }

    It 'exclut tests, outils, CI, notes, fichiers cachés et documentation des contributeurs' {
        foreach ($e in $script:Entrees) {
            $relatif = $e.Substring('TechKnife/'.Length)
            $relatif | Should -Not -Match '^(tests|tools|\.github|\.notes|dist|logs|reports)/'
            $relatif | Should -Not -Match '(^|/)\.'
            $relatif | Should -Not -Match '^docs/(tutoriel/|decisions\.md|developpement\.md|creer-un-module\.md)'
        }
    }

    It 'préserve les octets : BOM et CRLF pour PowerShell et Launch.cmd, LF sans BOM pour Bash' {
        foreach ($f in @('Launch.ps1', 'Launch.cmd', 'launch.sh', 'core/TechKnife.Core.psm1', 'core/techknife-core.sh')) {
            $dansZip = Read-TKZipEntryByte -Nom ('TechKnife/' + $f)
            $surDisque = [System.IO.File]::ReadAllBytes([System.IO.Path]::Combine($script:Racine, $f))
            [System.Convert]::ToBase64String($dansZip) | Should -Be ([System.Convert]::ToBase64String($surDisque)) -Because $f
        }
        $ps1 = Read-TKZipEntryByte -Nom 'TechKnife/Launch.ps1'
        @($ps1[0], $ps1[1], $ps1[2]) | Should -Be @(0xEF, 0xBB, 0xBF)
        [System.Text.Encoding]::UTF8.GetString($ps1) | Should -Match "`r`n"
        [System.Text.Encoding]::UTF8.GetString((Read-TKZipEntryByte -Nom 'TechKnife/Launch.cmd')) | Should -Match "`r`n"
        $sh = [System.Text.Encoding]::UTF8.GetString((Read-TKZipEntryByte -Nom 'TechKnife/launch.sh'))
        $sh | Should -Not -Match "`r"
        $sh | Should -Match '^#!/usr/bin/env bash'
    }
}

Describe 'Contrôles automatiques du paquet' {
    It 'un contenu conforme ne donne aucune anomalie' {
        $e = @(
            [pscustomobject]@{ Path = 'TechKnife/Launch.cmd'; Length = 300 },
            [pscustomobject]@{ Path = 'TechKnife/docs/guide-utilisateur.md'; Length = 4000 }
        )
        @(Test-TKPackageEntry -Entries $e) | Should -BeNullOrEmpty
    }

    It 'signale les noms interdits sur FAT32, les chemins trop longs et les fichiers exclus' {
        $e = @(
            [pscustomobject]@{ Path = 'TechKnife/docs/a:b.md'; Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/docs/question?.md'; Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/fin-par-un-point.'; Length = 1 },
            [pscustomobject]@{ Path = ('TechKnife/' + ('d' * 195) + '.md'); Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/tests/pester/A.Tests.ps1'; Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/.github/workflows/ci.yml'; Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/core/.cache'; Length = 1 }
        )
        $a = @(Test-TKPackageEntry -Entries $e) -join "`n"
        $a | Should -Match 'a:b\.md'
        $a | Should -Match 'question\?\.md'
        $a | Should -Match 'fin-par-un-point'
        $a | Should -Match '200 caractères'
        $a | Should -Match 'tests/pester'
        $a | Should -Match '\.github'
        $a | Should -Match 'core/\.cache'
    }

    It 'signale deux noms qui ne diffèrent que par la casse (FAT32 ne les distingue pas)' {
        $e = @(
            [pscustomobject]@{ Path = 'TechKnife/README.md'; Length = 1 },
            [pscustomobject]@{ Path = 'TechKnife/readme.md'; Length = 1 }
        )
        (@(Test-TKPackageEntry -Entries $e) -join "`n") | Should -Match 'casse'
    }

    It 'signale un paquet de plus de 50 Mo' {
        $e = @([pscustomobject]@{ Path = 'TechKnife/gros.bin'; Length = 51MB })
        (@(Test-TKPackageEntry -Entries $e) -join "`n") | Should -Match '50 Mo'
    }
}

Describe 'Sélection des fichiers hors dépôt git (copie sans .git, zip téléchargé)' {
    It 'retient les mêmes fichiers depuis le disque, sans fichier caché ni dossier exclu' {
        $r = Join-Path $TestDrive 'sans-git'
        foreach ($f in @('Launch.ps1', 'VERSION', 'core/a.psm1', 'core/.cache', 'tests/b.Tests.ps1', 'logs/c.log',
                'docs/faq.md', 'docs/decisions.md', 'modules/linux/d.sh')) {
            $chemin = [System.IO.Path]::Combine($r, $f.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $chemin) -Force
            Set-Content -LiteralPath $chemin -Value 'x'
        }
        $noms = @(Get-TKPackageFile -Root $r | ForEach-Object { $_.Path })
        ($noms -join ',') | Should -Be 'TechKnife/Launch.ps1,TechKnife/VERSION,TechKnife/core/a.psm1,TechKnife/docs/faq.md,TechKnife/modules/linux/d.sh'
    }
}

Describe 'Construction avec un dossier .git mais sans git installé' {
    It 'construit le paquet depuis le disque, daté par le fichier VERSION' {
        $r = Join-Path $TestDrive 'git-absent'
        foreach ($f in @('Launch.ps1', 'VERSION', 'core/a.psm1', '.git/HEAD')) {
            $chemin = [System.IO.Path]::Combine($r, $f.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
            $null = New-Item -ItemType Directory -Path (Split-Path -Parent $chemin) -Force
            Set-Content -LiteralPath $chemin -Value 'x'
        }
        Set-Content -LiteralPath (Join-Path $r 'VERSION') -Value '9.8.7'
        $cheminOrigine = $env:PATH
        try {
            $env:PATH = Join-Path $TestDrive 'aucun-outil'
            $sortie = @(Invoke-TKPackage -Root $r -OutputDirectory (Join-Path $r 'dist'))
        }
        finally {
            $env:PATH = $cheminOrigine
        }
        ($sortie -join "`n") | Should -Match 'TechKnife-9\.8\.7\.zip'
        Test-Path -LiteralPath ([System.IO.Path]::Combine($r, 'dist', 'SHA256SUMS')) | Should -BeTrue
    }
}

Describe 'Paquet extrait sur une « clé » au nom difficile' {
    BeforeAll {
        $script:Cle = Join-Path $TestDrive 'Clé USB (essai) 2'
        [System.IO.Compression.ZipFile]::ExtractToDirectory($script:Zip, $script:Cle)
        $script:Extrait = Join-Path $script:Cle 'TechKnife'
    }

    It 'Launch.ps1 -List fonctionne depuis le dossier extrait' {
        $sortie = (& $script:Moteur -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:Extrait 'Launch.ps1') -List 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0 -Because $sortie
        $sortie | Should -Match '\[N1\]'
        $sortie | Should -Not -Match 'inconnue'
    }

    It 'bash launch.sh --list fonctionne depuis le dossier extrait' -Skip:(-not $script:BashTestable) {
        $sortie = (& bash (Join-Path $script:Extrait 'launch.sh') --list 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0 -Because $sortie
        $sortie | Should -Match 'tk-system-info'
    }
}
