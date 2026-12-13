# Tests du module « Performance et démarrage lent » (modules/diagnostic/Get-TKPerformanceDiagnostic.ps1).
# Toutes les lectures du système sont simulées.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKPerformanceDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin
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

Describe 'Temps depuis le démarrage et démarrage rapide' {
    It 'OK sous le seuil' {
        (Get-TKUptimeCheck -Id 'performance-uptime' -LastBoot (Get-Date).AddDays(-2) -FastStartup $false).Status | Should -Be 'OK'
    }

    It 'Attention au-delà du seuil, et explique le démarrage rapide s''il est activé' {
        $jours = (Get-TKThreshold -Name 'UptimeAttentionJours') + 5
        $c = Get-TKUptimeCheck -Id 'performance-uptime' -LastBoot (Get-Date).AddDays(-$jours) -FastStartup $true
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match "depuis $jours jours"
        $c.Explanation | Should -Match 'seul « Redémarrer »'
    }

    It 'démarrage rapide : Info si activé, OK si désactivé, non vérifié si illisible' {
        (Get-TKPerfFastStartupCheck -Enabled $true).Status | Should -Be 'Info'
        (Get-TKPerfFastStartupCheck -Enabled $false).Status | Should -Be 'OK'
        (Get-TKPerfFastStartupCheck -Enabled $null).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Mémoire et fichier d''échange' {
    It 'mémoire : OK, Attention puis Critique selon les seuils' {
        (Get-TKPerfMemoryCheck -TotalKB 1000 -FreeKB 500).Status | Should -Be 'OK'
        $att = Get-TKThreshold -Name 'MemoireUtiliseeAttentionPct'
        $crit = Get-TKThreshold -Name 'MemoireUtiliseeCritiquePct'
        (Get-TKPerfMemoryCheck -TotalKB 1000 -FreeKB (1000 - 10 * $att)).Status | Should -Be 'Attention'
        (Get-TKPerfMemoryCheck -TotalKB 1000 -FreeKB (1000 - 10 * $crit)).Status | Should -Be 'Critique'
        (Get-TKPerfMemoryCheck -TotalKB 0 -FreeKB 0).Status | Should -Be 'NonVerifie'
    }

    It 'fichier d''échange : absent → Attention, peu utilisé → OK, très utilisé → Attention' {
        (Get-TKPerfPageFileCheck -PageFiles @()).Status | Should -Be 'Attention'
        (Get-TKPerfPageFileCheck -PageFiles @([pscustomobject]@{ Name = 'C:\pagefile.sys'; AllocatedBaseSize = 4096; CurrentUsage = 100 })).Status | Should -Be 'OK'
        $c = Get-TKPerfPageFileCheck -PageFiles @([pscustomobject]@{ Name = 'C:\pagefile.sys'; AllocatedBaseSize = 1000; CurrentUsage = 950 })
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match '95 %'
    }
}

Describe 'Processus gourmands' {
    It 'liste les plus gourmands en processeur, pour information' {
        $p = @(1..8 | ForEach-Object { [pscustomobject]@{ Name = "p$_"; CpuPct = $_ * 1.5 } })
        $c = Get-TKPerfTopCheck -Kind Cpu -Processes $p
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Match '^En tête : p8 \(12 %\)'
        @($c.Data).Count | Should -Be (Get-TKThreshold -Name 'ProcessusAffiches')
    }

    It 'liste les plus gourmands en mémoire, en Mo' {
        $c = Get-TKPerfTopCheck -Kind Memoire -Processes @([pscustomobject]@{ Name = 'opera'; MemoryBytes = 2GB })
        $c.Finding | Should -Match 'opera \(2048 Mo\)'
    }

    It 'non vérifié si la liste est vide' {
        (Get-TKPerfTopCheck -Kind Cpu -Processes @()).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Programmes au démarrage' {
    It 'OK sous le seuil, Attention au-delà, avec la liste' {
        $seuil = Get-TKThreshold -Name 'ProgrammesDemarrageAttention'
        $peu = @(1..($seuil - 1) | ForEach-Object { [pscustomobject]@{ Nom = "app$_"; Commande = 'x.exe'; Origine = 'HKCU\Run' } })
        $trop = @(1..$seuil | ForEach-Object { [pscustomobject]@{ Nom = "app$_"; Commande = 'x.exe'; Origine = 'HKCU\Run' } })
        (Get-TKPerfStartupCheck -Items $peu).Status | Should -Be 'OK'
        $c = Get-TKPerfStartupCheck -Items $trop
        $c.Status | Should -Be 'Attention'
        @($c.Data).Count | Should -Be $seuil
    }
}

Describe 'Services automatiques arrêtés' {
    It 'aucun : OK' {
        (Get-TKAutoServiceCheck -Id 'performance-services-arretes' -Services @()).Status | Should -Be 'OK'
    }

    It 'arrêtés normalement (0, 1077, ou démarrage différé) : Info' {
        $s = @(
            [pscustomobject]@{ Name = 'gupdate'; DisplayName = 'Google Update'; State = 'Stopped'; ExitCode = 0; DelayedAutoStart = $false },
            [pscustomobject]@{ Name = 'sppsvc'; DisplayName = 'Protection logicielle'; State = 'Stopped'; ExitCode = 1077; DelayedAutoStart = $false },
            [pscustomobject]@{ Name = 'MapsBroker'; DisplayName = 'Cartes'; State = 'Stopped'; ExitCode = 50; DelayedAutoStart = $true }
        )
        (Get-TKAutoServiceCheck -Id 'performance-services-arretes' -Services $s).Status | Should -Be 'Info'
    }

    It 'service non différé arrêté sur une erreur : Attention, nommé dans le constat' {
        $s = @([pscustomobject]@{ Name = 'Spooler'; DisplayName = 'Spouleur d''impression'; State = 'Stopped'; ExitCode = 1067; DelayedAutoStart = $false })
        $c = Get-TKAutoServiceCheck -Id 'performance-services-arretes' -Services $s
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'Spouleur d''impression'
    }
}

Describe 'Mode d''alimentation' {
    It 'économie d''énergie sur un poste fixe : Attention' {
        (Get-TKPerfPowerCheck -Guid 'a1841308-3541-4fab-bc81-f71556f20b4a' -IsLaptop $false).Status | Should -Be 'Attention'
    }

    It 'économie d''énergie sur un portable, ou mode normal : Info' {
        (Get-TKPerfPowerCheck -Guid 'a1841308-3541-4fab-bc81-f71556f20b4a' -IsLaptop $true).Status | Should -Be 'Info'
        $c = Get-TKPerfPowerCheck -Guid '381b4222-f694-41f0-9685-ff5bb260df2e' -IsLaptop $false
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Match 'Utilisation normale'
    }

    It 'mode personnalisé : nom affiché' {
        (Get-TKPerfPowerCheck -Guid '11111111-2222-3333-4444-555555555555' -Name 'Mon mode' -IsLaptop $false).Finding | Should -Match 'personnalisé \(Mon mode\)'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKPerfSystem { [pscustomobject]@{ LastBootUpTime = (Get-Date).AddDays(-1); TotalVisibleMemorySize = 8MB; FreePhysicalMemory = 4MB } }
        Mock Get-TKPerfFastStartup { $true }
        Mock Get-TKPerfProcessCpu { [pscustomobject]@{ Name = 'a'; CpuPct = 3 } }
        Mock Get-TKPerfProcessMemory { [pscustomobject]@{ Name = 'a'; MemoryBytes = 1MB } }
        Mock Get-TKPerfPageFile { [pscustomobject]@{ Name = 'C:\pagefile.sys'; AllocatedBaseSize = 4096; CurrentUsage = 10 } }
        Mock Get-TKPerfStartupItems { @() }
        Mock Get-TKPerfAutoServices { @() }
        Mock Get-TKPerfPowerScheme { [pscustomobject]@{ Guid = '381b4222-f694-41f0-9685-ff5bb260df2e'; Nom = 'Équilibré' } }
        Mock Test-TKLaptop { $false }
    }

    It 'produit les neuf vérifications sans erreur' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKPerformanceChecks))
        $r.Count | Should -Be 9
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Count | Should -Be 0
    }

    It 'powercfg illisible : seule la vérification d''alimentation est « non vérifiée »' {
        Mock Get-TKPerfPowerScheme { throw 'mode d''alimentation illisible (powercfg)' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKPerformanceChecks))
        $nv = @($r | Where-Object { $_.Status -eq 'NonVerifie' })
        $nv.Count | Should -Be 1
        $nv[0].Id | Should -Be 'performance-alimentation'
    }
}

Describe 'Invoke-TKPerformanceDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKPerformanceDiagnostic -Report None | Should -Be 2
    }
}
