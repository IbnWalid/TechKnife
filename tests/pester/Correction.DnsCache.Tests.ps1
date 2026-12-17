# Tests de modules/correction/Clear-TKDnsCache.ps1 : cache DNS.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Clear-TKDnsCache.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Vider le cache DNS' {
    BeforeEach {
        Initialize-TKCorrectionTest
        Mock Clear-DnsClientCache { }
        Mock Get-TKDnsCacheCount { 12 }
        $script:Resolutions = New-Object -TypeName System.Collections.Queue
    }
    It 'vide le cache et compare la résolution avant et après' {
        'échec', 'réussie en 20 ms' | ForEach-Object { $script:Resolutions.Enqueue($_) }
        Mock Test-TKDnsCacheResolution { $script:Resolutions.Dequeue() }
        Invoke-TKDnsCache -Force -Report None | Should -Be 0
        Should -Invoke Clear-DnsClientCache -Times 1 -Exactly
        ($script:Textes -join "`n") | Should -Match 'fonctionne à nouveau'
    }
    It 'résolution toujours en échec : le dit et oriente vers le diagnostic réseau' {
        Mock Test-TKDnsCacheResolution { 'échec' }
        Invoke-TKDnsCache -Force -Report None | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'échoue toujours'
    }
    It 'échec de la commande : code 1' {
        Mock Test-TKDnsCacheResolution { 'échec' }
        Mock Clear-DnsClientCache { throw 'accès refusé' }
        Invoke-TKDnsCache -Force -Report None | Should -Be 1
    }
    It 'simulation : le cache n''est pas vidé' {
        Mock Test-TKDnsCacheResolution { 'réussie en 20 ms' }
        Invoke-TKDnsCache -DryRun -Report None | Should -Be 0
        Should -Invoke Clear-DnsClientCache -Times 0 -Exactly
    }
    It 'commande absente ou hors Windows : code 2' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'Clear-DnsClientCache' }
        Invoke-TKDnsCache -Force -Report None | Should -Be 2
        Mock Test-TKIsWindows { $false }
        Invoke-TKDnsCache -Force -Report None | Should -Be 2
    }
    It 'un nom impossible à résoudre donne « échec », sans erreur' {
        Test-TKDnsCacheResolution -Name 'nom-inexistant.invalid' | Should -Be 'échec'
    }
}
