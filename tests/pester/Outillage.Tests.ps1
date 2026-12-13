# Tests de l'outillage qualité : réglages PSScriptAnalyzer et script tools/Invoke-Lint.ps1.
# Les fichiers de tests/fixtures/ sont volontairement fautifs.

BeforeDiscovery {
    # PSScriptAnalyzer peut manquer (ex. Windows PowerShell 5.1 sans le module) :
    # les tests qui en dépendent sont alors ignorés, pas en échec.
    $script:SansAnalyseur = -not (Get-Module -ListAvailable -Name PSScriptAnalyzer)
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Reglages = Join-Path $script:Racine 'PSScriptAnalyzerSettings.psd1'
    $script:Fixtures = Join-Path (Join-Path $script:Racine 'tests') 'fixtures'
    $script:ScriptLint = Join-Path (Join-Path $script:Racine 'tools') 'Invoke-Lint.ps1'
    $script:ScriptTests = Join-Path (Join-Path $script:Racine 'tools') 'Invoke-Tests.ps1'
    # Même moteur que celui qui exécute les tests (pwsh 7 ou powershell.exe 5.1).
    $script:Moteur = (Get-Process -Id $PID).Path

    function Invoke-LintEnfant {
        param([string] $Chemin)
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:ScriptLint -Path $Chemin 2>&1
        return $LASTEXITCODE
    }
}

Describe 'PSScriptAnalyzerSettings.psd1' {
    It 'se charge sans erreur' {
        { Import-PowerShellDataFile -Path $script:Reglages } | Should -Not -Throw
    }

    It 'garde les règles par défaut' {
        $donnees = Import-PowerShellDataFile -Path $script:Reglages
        $donnees.IncludeDefaultRules | Should -BeTrue
    }

    It 'vérifie la compatibilité de syntaxe 5.1 et 7' {
        $donnees = Import-PowerShellDataFile -Path $script:Reglages
        $regle = $donnees.Rules.PSUseCompatibleSyntax
        $regle.Enable | Should -BeTrue
        $regle.TargetVersions | Should -Contain '5.1'
        $regle.TargetVersions | Should -Contain '7.0'
    }

    It 'impose le BOM pour les fichiers avec accents' {
        $donnees = Import-PowerShellDataFile -Path $script:Reglages
        $donnees.ExcludeRules | Should -Not -Contain 'PSUseBOMForUnicodeEncodedFile'
        $donnees.Severity | Should -Contain 'Warning'
    }
}

Describe 'PSScriptAnalyzerSettings.psd1 : sévérités' {
    It 'conserve les erreurs d''analyse syntaxique (ParseError)' {
        $donnees = Import-PowerShellDataFile -Path $script:Reglages
        $donnees.Severity | Should -Contain 'ParseError'
    }
}

Describe 'Détection des fichiers fautifs' -Skip:$script:SansAnalyseur {
    BeforeAll {
        Import-Module PSScriptAnalyzer -ErrorAction Stop
    }

    It 'signale les alias' {
        $fichier = Join-Path $script:Fixtures 'Fautif-Alias.ps1'
        $resultats = Invoke-ScriptAnalyzer -Path $fichier -Settings $script:Reglages
        $resultats.RuleName | Should -Contain 'PSAvoidUsingCmdletAliases'
    }

    It "signale l'absence de BOM dans un fichier avec accents" {
        $fichier = Join-Path $script:Fixtures 'Fautif-SansBom.ps1'
        $resultats = Invoke-ScriptAnalyzer -Path $fichier -Settings $script:Reglages
        $resultats.RuleName | Should -Contain 'PSUseBOMForUnicodeEncodedFile'
    }

    # Double comportement attendu selon le moteur qui exécute l'analyse :
    # - PowerShell 7 lit l'opérateur ?? ; c'est la règle PSUseCompatibleSyntax qui le signale ;
    # - Windows PowerShell 5.1 ne sait pas lire le fichier : l'analyseur rend une ParseError.
    # Dans les deux cas, la syntaxe incompatible 5.1 est bien détectée.
    It 'signale une syntaxe absente de PowerShell 5.1 (PS 7 : PSUseCompatibleSyntax, PS 5.1 : ParseError)' {
        $fichier = Join-Path $script:Fixtures 'Fautif-Syntaxe7.ps1'
        $resultats = @(Invoke-ScriptAnalyzer -Path $fichier -Settings $script:Reglages)
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $resultats.RuleName | Should -Contain 'PSUseCompatibleSyntax'
        }
        else {
            ($resultats | ForEach-Object { [string] $_.Severity }) | Should -Contain 'ParseError'
        }
    }
}

Describe 'tools/Invoke-Lint.ps1' -Skip:$script:SansAnalyseur {
    It 'retourne un code non nul sur un fichier fautif' {
        $dossier = Join-Path $TestDrive 'fautif'
        $null = New-Item -ItemType Directory -Path $dossier
        Copy-Item -Path (Join-Path $script:Fixtures 'Fautif-Alias.ps1') -Destination $dossier
        Invoke-LintEnfant -Chemin $dossier | Should -Not -Be 0
    }

    It 'retourne un code non nul sur un fichier syntaxiquement invalide (ParseError)' {
        $dossier = Join-Path $TestDrive 'invalide'
        $null = New-Item -ItemType Directory -Path $dossier
        Copy-Item -Path (Join-Path $script:Fixtures 'Fautif-Invalide.ps1') -Destination $dossier
        Invoke-LintEnfant -Chemin $dossier | Should -Not -Be 0
    }

    It 'retourne 0 sur un dossier propre' {
        $dossier = Join-Path $TestDrive 'propre'
        $null = New-Item -ItemType Directory -Path $dossier
        Set-Content -Path (Join-Path $dossier 'Propre.ps1') -Value "Get-ChildItem -Path .`r`n"
        Invoke-LintEnfant -Chemin $dossier | Should -Be 0
    }

    It 'ignore le dossier tests/fixtures' {
        $dossier = Join-Path $TestDrive 'avecfixtures'
        $sousDossier = Join-Path (Join-Path $dossier 'tests') 'fixtures'
        $null = New-Item -ItemType Directory -Path $sousDossier -Force
        Copy-Item -Path (Join-Path $script:Fixtures 'Fautif-Alias.ps1') -Destination $sousDossier
        Set-Content -Path (Join-Path $dossier 'Propre.ps1') -Value "Get-ChildItem -Path .`r`n"
        Invoke-LintEnfant -Chemin $dossier | Should -Be 0
    }
}

Describe 'tools/Invoke-Tests.ps1' {
    BeforeAll {
        function Invoke-TestsEnfant {
            param([string] $Fichier, [string] $Resultat)
            $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:ScriptTests -Path $Fichier -ResultPath $Resultat 2>&1
            return $LASTEXITCODE
        }
    }

    It 'retourne 0 et écrit le fichier de résultats quand les tests passent' {
        $fichier = Join-Path $TestDrive 'Reussi.Tests.ps1'
        Set-Content -Path $fichier -Value "Describe 'D' { It 'passe' { 1 | Should -Be 1 } }"
        $resultat = Join-Path (Join-Path $TestDrive 'sortie') 'reussi.xml'
        Invoke-TestsEnfant -Fichier $fichier -Resultat $resultat | Should -Be 0
        $resultat | Should -Exist
        ([xml](Get-Content -Path $resultat -Raw)).DocumentElement | Should -Not -BeNullOrEmpty
    }

    It 'retourne 1 quand un test échoue' {
        $fichier = Join-Path $TestDrive 'Echoue.Tests.ps1'
        Set-Content -Path $fichier -Value "Describe 'D' { It 'echoue' { 1 | Should -Be 2 } }"
        $resultat = Join-Path $TestDrive 'echoue.xml'
        Invoke-TestsEnfant -Fichier $fichier -Resultat $resultat | Should -Be 1
        $resultat | Should -Exist
    }
}
