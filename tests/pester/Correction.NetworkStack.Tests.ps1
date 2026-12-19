# Tests de modules/correction/Reset-TKNetworkStack.ps1 : pile réseau.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Reset-TKNetworkStack.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Réinitialiser la pile réseau' {
    BeforeEach {
        Initialize-TKCorrectionTest
        $script:Appels = New-Object -TypeName System.Collections.Generic.List[string]
        $script:Codes = @{}
        $script:Sorties = @{}
        $script:Cartes = @([pscustomobject]@{ Description = 'Ethernet'; DHCPEnabled = $true; IPAddress = @('192.0.2.15', 'fe80::1'); DefaultIPGateway = @('192.0.2.1') })
        Mock Get-TKNetAdapter { $script:Cartes }
        Mock Clear-DnsClientCache { $script:Appels.Add('dns') }
        Mock Invoke-TKNativeCommand {
            $cle = "$FilePath $($ArgumentList -join ' ')"
            $script:Appels.Add($cle)
            $code = 0
            if ($script:Codes.ContainsKey($cle)) { $code = $script:Codes[$cle] }
            $lignes = @('ligne')
            if ($script:Sorties.ContainsKey($cle)) { $lignes = $script:Sorties[$cle] }
            [pscustomobject]@{ ExitCode = $code; Lines = $lignes }
        }
    }
    It 'enregistre la configuration puis réinitialise dans l''ordre ; annonce le redémarrage sans le lancer' {
        Invoke-TKNetworkStack -Force -Report None | Should -Be 0
        ($script:Appels -join '|') | Should -Be 'netsh.exe interface dump|ipconfig.exe /all|netsh.exe winsock reset|netsh.exe int ip reset|ipconfig.exe /release|ipconfig.exe /renew|dns'
        @(Get-ChildItem -LiteralPath (Join-Path $env:TK_ROOT 'reports') -Filter 'configuration-reseau-*').Count | Should -BeGreaterOrEqual 2
        ($script:Textes -join "`n") | Should -Match 'redémarrage du poste est nécessaire'
    }
    It 'session à distance : refus avec avertissement, code 2, aucune commande' {
        Mock -ModuleName TechKnife.Core Test-TKRemoteSession { $true }
        Invoke-TKNetworkStack -Report None | Should -Be 2
        $script:Appels.Count | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'vous allez perdre la main sur la machine'
    }
    It 'adresse IP fixe : réinitialisation IP et DHCP ignorées, le reste est fait' {
        $script:Cartes[0].DHCPEnabled = $false
        Invoke-TKNetworkStack -Force -Report None | Should -Be 0
        $script:Appels | Should -Not -Contain 'netsh.exe int ip reset'
        $script:Appels | Should -Not -Contain 'ipconfig.exe /release'
        $script:Appels | Should -Contain 'netsh.exe winsock reset'
        ($script:Textes -join "`n") | Should -Match 'adresse IP fixe'
    }
    It 'adresse IP fixe acceptée avec -IncludeStaticIp' {
        $script:Cartes[0].DHCPEnabled = $false
        Invoke-TKNetworkStack -Force -IncludeStaticIp -Report None | Should -Be 0
        $script:Appels | Should -Contain 'netsh.exe int ip reset'
    }
    It 'configuration illisible : rien n''est réinitialisé, code 1' {
        $script:Codes['netsh.exe interface dump'] = 1
        Invoke-TKNetworkStack -Force -Report None | Should -Be 1
        ($script:Appels -join '|') | Should -Be 'netsh.exe interface dump'
    }
    It 'netsh int ip reset : code 1 avec des lignes « OK! » = réussite partielle ; sans « OK! » = échec' {
        $script:Codes['netsh.exe int ip reset'] = 1
        $script:Sorties['netsh.exe int ip reset'] = @('Réinitialisation de Interface, OK !', 'Réinitialisation de , échec.', 'Accès refusé.')
        Invoke-TKNetworkStack -Force -Report None | Should -Be 0
        $r = Invoke-TKNetshReset -Arguments @('int', 'ip', 'reset')
        $r.Partiel | Should -Match 'Accès refusé'
        $script:Sorties['netsh.exe int ip reset'] = @('Accès refusé.')
        Invoke-TKNetworkStack -Force -Report None | Should -Be 1
        $script:Appels[-1] | Should -Be 'dns'
    }
    It 'aucune adresse après le renouvellement : code 1 avec une piste' {
        $script:Cartes[0].IPAddress = @('169.254.10.20')
        Invoke-TKNetworkStack -Force -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'aucune adresse IP obtenue'
    }
    It 'simulation : aucune commande' {
        Invoke-TKNetworkStack -DryRun -Report None | Should -Be 0
        $script:Appels.Count | Should -Be 0
    }
}
