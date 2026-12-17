# Tests du socle TechKnife : lecture de l'en-tête .TOOLKIT et découverte des modules.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force

    # Écrit un fichier de module de test avec les fins de ligne demandées.
    function Write-ModuleTest {
        param([string] $Chemin, [string[]] $Lignes, [string] $FinDeLigne = "`r`n")
        $dossier = Split-Path -Parent $Chemin
        if (-not (Test-Path -LiteralPath $dossier)) {
            $null = New-Item -ItemType Directory -Path $dossier -Force
        }
        $utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
        [System.IO.File]::WriteAllText($Chemin, (($Lignes -join $FinDeLigne) + $FinDeLigne), $utf8)
    }

    function Get-EnTete {
        param(
            [string] $Name = 'Fiche système',
            [string] $Category = 'Diagnostic',
            [string] $Level = 'N1',
            [string] $Platform = 'Windows',
            [string] $RequiresAdmin = 'false',
            [string] $ModifiesSystem = 'false'
        )
        $lignes = @('# .TOOLKIT')
        if ($Name) { $lignes += "# Name: $Name" }
        if ($Category) { $lignes += "# Category: $Category" }
        if ($Level) { $lignes += "# Level: $Level" }
        if ($Platform) { $lignes += "# Platform: $Platform" }
        $lignes += "# RequiresAdmin: $RequiresAdmin"
        $lignes += "# ModifiesSystem: $ModifiesSystem"
        $lignes += '# Description: Résumé matériel et logiciel de la machine.'
        $lignes += '# .ENDTOOLKIT'
        return $lignes
    }
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Get-TKModuleInfo' {
    BeforeEach {
        $null = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Mock -ModuleName TechKnife.Core Write-TKLog { }
    }

    It 'lit un en-tête valide (fins de ligne <Nom>)' -ForEach @(
        @{ Nom = 'CRLF'; Fin = "`r`n" }, @{ Nom = 'LF'; Fin = "`n" }
    ) {
        $fichier = Join-Path $TestDrive "Valide-$Nom.ps1"
        Write-ModuleTest -Chemin $fichier -FinDeLigne $Fin -Lignes (@('#Requires -Version 5.1') + (Get-EnTete -RequiresAdmin 'True') + @('param()', 'Write-Output 1'))
        $info = Get-TKModuleInfo -Path $fichier
        $info.Name | Should -Be 'Fiche système'
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.Platform | Should -Be 'Windows'
        $info.RequiresAdmin | Should -BeTrue
        $info.RequiresAdmin | Should -BeOfType [bool]
        $info.ModifiesSystem | Should -BeFalse
        $info.ModifiesSystem | Should -BeOfType [bool]
        $info.Description | Should -Be 'Résumé matériel et logiciel de la machine.'
        $info.Path | Should -Be $fichier
        $info.Id | Should -Be "Valide-$Nom"
        $info.Type | Should -Be 'PowerShell'
    }

    It 'lit l''en-tête d''un script Bash' {
        $fichier = Join-Path $TestDrive 'tk-test.sh'
        Write-ModuleTest -Chemin $fichier -FinDeLigne "`n" -Lignes (@('#!/usr/bin/env bash') + (Get-EnTete -Platform 'Linux'))
        $info = Get-TKModuleInfo -Path $fichier
        $info.Platform | Should -Be 'Linux'
        $info.Type | Should -Be 'Bash'
    }

    It 'renvoie $null et journalise un avertissement si <Champ> manque' -ForEach @(
        @{ Champ = 'Name' }, @{ Champ = 'Category' }, @{ Champ = 'Platform' }
    ) {
        $parametres = @{}
        $parametres[$Champ] = ''
        $fichier = Join-Path $TestDrive "Incomplet-$Champ.ps1"
        Write-ModuleTest -Chemin $fichier -Lignes (Get-EnTete @parametres)
        Get-TKModuleInfo -Path $fichier | Should -BeNullOrEmpty
        Should -Invoke -ModuleName TechKnife.Core Write-TKLog -Times 1 -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'renvoie $null sans en-tête' {
        $fichier = Join-Path $TestDrive 'SansEnTete.ps1'
        Write-ModuleTest -Chemin $fichier -Lignes @('# Un script ordinaire', 'Write-Output 1')
        Get-TKModuleInfo -Path $fichier | Should -BeNullOrEmpty
        Should -Invoke -ModuleName TechKnife.Core Write-TKLog -Times 1 -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'ignore un en-tête placé après la ligne 30' {
        $fichier = Join-Path $TestDrive 'Tardif.ps1'
        $remplissage = 1..30 | ForEach-Object { "# ligne $_" }
        Write-ModuleTest -Chemin $fichier -Lignes (@($remplissage) + (Get-EnTete))
        Get-TKModuleInfo -Path $fichier | Should -BeNullOrEmpty
    }

    It 'ignore un en-tête placé dans un bloc <# #>' {
        $fichier = Join-Path $TestDrive 'DansBloc.ps1'
        $lignes = @('<#') + (Get-EnTete) + @('#>')
        Write-ModuleTest -Chemin $fichier -Lignes $lignes
        Get-TKModuleInfo -Path $fichier | Should -BeNullOrEmpty
    }

    It 'renvoie $null si <Champ> vaut « <Valeur> »' -ForEach @(
        @{ Champ = 'Level'; Valeur = 'N9' },
        @{ Champ = 'Platform'; Valeur = 'MacOS' },
        @{ Champ = 'RequiresAdmin'; Valeur = 'peut-être' },
        @{ Champ = 'ModifiesSystem'; Valeur = 'oui' }
    ) {
        $parametres = @{}
        $parametres[$Champ] = $Valeur
        $fichier = Join-Path $TestDrive "Invalide-$Champ.ps1"
        Write-ModuleTest -Chemin $fichier -Lignes (Get-EnTete @parametres)
        Get-TKModuleInfo -Path $fichier | Should -BeNullOrEmpty
        Should -Invoke -ModuleName TechKnife.Core Write-TKLog -Times 1 -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'considère par prudence qu''un module sans ModifiesSystem modifie le système' {
        $fichier = Join-Path $TestDrive 'SansModifies.ps1'
        $lignes = Get-EnTete | Where-Object { $_ -notlike '# ModifiesSystem*' }
        Write-ModuleTest -Chemin $fichier -Lignes $lignes
        (Get-TKModuleInfo -Path $fichier).ModifiesSystem | Should -BeTrue
    }

    It 'ne plante pas sur un fichier inexistant' {
        { Get-TKModuleInfo -Path (Join-Path $TestDrive 'absent.ps1') -ErrorAction Stop } | Should -Not -Throw
        Get-TKModuleInfo -Path (Join-Path $TestDrive 'absent.ps1') | Should -BeNullOrEmpty
    }
}

Describe 'Get-TKModules' {
    BeforeEach {
        $null = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Mock -ModuleName TechKnife.Core Write-TKLog { }
        $script:RacineTK = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $modules = Join-Path $script:RacineTK 'modules'
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'reseau') 'Test-B.ps1') -Lignes (Get-EnTete -Name 'Zeta réseau' -Category 'Réseau')
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'reseau') 'Test-A.ps1') -Lignes (Get-EnTete -Name 'Alpha réseau' -Category 'Réseau')
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'diagnostic') 'Test-C.ps1') -Lignes (Get-EnTete -Name 'Fiche' -Category 'Diagnostic')
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'linux') 'tk-d.sh') -FinDeLigne "`n" -Lignes (@('#!/usr/bin/env bash') + (Get-EnTete -Name 'Infos Linux' -Category 'Diagnostic' -Platform 'Linux'))
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'commun') 'Test-E.ps1') -Lignes (Get-EnTete -Name 'Commun' -Category 'Outils' -Platform 'All')
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'divers') 'Casse.ps1') -Lignes @('# pas d''en-tête')
        Write-ModuleTest -Chemin (Join-Path (Join-Path $modules 'divers') 'notes.txt') -Lignes (Get-EnTete -Name 'Pas un module')
    }

    It 'filtre par plateforme Windows et trie par catégorie puis par nom' {
        $liste = @(Get-TKModules -Root $script:RacineTK -Platform Windows)
        ($liste | ForEach-Object { $_.Name }) -join '|' | Should -Be 'Fiche|Commun|Alpha réseau|Zeta réseau'
    }

    It 'place les corrections après les autres catégories' {
        $dossier = Join-Path (Join-Path $script:RacineTK 'modules') 'correction'
        Write-ModuleTest -Chemin (Join-Path $dossier 'Clear-TKTest.ps1') -Lignes (Get-EnTete -Name 'Aaa' -Category 'Correction' -ModifiesSystem 'true')
        $liste = @(Get-TKModules -Root $script:RacineTK -Platform Windows)
        ($liste | ForEach-Object { $_.Name }) -join '|' | Should -Be 'Fiche|Commun|Alpha réseau|Zeta réseau|Aaa'
    }

    It 'filtre par plateforme Linux (modules All inclus)' {
        $liste = @(Get-TKModules -Root $script:RacineTK -Platform Linux)
        ($liste | ForEach-Object { $_.Name }) -join '|' | Should -Be 'Infos Linux|Commun'
    }

    It 'ignore les fichiers sans en-tête ou d''un autre type sans s''arrêter' {
        $liste = @(Get-TKModules -Root $script:RacineTK -Platform Windows)
        $liste.Name | Should -Not -Contain 'Pas un module'
        $liste.Count | Should -Be 4
    }

    It 'renvoie une liste vide pour un dossier de modules vide ou absent' {
        $vide = Join-Path $TestDrive 'vide'
        $null = New-Item -ItemType Directory -Path (Join-Path $vide 'modules') -Force
        @(Get-TKModules -Root $vide -Platform Windows).Count | Should -Be 0
        @(Get-TKModules -Root (Join-Path $TestDrive 'inexistant') -Platform Windows).Count | Should -Be 0
    }
}
