# Tests de modules/correction/Clear-TKTempFiles.ps1 : nettoyage des fichiers temporaires.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Clear-TKTempFiles.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Dossier temporaire reconnu' {
    BeforeAll {
        foreach ($d in @('Temp', 'Temp/2', 'Documents/Temp', 'Autre')) {
            $null = New-Item -ItemType Directory -Path (Join-Path $TestDrive $d) -Force
        }
    }
    It 'accepte un dossier nommé Temp, et son sous-dossier numéroté (Bureau à distance)' {
        Mock Get-TKTmpProtectedFolder { }
        Test-TKTmpFolder -Path (Join-Path $TestDrive 'Temp') | Should -BeTrue
        Test-TKTmpFolder -Path (Join-Path (Join-Path $TestDrive 'Temp') '2') | Should -BeTrue
    }
    It 'refuse un autre nom, un chemin vide, une racine, un dossier personnel' {
        Mock Get-TKTmpProtectedFolder { Join-Path $TestDrive 'Documents' }
        Test-TKTmpFolder -Path (Join-Path $TestDrive 'Autre') | Should -BeFalse
        Test-TKTmpFolder -Path '' | Should -BeFalse
        Test-TKTmpFolder -Path ([System.IO.Path]::GetPathRoot($TestDrive)) | Should -BeFalse
        Test-TKTmpFolder -Path (Join-Path (Join-Path $TestDrive 'Documents') 'Temp') | Should -BeFalse
    }
    It 'Documents, Bureau et Téléchargements font partie des dossiers protégés' {
        $avant = $env:USERPROFILE
        $env:USERPROFILE = Join-Path $TestDrive 'profil'
        try { @(Get-TKTmpProtectedFolder) | Should -Contain ([System.IO.Path]::Combine($env:USERPROFILE, 'Downloads')) }
        finally { $env:USERPROFILE = $avant }
    }
}

Describe 'Exclusion des dossiers de TechKnife' {
    It 'exclut le repli et une copie de l''outil, pas les autres' {
        $temp = Join-Path $TestDrive 'TempEx'
        $null = New-Item -ItemType Directory -Path (Join-Path $temp 'TechKnife') -Force
        $null = New-Item -ItemType Directory -Path ([System.IO.Path]::Combine($temp, 'outil', 'core')) -Force
        $null = New-Item -ItemType File -Path ([System.IO.Path]::Combine($temp, 'outil', 'core', 'TechKnife.Core.psm1'))
        $null = New-Item -ItemType Directory -Path (Join-Path $temp 'cache') -Force
        $noms = @(Get-TKTmpExclusion -Path $temp | ForEach-Object { Split-Path -Leaf $_ })
        $noms | Should -Contain 'TechKnife'
        $noms | Should -Contain 'outil'
        $noms | Should -Not -Contain 'cache'
    }
}

Describe 'Nettoyage' {
    BeforeEach {
        Initialize-TKCorrectionTest
        # Faux dossiers temporaires, créés par le test.
        $script:Base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Tmp = Join-Path $script:Base 'Temp'
        $script:Win = Join-Path $script:Base 'Windows'
        $script:TmpWin = Join-Path $script:Win 'Temp'
        $null = New-Item -ItemType Directory -Path $script:Tmp, $script:TmpWin -Force
        foreach ($d in @($script:Tmp, $script:TmpWin)) {
            foreach ($f in @(@('vieux.tmp', 30), @('recent.tmp', 1))) {
                $c = Join-Path $d $f[0]
                [System.IO.File]::WriteAllText($c, 'x')
                [System.IO.File]::SetCreationTime($c, (Get-Date).AddDays(-$f[1]))
                [System.IO.File]::SetLastWriteTime($c, (Get-Date).AddDays(-$f[1]))
            }
        }
        $script:EnvAvant = @{ TMP = $env:TMP; TEMP = $env:TEMP; TMPDIR = $env:TMPDIR; SystemRoot = $env:SystemRoot; SystemDrive = $env:SystemDrive }
        $env:TMP = $script:Tmp; $env:TEMP = $script:Tmp; $env:TMPDIR = $script:Tmp
        $env:SystemRoot = $script:Win
        $env:SystemDrive = 'C:'
        # Sécurité : ces tests suppriment vraiment des fichiers, uniquement dans TestDrive.
        foreach ($etape in @((Get-TKTempFilesPlan).Steps[0, 1])) {
            if (-not ([string] $etape.Arguments[0]).StartsWith($script:Base)) {
                throw "Dossier visé hors du test : $($etape.Arguments[0])"
            }
        }
        $script:TKTmpLibre = @()
        $script:Libre = 10GB
        Mock Get-TKTmpFreeSpace { $script:Libre; $script:Libre += 4.2GB }
        Mock Get-TKTmpProtectedFolder { }
        Mock Get-TKTmpRecycleBin { [pscustomobject]@{ Count = 3; Bytes = 2048 } }
        Mock Clear-RecycleBin { }
        Mock Delete-DeliveryOptimizationCache { }
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $true }
    }
    AfterEach {
        foreach ($n in $script:EnvAvant.Keys) { [System.Environment]::SetEnvironmentVariable($n, $script:EnvAvant[$n]) }
    }

    It 'supprime les anciens fichiers des deux dossiers, vide le cache, affiche l''espace libéré' {
        Invoke-TKTempFiles -Force -Report None | Should -Be 0
        foreach ($d in @($script:Tmp, $script:TmpWin)) {
            Test-Path -LiteralPath (Join-Path $d 'vieux.tmp') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path $d 'recent.tmp') | Should -BeTrue
        }
        Should -Invoke Delete-DeliveryOptimizationCache -Times 1 -Exactly
        ($script:Textes -join "`n") | Should -Match '4,2 Go libérés'
    }
    It '-Force laisse la corbeille ; -IncludeRecycleBin la vide' {
        Invoke-TKTempFiles -Force -Report None | Should -Be 0
        Should -Invoke Clear-RecycleBin -Times 0 -Exactly
        Invoke-TKTempFiles -Force -IncludeRecycleBin -Report None | Should -Be 0
        Should -Invoke Clear-RecycleBin -Times 1 -Exactly
    }
    It 'corbeille : question à part ; refusée, elle est conservée' {
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $Message -notmatch 'corbeille' }
        Invoke-TKTempFiles -Report None | Should -Be 0
        Should -Invoke Clear-RecycleBin -Times 0 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 1 -Exactly -ParameterFilter { $Message -match 'corbeille' }
    }
    It 'corbeille vide : aucune question' {
        Mock Get-TKTmpRecycleBin { [pscustomobject]@{ Count = 0; Bytes = 0 } }
        Invoke-TKTempFiles -Report None | Should -Be 0
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 0 -Exactly -ParameterFilter { $Message -match 'corbeille' }
    }
    It 'sans droits administrateur : seul le dossier de l''utilisateur est nettoyé' {
        Mock Test-TKAdmin { $false }
        Invoke-TKTempFiles -Force -Report None | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:Tmp 'vieux.tmp') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:TmpWin 'vieux.tmp') | Should -BeTrue
        Should -Invoke Delete-DeliveryOptimizationCache -Times 0 -Exactly
    }
    It 'TEMP mal réglé (pas un dossier Temp) : rien n''y est supprimé' {
        $autre = Join-Path $script:Base 'Donnees'
        $null = New-Item -ItemType Directory -Path $autre
        Copy-Item -LiteralPath (Join-Path $script:Tmp 'vieux.tmp') -Destination $autre
        $env:TMP = $autre; $env:TEMP = $autre; $env:TMPDIR = $autre
        Mock Get-TKThreshold { 0 }
        Invoke-TKTempFiles -Force -Report None | Should -Be 0
        Test-Path -LiteralPath (Join-Path $autre 'vieux.tmp') | Should -BeTrue
    }
    It 'simulation : aperçu, rien n''est supprimé' {
        Invoke-TKTempFiles -DryRun -Report None | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:Tmp 'vieux.tmp') | Should -BeTrue
        Should -Invoke Clear-RecycleBin -Times 0 -Exactly
        Should -Invoke Delete-DeliveryOptimizationCache -Times 0 -Exactly
        ($script:Textes -join "`n") | Should -Match '1 fichier\(s\) de plus de 7 jours'
    }
    It 'hors Windows : code 2' {
        Mock Test-TKIsWindows { $false }
        Invoke-TKTempFiles -Force -Report None | Should -Be 2
    }
}
