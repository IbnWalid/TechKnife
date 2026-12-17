# Tests de modules/correction/Repair-TKSystemFiles.ps1 : intégrité de Windows (DISM et SFC).
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Repair-TKSystemFiles.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Lecture des résultats' {
    It 'pourcentage : « <Ligne> » → <Attendu>' -ForEach @(
        @{ Ligne = '[==========20.0%          ]'; Attendu = 20 }, @{ Ligne = 'La vérification 45% est terminée.'; Attendu = 45 },
        @{ Ligne = '100,0 %'; Attendu = 100 }, @{ Ligne = 'Version : 10.0.26100.1'; Attendu = $null }) {
        Get-TKIntPercent -Line $Ligne | Should -Be $Attendu
    }
    It 'DISM code <Code> « <Texte> » → <Attendu>' -ForEach @(
        @{ Code = 0; Texte = 'No component store corruption detected.'; Attendu = 'sain' },
        @{ Code = 0; Texte = 'The component store is repairable.'; Attendu = 'réparable' },
        @{ Code = 0; Texte = 'The component store cannot be repaired.'; Attendu = 'irréparable' },
        @{ Code = 0; Texte = 'The restore operation completed successfully.'; Attendu = 'réparé' },
        @{ Code = 3010; Texte = 'The restore operation completed successfully.'; Attendu = 'réparé' },
        @{ Code = 740; Texte = 'Elevated permissions are required'; Attendu = 'erreur' }) {
        (Resolve-TKDismResult -ExitCode $Code -Lines @($Texte)).State | Should -Be $Attendu
    }
    It 'DISM : code d''erreur expliqué en clair' {
        (Resolve-TKDismResult -ExitCode -2146498529).Text | Should -Match '0x800F081F.*image de Windows'
        (Resolve-TKDismResult -ExitCode -2146498298).Text | Should -Match '0x800F0906.*Internet'
        (Resolve-TKDismResult -ExitCode 740).Text | Should -Match 'droits administrateur'
        (Resolve-TKDismResult -ExitCode 5).Text | Should -Match 'dism\.log'
    }
    It 'SFC « <Texte> » → <Attendu>' -ForEach @(
        @{ Texte = 'Le programme de protection des ressources Windows n''a trouvé aucune violation d''intégrité.'; Attendu = 'sain' },
        @{ Texte = 'Le programme de protection des ressources Windows a trouvé des fichiers endommagés et les a réparés.'; Attendu = 'réparé' },
        @{ Texte = 'La protection des ressources Windows a trouvé des fichiers endommagés mais n''a pas réussi à réparer certains d''entre eux.'; Attendu = 'non réparé' },
        @{ Texte = 'La protection des ressources Windows a trouvé des fichiers endommagés, mais n''a pas pu réparer certains d''entre eux.'; Attendu = 'non réparé' },
        @{ Texte = 'La protection des ressources Windows n''a pas pu effectuer l''opération demandée.'; Attendu = 'erreur' },
        @{ Texte = 'Une réparation du système est en attente et requiert un redémarrage.'; Attendu = 'erreur' },
        @{ Texte = 'Windows Resource Protection did not find any integrity violations.'; Attendu = 'sain' },
        @{ Texte = 'Windows Resource Protection found corrupt files and successfully repaired them.'; Attendu = 'réparé' },
        @{ Texte = 'Windows Resource Protection found corrupt files but was unable to fix some of them.'; Attendu = 'non réparé' },
        @{ Texte = 'Windows Resource Protection could not perform the requested operation.'; Attendu = 'erreur' },
        @{ Texte = 'Texte inconnu'; Attendu = 'erreur' }) {
        (Resolve-TKSfcResult -ExitCode 0 -Lines @($Texte)).State | Should -Be $Attendu
    }
}

Describe 'Lanceur de DISM et SFC' {
    It 'refuse tout autre exécutable que dism.exe et sfc.exe, sans rien lancer' {
        Mock Invoke-TKNativeCommand { }
        { Invoke-TKIntCommand -FilePath 'cmd.exe' -ArgumentList @('/c', 'ver') -Activity 'x' } | Should -Throw
        Should -Invoke Invoke-TKNativeCommand -Times 0 -Exactly
    }
}

Describe 'Vérifier l''intégrité de Windows' {
    BeforeEach {
        Initialize-TKCorrectionTest
        $script:TKIntMagasin = 'non contrôlé'
        $script:TKIntFichiers = 'non contrôlés'
        $script:Appels = New-Object -TypeName System.Collections.Generic.List[string]
        $script:Dism = 'No component store corruption detected.'
        $script:Sfc = 'Windows Resource Protection did not find any integrity violations.'
        Mock Invoke-TKNativeCommand {
            $operation = [string] $ArgumentList[-1]
            $script:Appels.Add($operation)
            $ligne = $script:Dism
            if ($operation -eq '/RestoreHealth') { $ligne = 'The restore operation completed successfully.' }
            if ($FilePath -eq 'sfc.exe') { $ligne = $script:Sfc }
            [pscustomobject]@{ ExitCode = 0; Lines = @($ligne) }
        }
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $true }
    }
    It 'système sain : pas de réparation, ordre respecté' {
        Invoke-TKSystemFiles -Report None | Should -Be 0
        ($script:Appels -join ' ') | Should -Be '/CheckHealth /ScanHealth /scannow'
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 0 -Exactly -ParameterFilter { $Message -match 'réparation' }
    }
    It 'magasin réparable : question à part, puis réparation avant SFC' {
        $script:Dism = 'The component store is repairable.'
        Invoke-TKSystemFiles -Report None | Should -Be 0
        ($script:Appels -join ' ') | Should -Be '/CheckHealth /ScanHealth /RestoreHealth /scannow'
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 1 -Exactly -ParameterFilter { $Message -match 'réparation' }
        ($script:Textes -join "`n") | Should -Match 'magasin de composants : réparé'
    }
    It 'réparation refusée : SFC est quand même lancé' {
        $script:Dism = 'The component store is repairable.'
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $Message -notmatch 'réparation' }
        Invoke-TKSystemFiles -Report None | Should -Be 0
        ($script:Appels -join ' ') | Should -Be '/CheckHealth /ScanHealth /scannow'
    }
    It '-Force seul ne lance pas la réparation ; -IncludeRestoreHealth l''accepte' {
        $script:Dism = 'The component store is repairable.'
        Invoke-TKSystemFiles -Force -Report None | Should -Be 0
        $script:Appels | Should -Not -Contain '/RestoreHealth'
        Invoke-TKSystemFiles -Force -IncludeRestoreHealth -Report None | Should -Be 0
        $script:Appels | Should -Contain '/RestoreHealth'
    }
    It 'magasin non réparable : réparation ignorée avec la raison' {
        $script:Dism = 'The component store cannot be repaired.'
        Invoke-TKSystemFiles -Report None | Should -Be 0
        $script:Appels | Should -Not -Contain '/RestoreHealth'
        ($script:Textes -join "`n") | Should -Match 'réinstallation'
    }
    It 'fichiers non réparés par SFC : code 1 et suite à donner' {
        $script:Sfc = 'Windows Resource Protection found corrupt files but was unable to fix some of them.'
        Invoke-TKSystemFiles -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'CBS\.log'
    }
    It 'DISM en erreur : arrêt, code 1' {
        Mock Invoke-TKNativeCommand { $script:Appels.Add('x'); [pscustomobject]@{ ExitCode = 5; Lines = @() } }
        Invoke-TKSystemFiles -Report None | Should -Be 1
        $script:Appels.Count | Should -Be 1
    }
    It 'annonce une durée pour chaque étape' {
        foreach ($etape in (Get-TKSystemFilesPlan).Steps) { $etape.Impact | Should -Match 'minute' }
    }
    It 'simulation : aucune commande' {
        Invoke-TKSystemFiles -DryRun -Report None | Should -Be 0
        $script:Appels.Count | Should -Be 0
    }
}
