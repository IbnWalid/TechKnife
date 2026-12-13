# Tests du module « Mises à jour Windows » (modules/diagnostic/Get-TKUpdateDiagnostic.ps1).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKUpdateDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-CorrectifFactice {
        param([string] $Id = 'KB5000001', [int] $JoursAvant = 3)
        [pscustomobject]@{ Id = $Id; Description = 'Security Update'; Date = (Get-Date).Date.AddDays(-$JoursAvant) }
    }
    function Get-ServiceFactice {
        param([string] $Name, [string] $StartMode = 'Manual', [string] $State = 'Stopped')
        [pscustomobject]@{ Name = $Name; DisplayName = $Name; StartMode = $StartMode; State = $State }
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

Describe 'Dernier correctif' {
    It 'récent : OK, avec le plus récent cité' {
        $c = Get-TKMajLastHotfixCheck -Hotfixes @((Get-CorrectifFactice -Id 'KB1' -JoursAvant 40), (Get-CorrectifFactice -Id 'KB2' -JoursAvant 2))
        $c.Status | Should -Be 'OK'
        $c.Finding | Should -Match 'KB2.*il y a 2 jour'
    }

    It 'Attention puis Critique selon les seuils' {
        $att = Get-TKThreshold -Name 'MiseAJourAttentionJours'
        $crit = Get-TKThreshold -Name 'MiseAJourCritiqueJours'
        (Get-TKMajLastHotfixCheck -Hotfixes @(Get-CorrectifFactice -JoursAvant $att)).Status | Should -Be 'Attention'
        (Get-TKMajLastHotfixCheck -Hotfixes @(Get-CorrectifFactice -JoursAvant $crit)).Status | Should -Be 'Critique'
    }

    It 'aucune date lisible : non vérifié' {
        (Get-TKMajLastHotfixCheck -Hotfixes @([pscustomobject]@{ Id = 'KB1'; Description = ''; Date = $null })).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Redémarrage en attente' {
    It 'aucune source : OK' {
        (Get-TKMajRebootCheck -Sources @()).Status | Should -Be 'OK'
    }

    It 'Windows Update ou composants : Attention, sources en clair' {
        $c = Get-TKMajRebootCheck -Sources @('CBS', 'WindowsUpdate')
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Be 'Redémarrage en attente : installation de composants Windows, Windows Update.'
    }

    It 'seulement des fichiers à remplacer : Info' {
        (Get-TKMajRebootCheck -Sources @('FileRename')).Status | Should -Be 'Info'
    }
}

Describe 'Services Windows Update et BITS' {
    It 'présents, en démarrage manuel et arrêtés : OK (normal)' {
        (Get-TKMajServiceCheck -Services @((Get-ServiceFactice -Name 'wuauserv'), (Get-ServiceFactice -Name 'BITS'))).Status | Should -Be 'OK'
    }

    It 'BITS désactivé : Attention ; wuauserv désactivé : Critique' {
        (Get-TKMajServiceCheck -Services @((Get-ServiceFactice -Name 'wuauserv'), (Get-ServiceFactice -Name 'BITS' -StartMode 'Disabled'))).Status | Should -Be 'Attention'
        $c = Get-TKMajServiceCheck -Services @((Get-ServiceFactice -Name 'wuauserv' -StartMode 'Disabled'), (Get-ServiceFactice -Name 'BITS'))
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'wuauserv désactivé'
    }

    It 'wuauserv introuvable : Critique' {
        (Get-TKMajServiceCheck -Services @(Get-ServiceFactice -Name 'BITS')).Finding | Should -Match 'wuauserv introuvable'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKMajHotfix { Get-CorrectifFactice }
        Mock Get-TKPendingReboot { @() }
        Mock Get-TKMajService { @((Get-ServiceFactice -Name 'wuauserv'), (Get-ServiceFactice -Name 'BITS')) }
    }

    It 'produit trois vérifications OK' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKUpdateChecks))
        $r.Count | Should -Be 3
        @($r | Where-Object { $_.Status -ne 'OK' }).Count | Should -Be 0
    }

    It 'correctifs illisibles : seule cette vérification est « non vérifiée »' {
        Mock Get-TKMajHotfix { throw 'Accès refusé' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKUpdateChecks))
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Id | Should -Be 'maj-dernier-correctif'
    }
}

Describe 'Invoke-TKUpdateDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKUpdateDiagnostic -Report None | Should -Be 2
    }
}
