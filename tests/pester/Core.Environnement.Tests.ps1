# Tests du socle TechKnife : détection de l'environnement (core/TechKnife.Core.psm1).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:CheminCore = Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1'
    Import-Module -Name $script:CheminCore -Force
    # Référence indépendante de la fonction testée : plateforme vue par .NET.
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'TechKnife.Core' {
    It 'déclare la version 0.1.0' {
        InModuleScope TechKnife.Core { $script:TKVersion } | Should -Be '0.1.0'
    }
}

Describe 'Test-TKIsWindows' {
    It 'renvoie un booléen' {
        Test-TKIsWindows | Should -BeOfType [bool]
    }

    It 'renvoie $true sous Windows (5.1 Desktop ou 7) et $false ailleurs' {
        Test-TKIsWindows | Should -Be $script:SurWindows
    }
}

Describe 'Test-TKAdmin' {
    It 'renvoie un booléen sans erreur' {
        { Test-TKAdmin -ErrorAction Stop } | Should -Not -Throw
        Test-TKAdmin | Should -BeOfType [bool]
    }

    It 'renvoie $false hors Windows, sans erreur' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $false }
        { Test-TKAdmin -ErrorAction Stop } | Should -Not -Throw
        Test-TKAdmin | Should -BeFalse
    }

    It 'renvoie $false hors Windows sur la machine réelle' -Skip:([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        Test-TKAdmin | Should -BeFalse
    }
}
