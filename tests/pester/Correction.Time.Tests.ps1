# Tests de modules/correction/Sync-TKTime.ps1 : synchronisation de l'heure.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Sync-TKTime.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Synchroniser l''heure' {
    BeforeEach {
        Initialize-TKCorrectionTest
        $script:Etat = 'Running'
        $script:Ecarts = New-Object -TypeName System.Collections.Queue
        312.5, -0.04 | ForEach-Object { $script:Ecarts.Enqueue($_) }
        Mock Get-TKTimeService { [pscustomobject]@{ State = $script:Etat; StartMode = 'Manual' } }
        Mock Get-TKTimeSource { 'domaine' }
        Mock Get-TKDomainMembership { [pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' } }
        Mock Get-TKTimeOffset { $script:Ecarts.Dequeue() }
        Mock Start-Service { $script:Etat = 'Running' }
        Mock Invoke-TKNativeCommand { [pscustomobject]@{ ExitCode = 0; Lines = @('La commande s''est terminée correctement.') } }
    }
    It 'synchronise et affiche l''écart avant et après' {
        Invoke-TKTime -Force -Report None | Should -Be 0
        Should -Invoke Invoke-TKNativeCommand -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'w32tm.exe' -and ($ArgumentList -join ' ') -eq '/resync' }
        Should -Invoke Start-Service -Times 0 -Exactly
        ($script:Textes -join "`n") | Should -Match '312,5 s avant, 0 s après'
    }
    It 'démarre le service s''il est arrêté' {
        $script:Etat = 'Stopped'
        Invoke-TKTime -Force -Report None | Should -Be 0
        Should -Invoke Start-Service -Times 1 -Exactly
    }
    It 'w32tm en échec : code 1 avec son message' {
        Mock Invoke-TKNativeCommand { [pscustomobject]@{ ExitCode = 1; Lines = @('Aucune donnée de temps') } }
        Invoke-TKTime -Force -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'Aucune donnée de temps'
    }
    It 'source injoignable : « non mesuré »' {
        Mock Get-TKTimeOffset { $null }
        Get-TKTimeText | Should -Match 'non mesuré'
    }
    It 'service absent, désactivé ou sans source : code 2' {
        Mock Get-TKTimeSource { 'aucune' }
        Invoke-TKTime -Force -Report None | Should -Be 2
        Mock Get-TKTimeService { [pscustomobject]@{ State = 'Stopped'; StartMode = 'Disabled' } }
        Invoke-TKTime -Force -Report None | Should -Be 2
        Mock Get-TKTimeService { $null }
        Invoke-TKTime -Force -Report None | Should -Be 2
        Should -Invoke Invoke-TKNativeCommand -Times 0 -Exactly
    }
    It 'simulation : rien n''est lancé' {
        $script:Etat = 'Stopped'
        Invoke-TKTime -DryRun -Report None | Should -Be 0
        Should -Invoke Start-Service -Times 0 -Exactly
        Should -Invoke Invoke-TKNativeCommand -Times 0 -Exactly
    }
}
