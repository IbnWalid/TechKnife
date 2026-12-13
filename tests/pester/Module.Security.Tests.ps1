# Tests du module « Sécurité du poste » (modules/diagnostic/Get-TKSecurityDiagnostic.ps1).
# Toutes les lectures sont simulées ; aucun réglage de sécurité n'est lu ni modifié.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKSecurityDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-DefenderFactice {
        param([string] $Mode = 'Normal', [bool] $TempsReel = $true, [double] $SignaturesJours = 0.5, [double] $AnalyseJours = 1)
        [pscustomobject]@{
            AMRunningMode                 = $Mode
            AntivirusEnabled              = ($Mode -eq 'Normal')
            RealTimeProtectionEnabled     = $TempsReel
            AntivirusSignatureLastUpdated = (Get-Date).AddDays(-$SignaturesJours)
            QuickScanEndTime              = $(if ($AnalyseJours -ge 0) { (Get-Date).AddDays(-$AnalyseJours) } else { $null })
            FullScanEndTime               = $null
        }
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

Describe 'Antivirus' {
    It 'Defender actif avec temps réel : OK ; sans temps réel : Critique' {
        (Get-TKSecAntivirusCheck -Defender (Get-DefenderFactice)).Status | Should -Be 'OK'
        (Get-TKSecAntivirusCheck -Defender (Get-DefenderFactice -TempsReel $false)).Status | Should -Be 'Critique'
    }

    It 'antivirus tiers déclaré, Defender passif : Info, antivirus nommé' {
        $c = Get-TKSecAntivirusCheck -Defender (Get-DefenderFactice -Mode 'Passive') -Products @('Windows Defender', 'Antivirus Exemple')
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Match 'Antivirus Exemple'
    }

    It 'Defender passif sans autre antivirus : Critique' {
        (Get-TKSecAntivirusCheck -Defender (Get-DefenderFactice -Mode 'Passive') -Products @('Windows Defender')).Status | Should -Be 'Critique'
    }

    It 'Defender absent et rien de déclaré (serveur) : non vérifié' {
        (Get-TKSecAntivirusCheck -Defender $null -Products @()).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Signatures et analyses' {
    It 'signatures : OK, Attention, Critique selon leur âge' {
        (Get-TKSecSignatureCheck -Defender (Get-DefenderFactice)).Status | Should -Be 'OK'
        (Get-TKSecSignatureCheck -Defender (Get-DefenderFactice -SignaturesJours (Get-TKThreshold -Name 'SignaturesAttentionJours'))).Status | Should -Be 'Attention'
        (Get-TKSecSignatureCheck -Defender (Get-DefenderFactice -SignaturesJours (Get-TKThreshold -Name 'SignaturesCritiqueJours'))).Status | Should -Be 'Critique'
    }

    It 'analyse : récente OK, ancienne ou absente Attention' {
        (Get-TKSecScanCheck -Defender (Get-DefenderFactice)).Status | Should -Be 'OK'
        (Get-TKSecScanCheck -Defender (Get-DefenderFactice -AnalyseJours (Get-TKThreshold -Name 'AnalyseAntivirusAttentionJours'))).Status | Should -Be 'Attention'
        (Get-TKSecScanCheck -Defender (Get-DefenderFactice -AnalyseJours -1)).Finding | Should -Match 'Aucune analyse'
    }

    It 'Defender inactif : signatures et analyses renvoyées vers l''antivirus utilisé (Info)' {
        (Get-TKSecSignatureCheck -Defender (Get-DefenderFactice -Mode 'Passive')).Status | Should -Be 'Info'
        (Get-TKSecScanCheck -Defender $null).Status | Should -Be 'Info'
    }
}

Describe 'Pare-feu' {
    It 'tous les profils actifs : OK' {
        $p = @('Domain', 'Private', 'Public' | ForEach-Object { [pscustomobject]@{ Name = $_; Enabled = $true } })
        (Get-TKSecFirewallCheck -Profiles $p).Status | Should -Be 'OK'
    }

    It 'profil Public coupé sans pare-feu tiers : Critique, en français' {
        $p = @([pscustomobject]@{ Name = 'Private'; Enabled = $true }, [pscustomobject]@{ Name = 'Public'; Enabled = $false })
        $c = Get-TKSecFirewallCheck -Profiles $p -Products @('Windows Defender Firewall')
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'désactivé sur : Public'
    }

    It 'pare-feu tiers déclaré : Info' {
        $p = @([pscustomobject]@{ Name = 'Public'; Enabled = $false })
        (Get-TKSecFirewallCheck -Profiles $p -Products @('Pare-feu Exemple')).Status | Should -Be 'Info'
    }
}

Describe 'UAC, SMBv1, Bureau à distance' {
    It 'UAC : désactivé Critique, sans confirmation Attention, défaut OK' {
        (Get-TKSecUacCheck -EnableLua 0 -ConsentPromptBehaviorAdmin 5).Status | Should -Be 'Critique'
        (Get-TKSecUacCheck -EnableLua 1 -ConsentPromptBehaviorAdmin 0).Status | Should -Be 'Attention'
        (Get-TKSecUacCheck -EnableLua 1 -ConsentPromptBehaviorAdmin 5).Status | Should -Be 'OK'
    }

    It 'SMBv1 : serveur ou client actif Critique ; tout désactivé OK ; serveur illisible non vérifié' {
        (Get-TKSecSmb1Check -State ([pscustomobject]@{ Server = $true; Client = $false })).Status | Should -Be 'Critique'
        $c = Get-TKSecSmb1Check -State ([pscustomobject]@{ Server = $false; Client = $true })
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'client'
        $c.Explanation | Should -Match 'WannaCry'
        (Get-TKSecSmb1Check -State ([pscustomobject]@{ Server = $false; Client = $false })).Status | Should -Be 'OK'
        (Get-TKSecSmb1Check -State ([pscustomobject]@{ Server = $null; Client = $false })).Status | Should -Be 'NonVerifie'
    }

    It 'Bureau à distance : désactivé OK, avec NLA Info, sans NLA Attention' {
        (Get-TKSecRdpCheck -DenyConnections 1 -UserAuthentication 1).Status | Should -Be 'OK'
        (Get-TKSecRdpCheck -DenyConnections 0 -UserAuthentication 1).Status | Should -Be 'Info'
        (Get-TKSecRdpCheck -DenyConnections 0 -UserAuthentication 0).Status | Should -Be 'Attention'
    }
}

Describe 'Comptes et BitLocker' {
    It 'administrateurs locaux : listés sans jugement (Info)' {
        $c = Get-TKSecAdminMembersCheck -Members @('POSTE\Administrateur', 'EXEMPLE\Admins du domaine')
        $c.Status | Should -Be 'Info'
        @($c.Data).Count | Should -Be 2
    }

    It 'compte Administrateur intégré : désactivé OK, activé Attention' {
        (Get-TKSecBuiltinAdminCheck -Account ([pscustomobject]@{ Name = 'Administrateur'; Disabled = $true })).Status | Should -Be 'OK'
        (Get-TKSecBuiltinAdminCheck -Account ([pscustomobject]@{ Name = 'Administrateur'; Disabled = $false })).Status | Should -Be 'Attention'
    }

    It 'BitLocker système : chiffré OK ; non chiffré Attention sur un portable, Info sur un poste fixe' {
        (Get-TKSecBitLockerCheck -State ([pscustomobject]@{ Drive = 'C:'; Code = 1; Label = 'activé' }) -IsLaptop $true).Status | Should -Be 'OK'
        $non = [pscustomobject]@{ Drive = 'C:'; Code = 2; Label = 'désactivé' }
        (Get-TKSecBitLockerCheck -State $non -IsLaptop $true).Status | Should -Be 'Attention'
        (Get-TKSecBitLockerCheck -State $non -IsLaptop $false).Status | Should -Be 'Info'
        (Get-TKSecBitLockerCheck -State ([pscustomobject]@{ Drive = 'C:'; Code = -1; Label = 'inconnu' })).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKSecDefender { Get-DefenderFactice }
        Mock Get-TKSecSecurityProduct { @() }
        Mock Get-TKSecFirewallProfile { @([pscustomobject]@{ Name = 'Public'; Enabled = $true }) }
        Mock Get-TKSecRegistryValue { $null }
        Mock Get-TKSecRegistryValue { 1 } -ParameterFilter { $Name -eq 'EnableLUA' -or $Name -eq 'fDenyTSConnections' }
        Mock Get-TKSecRegistryValue { 5 } -ParameterFilter { $Name -eq 'ConsentPromptBehaviorAdmin' }
        Mock Get-TKSecLocalAdmin { @('POSTE\Administrateur') }
        Mock Get-TKSecBuiltinAdmin { [pscustomobject]@{ Name = 'Administrateur'; Disabled = $true } }
        Mock Get-TKSecSmb1State { [pscustomobject]@{ Server = $false; Client = $false } }
        Mock Get-TKBitLockerState { [pscustomobject]@{ Drive = 'C:'; Code = 1; Label = 'activé' } }
        Mock Test-TKLaptop { $true }
    }

    It 'produit les dix vérifications, sans alerte sur un poste sain' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKSecurityChecks))
        $r.Count | Should -Be 10
        @($r | Where-Object { 'Critique', 'Attention', 'NonVerifie' -contains $_.Status }).Count | Should -Be 0
    }

    It 'Defender illisible : antivirus non vérifié, le reste continue' {
        Mock Get-TKSecDefender { throw 'Service Defender indisponible' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKSecurityChecks))
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Count | Should -Be 3
        $r.Count | Should -Be 10
    }
}

Describe 'Invoke-TKSecurityDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKSecurityDiagnostic -Report None | Should -Be 2
    }
}
