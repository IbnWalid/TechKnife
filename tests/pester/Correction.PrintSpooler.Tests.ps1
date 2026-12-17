# Tests de modules/correction/Repair-TKPrintSpooler.ps1 : spouleur d'impression.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Repair-TKPrintSpooler.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Débloquer l''impression' {
    BeforeEach {
        Initialize-TKCorrectionTest
        $script:Win = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Dossier = [System.IO.Path]::Combine($script:Win, 'System32', 'spool', 'PRINTERS')
        $null = New-Item -ItemType Directory -Path $script:Dossier -Force
        foreach ($f in @('00002.SPL', '00002.SHD')) { [System.IO.File]::WriteAllText((Join-Path $script:Dossier $f), 'x') }
        [System.IO.File]::WriteAllText((Join-Path (Split-Path -Parent $script:Dossier) 'pilote.dll'), 'x')
        $script:SysAvant = $env:SystemRoot
        $env:SystemRoot = $script:Win
        $script:Etat = 'Running'
        $script:Ordre = New-Object -TypeName System.Collections.Generic.List[string]
        Mock Get-TKSpoolService { [pscustomobject]@{ State = $script:Etat; StartMode = 'Auto' } }
        Mock Stop-Service { $script:Etat = 'Stopped'; $script:Ordre.Add('arret') }
        Mock Start-Service { $script:Etat = 'Running'; $script:Ordre.Add('demarrage') }
        Mock Start-Sleep { }
    }
    AfterEach { $env:SystemRoot = $script:SysAvant }

    It 'arrête, purge uniquement PRINTERS, redémarre, compare' {
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 0
        ($script:Ordre -join ' ') | Should -Be 'arret demarrage'
        @(Get-ChildItem -LiteralPath $script:Dossier).Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path (Split-Path -Parent $script:Dossier) 'pilote.dll') | Should -BeTrue
        ($script:Textes -join "`n") | Should -Match 'documents en attente : 1 puis 0'
    }
    It 'spouleur déjà arrêté : pas d''arrêt, purge et démarrage' {
        $script:Etat = 'Stopped'
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 0
        ($script:Ordre -join ' ') | Should -Be 'demarrage'
    }
    It 'arrêt impossible : aucune purge, le service est quand même relancé, code 1' {
        Mock Stop-Service { throw 'refusé' }
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 1
        @(Get-ChildItem -LiteralPath $script:Dossier).Count | Should -Be 2
        ($script:Ordre -join ' ') | Should -Be 'demarrage'
    }
    It 'le service retombe après le démarrage : code 1 et piste du pilote' {
        Mock Start-Service { $script:Etat = 'Stopped' }
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'pilote d''imprimante'
    }
    It 'service absent ou désactivé : code 2' {
        Mock Get-TKSpoolService { $null }
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 2
        Mock Get-TKSpoolService { [pscustomobject]@{ State = 'Stopped'; StartMode = 'Disabled' } }
        Invoke-TKPrintSpooler -Force -Report None | Should -Be 2
        $script:Ordre.Count | Should -Be 0
    }
    It 'simulation : ni arrêt ni purge' {
        Invoke-TKPrintSpooler -DryRun -Report None | Should -Be 0
        $script:Ordre.Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Dossier).Count | Should -Be 2
    }
    It 'sans droits : le nombre de documents est annoncé inconnu, pas zéro' {
        Mock Test-TKAdmin { $false }
        Get-TKSpoolJobCount | Should -Match 'inconnu'
    }
}
