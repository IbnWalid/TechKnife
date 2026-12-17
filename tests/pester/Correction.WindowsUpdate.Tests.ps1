# Tests de modules/correction/Repair-TKWindowsUpdate.ps1 : réparation de Windows Update.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Repair-TKWindowsUpdate.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Réparer Windows Update' {
    BeforeEach {
        Initialize-TKCorrectionTest
        # Faux dossier Windows, créé par le test.
        $script:Win = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Dist = Join-Path $script:Win 'SoftwareDistribution'
        $script:Cat = [System.IO.Path]::Combine($script:Win, 'System32', 'catroot2')
        $null = New-Item -ItemType Directory -Path $script:Dist, $script:Cat -Force
        [System.IO.File]::WriteAllText((Join-Path $script:Dist 'maj.cab'), 'x')
        $script:SysAvant = $env:SystemRoot
        $env:SystemRoot = $script:Win
        $script:Date = Get-Date -Format 'yyyyMMdd'
        $script:Etats = [ordered]@{ wuauserv = 'Running'; BITS = 'Stopped'; cryptsvc = 'Running'; msiserver = 'Stopped' }
        $script:Mode = 'Manual'
        $script:Ordre = New-Object -TypeName System.Collections.Generic.List[string]
        Mock Get-TKMajRepairService { @($script:Etats.Keys | ForEach-Object { [pscustomobject]@{ Name = $_; State = $script:Etats[$_]; StartMode = $script:Mode } }) }
        Mock Stop-Service { $script:Etats[[string] $Name] = 'Stopped'; $script:Ordre.Add("-$Name") }
        Mock Start-Service { $script:Etats[[string] $Name] = 'Running'; $script:Ordre.Add("+$Name") }
        Mock Start-Sleep { }
        Mock Get-TKPendingReboot { }
    }
    AfterEach { $env:SystemRoot = $script:SysAvant }

    It 'arrête, renomme sans rien supprimer, relance les services qui tournaient' {
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 0
        ($script:Ordre -join ' ') | Should -Be '-wuauserv -cryptsvc +wuauserv +cryptsvc'
        Test-Path -LiteralPath $script:Dist | Should -BeFalse
        Test-Path -LiteralPath (Join-Path "$($script:Dist).old-$($script:Date)" 'maj.cab') | Should -BeTrue
        Test-Path -LiteralPath "$($script:Cat).old-$($script:Date)" | Should -BeTrue
    }
    It 'deuxième réparation le même jour : nouveau nom, l''ancien est conservé' {
        $null = New-Item -ItemType Directory -Path "$($script:Dist).old-$($script:Date)"
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 0
        Test-Path -LiteralPath "$($script:Dist).old-$($script:Date)-2" | Should -BeTrue
    }
    It 'dossier bloqué : trois essais, code 1, les services sont quand même relancés' {
        Mock Rename-Item { throw 'utilisé' }
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 1
        Should -Invoke Rename-Item -Times 3 -Exactly
        $script:Etats['wuauserv'] | Should -Be 'Running'
        $script:Etats['cryptsvc'] | Should -Be 'Running'
        Test-Path -LiteralPath $script:Dist | Should -BeTrue
    }
    It 'arrêt impossible : aucun dossier renommé, services relancés' {
        Mock Stop-Service { throw 'refusé' }
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 1
        Test-Path -LiteralPath $script:Dist | Should -BeTrue
        $script:Ordre | Should -Contain '+wuauserv'
    }
    It 'un service ne redémarre pas : code 1, son nom est donné, les autres sont relancés' {
        Mock Start-Service { if ($Name -eq 'cryptsvc') { throw 'x' }; $script:Ordre.Add("+$Name") }
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'non relancé\(s\) : cryptsvc'
        $script:Ordre | Should -Contain '+wuauserv'
    }
    It 'refuse de renommer un autre dossier' {
        { Rename-TKMajRepairFolder -Path (Join-Path $script:Win 'System32') -Confirm:$false } | Should -Throw '*refusé*'
        { Rename-TKMajRepairFolder -Path $script:Win -Confirm:$false } | Should -Throw '*refusé*'
    }
    It 'dossiers absents : étapes ignorées' {
        Remove-Item -LiteralPath $script:Dist, $script:Cat -Recurse
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'dossier absent'
    }
    It 'service désactivé ou absent : code 2' {
        $script:Mode = 'Disabled'
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 2
        Mock Get-TKMajRepairService { }
        Invoke-TKWindowsUpdate -Force -Report None | Should -Be 2
    }
    It 'simulation : rien n''est arrêté ni renommé ; signale un redémarrage en attente' {
        Mock Get-TKPendingReboot { 'Windows Update' }
        Invoke-TKWindowsUpdate -DryRun -Report None | Should -Be 0
        $script:Ordre.Count | Should -Be 0
        Test-Path -LiteralPath $script:Dist | Should -BeTrue
        ($script:Textes -join "`n") | Should -Match 'redémarrage est en attente'
    }
}
