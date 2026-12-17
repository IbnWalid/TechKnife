# Tests de modules/correction/Restart-TKExplorer.ps1 : Explorateur Windows.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Restart-TKExplorer.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Redémarrer l''Explorateur' {
    BeforeEach {
        Initialize-TKCorrectionTest
        $script:Present = $true
        Mock Test-TKAdmin { $false }
        Mock Test-TKExplorerDesktop { $true }
        Mock Get-TKExplorerWindowCount { 4 }
        Mock Get-TKExplorerProcess { if ($script:Present) { [pscustomobject]@{ Id = 4242 } } }
        Mock Start-Sleep { }
        Mock Stop-Process { }
        Mock explorer.exe { $script:Present = $true }
    }
    BeforeAll {
        # Remplaçant : l'Explorateur réel n'est jamais lancé, et il n'existe pas sous Linux.
        function explorer.exe { }
    }

    It 'prévient pour les fenêtres ouvertes, ferme l''Explorateur, attend son retour' {
        $plan = Get-TKExplorerPlan
        $plan.Steps[0].Script = { $script:Present = $true; Stop-Process -Id 4242 }
        Invoke-TKRemediation -Plan $plan -Root $env:TK_ROOT -Force -Report None | Should -Be 0
        Should -Invoke Stop-Process -Times 1 -Exactly
        Should -Invoke explorer.exe -Times 0 -Exactly
        ($script:Textes -join "`n") | Should -Match '4 fenêtre\(s\) de dossier'
        ($script:Textes -join "`n") | Should -Match 'fenêtres de dossiers vont se fermer'
    }
    It 'Windows ne le relance pas : le module le relance' {
        $script:Present = $false
        Invoke-TKExplorer -Force -Report None | Should -Be 0
        Should -Invoke explorer.exe -Times 1 -Exactly
        Should -Invoke Stop-Process -Times 0 -Exactly
    }
    It 'session administrateur : ne le relance pas avec ces droits, explique quoi faire, code 1' {
        $script:Present = $false
        Mock Test-TKAdmin { $true }
        Invoke-TKExplorer -Force -Report None | Should -Be 1
        Should -Invoke explorer.exe -Times 0 -Exactly
        ($script:Textes -join "`n") | Should -Match 'Ctrl\+Maj\+Échap'
    }
    It 'ne revient pas du tout : code 1' {
        $script:Present = $false
        Mock explorer.exe { }
        Invoke-TKExplorer -Force -Report None | Should -Be 1
    }
    It 'session sans bureau : code 2' {
        Mock Test-TKExplorerDesktop { $false }
        Invoke-TKExplorer -Force -Report None | Should -Be 2
    }
    It 'simulation : rien n''est fermé' {
        Invoke-TKExplorer -DryRun -Report None | Should -Be 0
        Should -Invoke Stop-Process -Times 0 -Exactly
        Should -Invoke explorer.exe -Times 0 -Exactly
    }
}
