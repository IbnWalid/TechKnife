# Tests du module « Réseau approfondi » (modules/diagnostic/Test-TKNetworkDiagnostic.ps1).
# Aucune connexion réelle : toutes les lectures et tous les tests réseau sont simulés.
# Adresses d'exemple uniquement (RFC 5737 : 192.0.2.0/24, 198.51.100.0/24, 203.0.113.0/24).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Test-TKNetworkDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-CarteFactice {
        param([string] $Name = 'Ethernet', [string] $Status = 'Up', [double] $Speed = 1000000000, $FullDuplex = $true,
            [string] $Description = 'Carte Ethernet', [string] $MediaType = '802.3', [bool] $Hardware = $true)
        [pscustomobject]@{ Name = $Name; Status = $Status; Speed = $Speed; LinkSpeed = "$($Speed / 1000000) Mbps"; FullDuplex = $FullDuplex
            InterfaceDescription = $Description; MediaType = $MediaType; HardwareInterface = $Hardware }
    }
    function Get-ConfigFactice {
        param([string] $Alias = 'Ethernet', [bool] $Connected = $true, [string[]] $Ipv4 = @('192.0.2.10'), [string[]] $Gateways = @('192.0.2.1'), [string[]] $Dns = @('192.0.2.53'))
        [pscustomobject]@{ Alias = $Alias; Connected = $Connected; Ipv4 = $Ipv4; Gateways = $Gateways; Dns = $Dns }
    }
}

Describe 'En-tête' {
    It 'déclare un diagnostic Windows N1 en lecture seule' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.RequiresAdmin | Should -BeFalse
        $info.ModifiesSystem | Should -BeFalse
    }
}

Describe 'Cartes réseau' {
    It 'aucune carte connectée : Critique' {
        (Get-TKNetAdapterCheck -Adapters @(Get-CarteFactice -Status 'Disconnected')).Status | Should -Be 'Critique'
    }

    It 'carte à 1 Gbit/s en duplex intégral : OK' {
        (Get-TKNetAdapterCheck -Adapters @(Get-CarteFactice)).Status | Should -Be 'OK'
    }

    It 'carte filaire physique à 100 Mbit/s ou en semi-duplex : Attention' {
        (Get-TKNetAdapterCheck -Adapters @(Get-CarteFactice -Speed 100000000)).Status | Should -Be 'Attention'
        (Get-TKNetAdapterCheck -Adapters @(Get-CarteFactice -FullDuplex $false)).Status | Should -Be 'Attention'
    }

    It 'une carte virtuelle lente ne déclenche pas d''alerte' {
        (Get-TKNetAdapterCheck -Adapters @(Get-CarteFactice -Speed 10000000 -Hardware $false -FullDuplex $null)).Status | Should -Be 'OK'
    }
}

Describe 'APIPA' {
    It 'adresse normale : OK' {
        (Get-TKNetApipaCheck -Configs @(Get-ConfigFactice)).Status | Should -Be 'OK'
    }

    It 'adresse 169.254 sur une carte connectée : Critique, carte nommée' {
        $c = Get-TKNetApipaCheck -Configs @(Get-ConfigFactice -Alias 'Wi-Fi' -Ipv4 '169.254.20.30')
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'Wi-Fi \(169\.254\.20\.30\)'
    }

    It 'adresse 169.254 sur une carte déconnectée : ignorée' {
        (Get-TKNetApipaCheck -Configs @(Get-ConfigFactice -Alias 'Bluetooth' -Connected $false -Ipv4 '169.254.1.2')).Status | Should -Be 'OK'
    }
}

Describe 'Passerelle, DNS, résolution, HTTPS' {
    It 'passerelle : absente Critique, muette Attention, répond OK' {
        (Get-TKNetGatewayCheck -Gateway '' -LatencyMs $null).Status | Should -Be 'Critique'
        (Get-TKNetGatewayCheck -Gateway '192.0.2.1' -LatencyMs $null).Status | Should -Be 'Attention'
        $c = Get-TKNetGatewayCheck -Gateway '192.0.2.1' -LatencyMs 3
        $c.Status | Should -Be 'OK'
        $c.Finding | Should -Match '192\.0\.2\.1 répond au ping en 3 ms'
    }

    It 'serveurs DNS : aucun Critique, sinon OK avec la liste sans doublon' {
        (Get-TKNetDnsServerCheck -Configs @(Get-ConfigFactice -Dns @())).Status | Should -Be 'Critique'
        $c = Get-TKNetDnsServerCheck -Configs @((Get-ConfigFactice -Dns '192.0.2.53', '198.51.100.53'), (Get-ConfigFactice -Dns '192.0.2.53'))
        $c.Status | Should -Be 'OK'
        $c.Finding | Should -Match '192\.0\.2\.53, 198\.51\.100\.53\.$'
    }

    It 'résolution de example.com : OK ou Critique avec l''erreur' {
        (Get-TKNetResolveCheck -Name 'example.com' -Addresses '203.0.113.5').Status | Should -Be 'OK'
        $c = Get-TKNetResolveCheck -Name 'example.com' -Addresses @() -ErrorText 'délai dépassé'
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'délai dépassé'
    }

    It 'résolution du domaine : Info hors domaine, OK si trouvé, Critique sinon' {
        (Get-TKNetDomainResolveCheck -Domain ([pscustomobject]@{ PartOfDomain = $false; Domain = 'WORKGROUP' })).Status | Should -Be 'Info'
        $ad = [pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' }
        (Get-TKNetDomainResolveCheck -Domain $ad -Targets 'dc1.corp.example.com').Status | Should -Be 'OK'
        (Get-TKNetDomainResolveCheck -Domain $ad -Targets @() -ErrorText 'nom inexistant').Status | Should -Be 'Critique'
    }

    It 'HTTPS sortant : OK ou Critique avec le délai' {
        (Get-TKNetHttpsCheck -HostName 'example.com' -Reachable $true -TimeoutMs 3000).Status | Should -Be 'OK'
        $c = Get-TKNetHttpsCheck -HostName 'example.com' -Reachable $false -TimeoutMs 3000
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'en 3 s'
    }
}

Describe 'Proxy' {
    It 'décode le réglage WinHTTP binaire (proxy et exceptions)' {
        $proxy = [System.Text.Encoding]::ASCII.GetBytes('proxy.example.com:8080')
        $exceptions = [System.Text.Encoding]::ASCII.GetBytes('<local>')
        $octets = [byte[]] (@(0x18, 0, 0, 0, 1, 0, 0, 0, 3, 0, 0, 0) + [System.BitConverter]::GetBytes([int] $proxy.Length) + $proxy +
            [System.BitConverter]::GetBytes([int] $exceptions.Length) + $exceptions)
        $r = ConvertFrom-TKWinHttpSetting -Bytes $octets
        $r.Proxy | Should -Be 'proxy.example.com:8080'
        $r.Exceptions | Should -Be '<local>'
    }

    It 'réglage WinHTTP absent ou en connexion directe : pas de proxy' {
        (ConvertFrom-TKWinHttpSetting -Bytes $null).Proxy | Should -Be ''
        (ConvertFrom-TKWinHttpSetting -Bytes ([byte[]] @(0x18, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0))).Proxy | Should -Be ''
    }

    It 'aucun proxy : OK ; proxy utilisateur ou WinHTTP : Info' {
        $sans = [pscustomobject]@{ Enabled = $false; Server = ''; AutoConfig = '' }
        (Get-TKNetProxyCheck -WinHttp ([pscustomobject]@{ Proxy = '' }) -User $sans).Status | Should -Be 'OK'
        $c = Get-TKNetProxyCheck -WinHttp ([pscustomobject]@{ Proxy = 'proxy.example.com:3128' }) -User ([pscustomobject]@{ Enabled = $true; Server = 'proxy.example.com:8080'; AutoConfig = '' })
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Match 'WinHTTP .*3128 ; utilisateur : proxy\.example\.com:8080'
    }
}

Describe 'Fichier hosts' {
    It 'seulement des commentaires : OK' {
        (Get-TKNetHostsCheck -Lines @('# Copyright', '#  127.0.0.1 localhost', '')).Status | Should -Be 'OK'
    }

    It 'entrées actives : Info, listées sans jugement (commentaire de fin retiré)' {
        $c = Get-TKNetHostsCheck -Lines @('# en-tête', '192.0.2.20   intranet.example.com   intranet  # logiciel métier')
        $c.Status | Should -Be 'Info'
        @($c.Data).Count | Should -Be 1
        @($c.Data)[0].Adresse | Should -Be '192.0.2.20'
        @($c.Data)[0].Noms | Should -Be 'intranet.example.com intranet'
    }
}

Describe 'VPN' {
    It 'aucune carte VPN : Info' {
        (Get-TKNetVpnCheck -Adapters @(Get-CarteFactice)).Finding | Should -Match 'Aucune carte VPN'
    }

    It 'carte VPN connectée : nommée' {
        $c = Get-TKNetVpnCheck -Adapters @((Get-CarteFactice), (Get-CarteFactice -Name 'VPN' -Description 'WireGuard Tunnel'))
        $c.Finding | Should -Match '1 carte\(s\) VPN, 1 connectée\(s\) : WireGuard Tunnel'
    }
}

Describe 'Wi-Fi' {
    BeforeAll {
        $script:WifiFr = @(
            '', 'Il existe 1 interface sur le système :', '',
            '    Nom                    : Wi-Fi',
            '    Description            : Carte Wi-Fi',
            '    État                   : connecté',
            '    SSID                   : Bureau',
            '    BSSID                  : 00:00:5e:00:53:01',
            '    Bande                  : 5 GHz',
            '    Canal                  : 36',
            '    Vitesse de réception (Mbits/s) : 866.7',
            '    Vitesse de transmission (Mbits/s) : 866.7',
            '    Signal                 : 42%')
        $script:WifiEn = @(
            'There is 1 interface on the system:',
            '    Name                   : Wi-Fi',
            '    State                  : connected',
            '    SSID                   : Office',
            '    BSSID                  : 00:00:5e:00:53:02',
            '    Band                   : 2.4 GHz',
            '    Channel                : 6',
            '    Receive rate (Mbps)    : 144.4',
            '    Signal                 : 88%')
    }

    It 'analyse la sortie française' {
        $w = @(ConvertFrom-TKWlanText -Lines $script:WifiFr)[0]
        $w.Ssid | Should -Be 'Bureau'
        $w.Signal | Should -Be 42
        $w.Bande | Should -Be '5 GHz'
        $w.Canal | Should -Be '36'
        $w.Debit | Should -Be '866.7'
    }

    It 'analyse la sortie anglaise' {
        $w = @(ConvertFrom-TKWlanText -Lines $script:WifiEn)[0]
        $w.Ssid | Should -Be 'Office'
        $w.Signal | Should -Be 88
        $w.Canal | Should -Be '6'
        $w.Debit | Should -Be '144.4'
    }

    It 'signal correct OK, faible Attention, très faible Critique' {
        (Get-TKNetWifiCheck -Lines $script:WifiEn).Status | Should -Be 'OK'
        (Get-TKNetWifiCheck -Lines $script:WifiFr).Status | Should -Be 'Attention'
        (Get-TKNetWifiCheck -Lines ($script:WifiFr -replace '42%', '20%')).Status | Should -Be 'Critique'
    }

    It 'pas d''interface sans fil : Info' {
        (Get-TKNetWifiCheck -Lines @('Il n''existe aucune interface sans fil sur le système.')).Status | Should -Be 'Info'
    }

    It 'localisation refusée (Windows 11 24H2) : non vérifié, avec explication' {
        $c = Get-TKNetWifiCheck -Lines @('Network shell commands need location permission to access WLAN information.')
        $c.Status | Should -Be 'NonVerifie'
        $c.Explanation | Should -Match 'localisation'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKNetAdapterList { Get-CarteFactice }
        Mock Get-TKNetIpConfig { Get-ConfigFactice }
        Mock Get-TKNetPing { 2 }
        Mock Resolve-TKNetName { '203.0.113.5' }
        Mock Get-TKNetDomain { [pscustomobject]@{ PartOfDomain = $false; Domain = 'WORKGROUP' } }
        Mock Test-TKNetTcp { $true }
        Mock Get-TKNetWinHttpValue { $null }
        Mock Get-TKNetUserProxy { [pscustomobject]@{ Enabled = $false; Server = ''; AutoConfig = '' } }
        Mock Get-TKNetHostsLine { @('# vide') }
        Mock Get-TKNetWlanText { @('Il n''existe aucune interface sans fil sur le système.') }
    }

    It 'produit les onze vérifications sans erreur ni alerte' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        $r.Count | Should -Be 11
        @($r | Where-Object { 'Critique', 'Attention', 'NonVerifie' -contains $_.Status }).Count | Should -Be 0
    }

    It 'pings vers la passerelle avec le délai configuré, sans ping si pas de passerelle' {
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        Should -Invoke Get-TKNetPing -Times 1 -Exactly -ParameterFilter { $Address -eq '192.0.2.1' -and $TimeoutMs -eq (Get-TKThreshold -Name 'PingDelaiMs') }
        Mock Get-TKNetIpConfig { Get-ConfigFactice -Gateways @() }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        Should -Invoke Get-TKNetPing -Times 1 -Exactly
        ($r | Where-Object { $_.Id -eq 'reseau-passerelle' }).Status | Should -Be 'Critique'
    }

    It 'résolution DNS en échec : Critique avec le message d''erreur' {
        Mock Resolve-TKNetName { throw 'Ce nom DNS n''existe pas' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        $c = $r | Where-Object { $_.Id -eq 'reseau-resolution-internet' }
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'n''existe pas'
    }

    It 'poste au domaine : recherche des contrôleurs par l''enregistrement SRV' {
        Mock Get-TKNetDomain { [pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' } }
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        Should -Invoke Resolve-TKNetName -Times 1 -Exactly -ParameterFilter { $Name -eq '_ldap._tcp.dc._msdcs.corp.example.com' -and $Type -eq 'SRV' }
    }

    It 'cartes réseau illisibles : les deux vérifications concernées sont « non vérifiées », les autres continuent' {
        Mock Get-TKNetAdapterList { throw 'Get-NetAdapter indisponible' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKNetworkChecks))
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Count | Should -Be 2
        $r.Count | Should -Be 11
    }
}

Describe 'Invoke-TKNetworkDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKNetworkDiagnostic -Report None | Should -Be 2
    }
}
