# Tests du module « Santé d'un serveur Windows » (modules/diagnostic/Get-TKServerDiagnostic.ps1).
# Serveur simulé : rôles, services, certificats, tâches et étendues DHCP factices.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKServerDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-CertificatFactice {
        param([int] $JoursRestants, [string] $Nom = 'srv.example.com')
        [pscustomobject]@{ FriendlyName = $Nom; Subject = "CN=$Nom"; Issuer = 'CN=AC Exemple'; NotAfter = (Get-Date).AddDays($JoursRestants); Thumbprint = 'ABCDEF0123456789' }
    }
    function Get-ServiceFactice {
        param([string] $Name, [string] $State = 'Running')
        [pscustomobject]@{ Name = $Name; DisplayName = $Name; State = $State; StartMode = 'Auto'; ExitCode = 0; DelayedAutoStart = $false }
    }
}

Describe 'En-tête' {
    It 'déclare un diagnostic Windows N2 en lecture seule (bilan rapide : serveurs seulement)' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N2'
        $info.ModifiesSystem | Should -BeFalse
        Test-TKQuickScanModule -Info $info | Should -BeFalse
        Test-TKQuickScanModule -Info $info -Server | Should -BeTrue
    }

    It 'ne lance pas dcdiag' {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:Chemin, [ref] $null, [ref] $null)
        $appels = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        $appels | Should -Not -Contain 'dcdiag'
        $appels | Should -Not -Contain 'dcdiag.exe'
    }
}

Describe 'Rôles' {
    It 'poste de travail : Info explicite ; serveur : rôles listés' {
        (Get-TKSrvRoleCheck -ProductType 1).Finding | Should -Match 'poste de travail'
        $c = Get-TKSrvRoleCheck -ProductType 3 -Roles @('Serveur DHCP', 'Services de fichiers')
        $c.Status | Should -Be 'Info'
        @($c.Data).Count | Should -Be 2
    }
}

Describe 'Certificats' {
    It 'aucun Info ; lointains OK ; proches ou expirés Attention, avec empreinte' {
        (Get-TKSrvCertificateCheck -Certificates @()).Status | Should -Be 'Info'
        (Get-TKSrvCertificateCheck -Certificates @(Get-CertificatFactice -JoursRestants 300)).Status | Should -Be 'OK'
        $c = Get-TKSrvCertificateCheck -Certificates @((Get-CertificatFactice -JoursRestants 10), (Get-CertificatFactice -JoursRestants -5 -Nom 'ancien.example.com'), (Get-CertificatFactice -JoursRestants 300))
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Be "1 certificat(s) expirant dans les $(Get-TKThreshold -Name 'CertificatExpirationJours') jours, 1 déjà expiré(s)."
        @($c.Data).Count | Should -Be 2
        @($c.Data)[0].'État' | Should -Be 'expiré'
        @($c.Data)[0].Empreinte | Should -Be 'ABCDEF0123456789'
    }
}

Describe 'Tâches planifiées' {
    It 'succès, en cours ou jamais lancée : OK ; échec : Attention avec code hexadécimal' {
        $ok = @(
            [pscustomobject]@{ Name = 'Sauvegarde'; Path = '\'; LastResult = 0; LastRun = Get-Date },
            [pscustomobject]@{ Name = 'Export'; Path = '\'; LastResult = 0x41301; LastRun = Get-Date },
            [pscustomobject]@{ Name = 'Nouvelle'; Path = '\'; LastResult = 0x41303; LastRun = $null })
        (Get-TKSrvTaskCheck -Tasks $ok).Status | Should -Be 'OK'
        $c = Get-TKSrvTaskCheck -Tasks ($ok + [pscustomobject]@{ Name = 'Sauvegarde nuit'; Path = '\Exemple\'; LastResult = 1; LastRun = Get-Date })
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'Sauvegarde nuit'
        @($c.Data)[0].'Résultat' | Should -Be '0x1'
        @($c.Data)[0].'Tâche' | Should -Be '\Exemple\Sauvegarde nuit'
    }
}

Describe 'Partages, redémarrage' {
    It 'partages listés avec le nombre de sessions, ou la raison s''il n''est pas lu' {
        $p = @([pscustomobject]@{ Name = 'Commun'; Path = 'D:\Commun'; Description = '' })
        (Get-TKSrvShareCheck -Shares $p -SessionCount 4).Finding | Should -Match '4 session\(s\)'
        (Get-TKSrvShareCheck -Shares $p -SessionCount $null).Finding | Should -Match 'droits administrateur'
    }

    It 'redémarrage en attente : Attention ; sinon OK' {
        (Get-TKSrvRebootCheck -Sources @()).Status | Should -Be 'OK'
        (Get-TKSrvRebootCheck -Sources @('WindowsUpdate')).Status | Should -Be 'Attention'
    }
}

Describe 'DHCP' {
    It 'rôle absent Info ; non lu NonVerifie ; remplissage OK, Attention, Critique' {
        (Get-TKSrvDhcpCheck -RolePresent $false).Status | Should -Be 'Info'
        (Get-TKSrvDhcpCheck -RolePresent $true -ErrorText 'accès refusé').Status | Should -Be 'NonVerifie'
        $etendue = { param($Pct) [pscustomobject]@{ ScopeId = '192.0.2.0'; InUse = $Pct; Free = 100 - $Pct; PercentageInUse = $Pct } }
        (Get-TKSrvDhcpCheck -RolePresent $true -Scopes @(& $etendue 40)).Status | Should -Be 'OK'
        (Get-TKSrvDhcpCheck -RolePresent $true -Scopes @(& $etendue (Get-TKThreshold -Name 'DhcpEtendueAttentionPct'))).Status | Should -Be 'Attention'
        $c = Get-TKSrvDhcpCheck -RolePresent $true -Scopes @((& $etendue 40), (& $etendue (Get-TKThreshold -Name 'DhcpEtendueCritiquePct')))
        $c.Status | Should -Be 'Critique'
        $c.Explanation | Should -Match '169\.254'
    }
}

Describe 'Services de rôle (DNS, AD DS)' {
    It 'rôle absent : Info nommé ; tous en marche : OK ; un arrêté ou absent : Critique' {
        $attendus = @('NTDS', 'Netlogon', 'DNS', 'Kdc')
        (Get-TKSrvRoleServiceCheck -Id 'x' -Name 'Services AD' -Category 'AD' -Expected $attendus -Services @() -Explanation 'e').Finding | Should -Match '^Services AD : rôle absent'
        $tous = @($attendus | ForEach-Object { Get-ServiceFactice -Name $_ })
        (Get-TKSrvRoleServiceCheck -Id 'x' -Name 'AD' -Category 'AD' -Expected $attendus -Services $tous -Explanation 'e').Status | Should -Be 'OK'
        $c = Get-TKSrvRoleServiceCheck -Id 'x' -Name 'AD' -Category 'AD' -Expected $attendus -Services @((Get-ServiceFactice -Name 'NTDS'), (Get-ServiceFactice -Name 'Kdc' -State 'Stopped')) -Explanation 'e'
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'Kdc \(Stopped\)'
        $c.Finding | Should -Match 'Netlogon \(introuvable\)'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKSrvSystem { [pscustomobject]@{ ProductType = 2; LastBootUpTime = (Get-Date).AddDays(-3) } }
        Mock Get-TKSrvRole { @('Services AD DS', 'Serveur DNS', 'Serveur DHCP') }
        Mock Get-TKPendingReboot { @() }
        Mock Get-TKSrvService { @() }
        Mock Get-TKSrvService { @((Get-ServiceFactice -Name 'NTDS'), (Get-ServiceFactice -Name 'Netlogon'), (Get-ServiceFactice -Name 'DNS'), (Get-ServiceFactice -Name 'Kdc')) } -ParameterFilter { $Filter -like "*Name='NTDS'*" }
        Mock Get-TKSrvService { Get-ServiceFactice -Name 'DNS' } -ParameterFilter { $Filter -eq "Name='DNS'" }
        Mock Get-TKSrvService { Get-ServiceFactice -Name 'DHCPServer' } -ParameterFilter { $Filter -eq "Name='DHCPServer'" }
        Mock Get-TKSrvVolume { [pscustomobject]@{ DeviceID = 'C:'; VolumeName = ''; Size = 100GB; FreeSpace = 60GB } }
        Mock Get-TKSrvCertificate { @() }
        Mock Get-TKSrvTaskResult { @() }
        Mock Get-TKSrvShare { @() }
        Mock Get-TKSrvSessionCount { 0 }
        Mock Get-TKSrvDhcpScope { [pscustomobject]@{ ScopeId = '192.0.2.0'; InUse = 20; Free = 80; PercentageInUse = 20 } }
    }

    It 'contrôleur de domaine sain : onze vérifications, aucune alerte' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKServerChecks))
        $r.Count | Should -Be 11
        @($r | Where-Object { 'Critique', 'Attention', 'NonVerifie' -contains $_.Status }).Count | Should -Be 0
        ($r | Where-Object { $_.Id -eq 'serveur-ad-ds' }).Status | Should -Be 'OK'
    }

    It 'statistiques DHCP refusées : DHCP non vérifié, sessions sans droits : simple mention' {
        Mock Get-TKSrvDhcpScope { throw 'Accès refusé' }
        Mock Get-TKSrvSessionCount { throw 'Accès refusé' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKServerChecks))
        ($r | Where-Object { $_.Id -eq 'serveur-dhcp' }).Status | Should -Be 'NonVerifie'
        ($r | Where-Object { $_.Id -eq 'serveur-partages' }).Finding | Should -Match 'non lu'
    }

    It 'serveur membre (sans NTDS) : vérification AD DS sans objet' {
        Mock Get-TKSrvService { Get-ServiceFactice -Name 'DNS' } -ParameterFilter { $Filter -like "*Name='NTDS'*" }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKServerChecks))
        ($r | Where-Object { $_.Id -eq 'serveur-ad-ds' }).Status | Should -Be 'Info'
    }

    It 'poste de travail : rôles non interrogés' {
        Mock Get-TKSrvSystem { [pscustomobject]@{ ProductType = 1; LastBootUpTime = Get-Date } }
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKServerChecks))
        Should -Invoke Get-TKSrvRole -Times 0 -Exactly
    }
}

Describe 'Invoke-TKServerDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKServerDiagnostic -Report None | Should -Be 2
    }
}
