# Tests des modules d'exemple du guide docs/creer-un-module.md (dossier docs/tutoriel).
# Le guide reprend des extraits de ces fichiers (tools/Sync-TKDocExtract.ps1) : ces tests
# garantissent que le code montré aux contributeurs fonctionne vraiment.

# region extrait tests-entete
BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Tutoriel = Join-Path (Join-Path $script:Racine 'docs') 'tutoriel'
    # Une seule copie du core en mémoire, sinon Mock -ModuleName TechKnife.Core échoue.
    Get-Module -Name TechKnife.Core | Remove-Module -Force
    . (Join-Path $script:Tutoriel 'Get-TKTutorialDiagnostic.ps1')
    $script:RacineOrigine = $env:TK_ROOT
}
# endregion extrait
AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

# region extrait tests-evaluation
Describe 'Tutoriel : évaluations du diagnostic' {
    It 'PowerShell <Version> : <Statut>' -ForEach @(
        @{ Version = '5.1'; Statut = 'OK' },
        @{ Version = '7.4.6'; Statut = 'OK' },
        @{ Version = '4.0'; Statut = 'Critique' }
    ) {
        (Get-TKTutoPowerShellCheck -Version $Version).Status | Should -Be $Statut
    }

    It 'dossier d''exemple : absent ou 20 fichiers OK ; 21 fichiers « à surveiller » avec sa correction' {
        (Get-TKTutoFolderCheck -Count -1).Status | Should -Be 'OK'
        (Get-TKTutoFolderCheck -Count 20).Status | Should -Be 'OK'
        $c = Get-TKTutoFolderCheck -Count 21
        $c.Status | Should -Be 'Attention'
        $c.Remediation | Should -Be 'Clear-TKTutorialFolder'
        $c.Advice.Count | Should -BeGreaterThan 0
    }

    It 'la lecture est simulée dans les tests : aucun accès au vrai dossier' {
        Mock Get-TKTutoFileCount { 42 }
        $resultats = @(Invoke-TKChecks -Checks (Get-TKTutorialChecks) -NoProgress)
        @($resultats | Where-Object { $_.Id -eq 'tutoriel-dossier' })[0].Status | Should -Be 'Attention'
    }
}
# endregion extrait

Describe 'Tutoriel : lancement réel par le launcher' {
    BeforeAll {
        # Racine TechKnife temporaire, avec espaces : core/ et les deux modules d'exemple.
        $script:RacineT = Join-Path $TestDrive 'Clé USB (tutoriel)'
        $null = New-Item -ItemType Directory -Path $script:RacineT -Force
        Copy-Item -LiteralPath (Join-Path $script:Racine 'core') -Destination $script:RacineT -Recurse
        Copy-Item -LiteralPath (Join-Path $script:Racine 'Launch.ps1') -Destination $script:RacineT
        foreach ($c in @(@('diagnostic', 'Get-TKTutorialDiagnostic.ps1'), @('correction', 'Clear-TKTutorialFolder.ps1'))) {
            $dossier = [System.IO.Path]::Combine($script:RacineT, 'modules', $c[0])
            $null = New-Item -ItemType Directory -Path $dossier -Force
            Copy-Item -LiteralPath (Join-Path $script:Tutoriel $c[1]) -Destination $dossier
        }
        $script:Moteur = (Get-Process -Id $PID).Path
        $script:LaunchT = Join-Path $script:RacineT 'Launch.ps1'
    }

    It 'déposé dans modules/, le launcher découvre les deux modules sans modification' {
        $sortie = (& $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:LaunchT -List 2>&1) -join "`n"
        $LASTEXITCODE | Should -Be 0
        $sortie | Should -Match 'Diagnostic : \[N1\] Tutoriel : exemple de diagnostic \(Get-TKTutorialDiagnostic\)'
        $sortie | Should -Match 'Correction : \[N1\] Tutoriel : vider le dossier d''exemple \[MODIFIE\] \(Clear-TKTutorialFolder\)'
    }

    It 'le diagnostic s''exécute et enregistre ses deux vérifications' {
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:LaunchT -Module 'Get-TKTutorialDiagnostic' 2>&1
        $LASTEXITCODE | Should -Be 0
        $f = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineT 'logs') -Filter 'resultats-Get-TKTutorialDiagnostic-*.json')
        $f.Count | Should -Be 1
        @((Read-TKCheckResults -Path $f[0].FullName).Checks | ForEach-Object { $_.Id }) | Should -Be @('tutoriel-powershell', 'tutoriel-dossier')
    }

    It 'la correction se lance en simulation depuis le launcher, sans rien modifier' {
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:LaunchT -Module 'Clear-TKTutorialFolder' -DryRun 2>&1
        # Code 0 si le dossier existe dans TEMP, 2 sinon (prérequis manquant) : jamais 1.
        @(0, 2) | Should -Contain $LASTEXITCODE
        $journal = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineT 'logs') -Filter 'intervention-*.jsonl' |
                ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName) } | ForEach-Object { ($_ | ConvertFrom-Json).type })
        $journal | Should -Not -Contain 'Modification'
    }
}

# region extrait tests-correction
Describe 'Tutoriel : la correction' {
    BeforeAll {
        . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Contrat.ps1')
        $script:Correction = Join-Path $script:Tutoriel 'Clear-TKTutorialFolder.ps1'
        . $script:Correction
    }

    BeforeEach {
        # Dossier créé par le test lui-même, dans TestDrive : jamais le vrai dossier temporaire.
        $script:Parent = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Dossier = Join-Path $script:Parent 'TechKnife-tutoriel'
        $null = New-Item -ItemType Directory -Path $script:Dossier -Force
        1..25 | ForEach-Object { Set-Content -LiteralPath (Join-Path $script:Dossier "f$_.txt") -Value 'x' }
        $script:Voisin = Join-Path $script:Parent 'a-garder.txt'
        Set-Content -LiteralPath $script:Voisin -Value 'ne pas supprimer'
        $env:TK_ROOT = Join-Path $script:Parent 'racine'
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Write-TKCheckText { }
    }

    It 'respecte le contrat des corrections (lecture du code)' {
        (Get-TKContratAnomalie -Path $script:Correction) -join "`n" | Should -BeNullOrEmpty
    }

    It 'simulation : rien n''est supprimé' {
        Invoke-TKTutorialFolder -Folder $script:Dossier -DryRun -Report None | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Dossier -File).Count | Should -Be 25
    }

    It 'appliquée : le dossier est vidé, rien n''est touché à côté' {
        Invoke-TKTutorialFolder -Folder $script:Dossier -Force -Report None | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Dossier -File).Count | Should -Be 0
        Test-Path -LiteralPath $script:Dossier | Should -BeTrue
        Test-Path -LiteralPath $script:Voisin | Should -BeTrue
    }

    It 'un autre dossier que « TechKnife-tutoriel » est refusé (code 2)' {
        Invoke-TKTutorialFolder -Folder $script:Parent -Force -Report None | Should -Be 2
        Test-Path -LiteralPath $script:Voisin | Should -BeTrue
    }
}
# endregion extrait
