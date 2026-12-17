# Tests du module « Événements critiques expliqués » (modules/diagnostic/Get-TKEventDiagnostic.ps1).
# Les événements sont simulés : aucun journal réel n'est lu.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKEventDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    # Événement factice au format de Get-WinEvent.
    function Get-EvtFactice {
        param([int] $Id, [string] $Provider = 'Test', [int] $JoursAvant = 1, [string] $Application = 'app.exe')
        [pscustomobject]@{
            Id           = $Id
            ProviderName = $Provider
            TimeCreated  = (Get-Date).AddDays(-$JoursAvant)
            Message      = "Message de l'événement $Id`r`nDeuxième ligne"
            Properties   = @([pscustomobject]@{ Value = $Application })
        }
    }
    function Get-Regle {
        param([string] $Id)
        $script:TKEvtRegles | Where-Object { $_.Id -eq $Id }
    }
}

Describe 'En-tête' {
    It 'déclare un diagnostic Windows N1 en lecture seule, sans droits administrateur' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.Platform | Should -Be 'Windows'
        $info.RequiresAdmin | Should -BeFalse
        $info.ModifiesSystem | Should -BeFalse
    }
}

Describe 'Get-TKEvtRuleCheck' {
    It 'aucun événement : OK (succès, pas une erreur)' {
        $c = Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-ecrans-bleus') -Events @() -Days 7
        $c.Status | Should -Be 'OK'
        $c.Finding | Should -Match 'Aucun écran bleu sur les 7 derniers jours'
    }

    It 'écran bleu : Critique, avec le nombre, la date, explication et conseils' {
        $c = Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-ecrans-bleus') -Events @(Get-EvtFactice -Id 1001) -Days 7
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match '^1 écran\(s\) bleu\(s\)'
        $c.Finding | Should -Match 'le dernier le \d{2}/\d{2}/\d{4}'
        $c.Explanation | Should -Not -BeNullOrEmpty
        @($c.Advice).Count | Should -BeGreaterThan 1
        @($c.Data)[0].Message | Should -Be "Message de l'événement 1001"
    }

    It 'arrêts inattendus : Attention en dessous de 3, Critique à partir de 3' {
        $regle = Get-Regle 'evenements-arrets-inattendus'
        (Get-TKEvtRuleCheck -Rule $regle -Events @((Get-EvtFactice -Id 41), (Get-EvtFactice -Id 6008)) -Days 7).Status | Should -Be 'Attention'
        (Get-TKEvtRuleCheck -Rule $regle -Events @((Get-EvtFactice -Id 41), (Get-EvtFactice -Id 41), (Get-EvtFactice -Id 6008)) -Days 7).Status | Should -Be 'Critique'
    }

    It 'erreurs disque : Attention pour 153 seul, Critique dès 7, 51 ou 55' {
        $regle = Get-Regle 'evenements-erreurs-disque'
        (Get-TKEvtRuleCheck -Rule $regle -Events @(Get-EvtFactice -Id 153) -Days 7).Status | Should -Be 'Attention'
        foreach ($id in 7, 51, 55) {
            (Get-TKEvtRuleCheck -Rule $regle -Events @((Get-EvtFactice -Id 153), (Get-EvtFactice -Id $id)) -Days 7).Status | Should -Be 'Critique'
        }
    }

    It 'WHEA : <Cas> donne <Attendu>' -ForEach @(
        @{ Cas = 'une erreur fatale (18)'; Numeros = @(18); Attendu = 'Critique' }
        @{ Cas = 'une erreur fatale parmi des erreurs corrigées'; Numeros = @(17, 17, 18); Attendu = 'Critique' }
        @{ Cas = 'une erreur corrigée isolée (17)'; Numeros = @(17); Attendu = 'Info' }
        @{ Cas = 'une erreur corrigée isolée (19)'; Numeros = @(19); Attendu = 'Info' }
        @{ Cas = 'une erreur corrigée isolée (47)'; Numeros = @(47); Attendu = 'Info' }
        @{ Cas = 'des erreurs corrigées répétées'; Numeros = @(17, 47); Attendu = 'Attention' }
        @{ Cas = 'un autre identifiant, même répété'; Numeros = @(1, 1, 1); Attendu = 'Info' }
        @{ Cas = 'une seule erreur corrigée et un autre identifiant'; Numeros = @(19, 1); Attendu = 'Info' }
    ) {
        $evenements = @($Numeros | ForEach-Object { Get-EvtFactice -Id $_ })
        (Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-materiel') -Events $evenements -Days 7).Status | Should -Be $Attendu
    }

    It 'WHEA : explication prudente ; un autre identifiant est cité, avec escalade N2 si répétitif' {
        $c = Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-materiel') -Events @(Get-EvtFactice -Id 1) -Days 7
        $c.Explanation | Should -Match 'indique en général'
        ($c.Advice -join ' ') | Should -Match 'Relever l''identifiant \(1\).*escalader en N2'
    }

    It 'délais DNS : Info sous le seuil, Attention au-delà' {
        $regle = Get-Regle 'evenements-delais-dns'
        $seuil = Get-TKThreshold -Name 'DnsDelaisAttention'
        $peu = @(1..($seuil - 1) | ForEach-Object { Get-EvtFactice -Id 1014 })
        $beaucoup = @(1..$seuil | ForEach-Object { Get-EvtFactice -Id 1014 })
        (Get-TKEvtRuleCheck -Rule $regle -Events $peu -Days 7).Status | Should -Be 'Info'
        (Get-TKEvtRuleCheck -Rule $regle -Events $beaucoup -Days 7).Status | Should -Be 'Attention'
    }

    It 'mises à jour et stratégies : Attention ; profil temporaire : Critique' {
        (Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-mises-a-jour') -Events @(Get-EvtFactice -Id 20) -Days 7).Status | Should -Be 'Attention'
        (Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-strategies') -Events @(Get-EvtFactice -Id 1129) -Days 7).Status | Should -Be 'Attention'
        (Get-TKEvtRuleCheck -Rule (Get-Regle 'evenements-profils-temporaires') -Events @(Get-EvtFactice -Id 1511) -Days 7).Status | Should -Be 'Critique'
    }

    It 'chaque règle a un constat OK, une explication et au moins deux conseils' {
        foreach ($regle in $script:TKEvtRegles) {
            $regle.OK | Should -Not -BeNullOrEmpty -Because $regle.Id
            $regle.Explanation | Should -Not -BeNullOrEmpty -Because $regle.Id
            @($regle.Advice).Count | Should -BeGreaterOrEqual 2 -Because $regle.Id
        }
    }
}

Describe 'Get-TKEvtAppCrashCheck' {
    It 'aucun plantage : OK' {
        (Get-TKEvtAppCrashCheck -Events @() -Days 7).Status | Should -Be 'OK'
    }

    It 'regroupe par application et cite la plus fréquente' {
        $evenements = @(
            (Get-EvtFactice -Id 1000 -Application 'compta.exe'),
            (Get-EvtFactice -Id 1000 -Application 'compta.exe'),
            (Get-EvtFactice -Id 1002 -Application 'compta.exe'),
            (Get-EvtFactice -Id 1000 -Application 'notes.exe')
        )
        $c = Get-TKEvtAppCrashCheck -Events $evenements -Days 7
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'compta\.exe \(3 fois\)'
        @($c.Data).Count | Should -Be 2
        @($c.Data)[0].Plantages | Should -Be 2
        @($c.Data)[0].Blocages | Should -Be 1
    }
}

Describe 'Get-TKEvtEvents' {
    It 'renvoie une liste vide quand aucun événement ne correspond' {
        Mock Get-WinEvent {
            throw (New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList (New-Object -TypeName System.Exception -ArgumentList 'Aucun'), 'NoMatchingEventsFound', 'ObjectNotFound', $null)
        }
        @(Get-TKEvtEvents -LogName 'System' -Id 1001 -Days 7).Count | Should -Be 0
    }

    It 'renvoie une liste vide quand le fournisseur n''existe pas sur la machine' {
        Mock Get-WinEvent {
            throw (New-Object -TypeName System.Management.Automation.ErrorRecord -ArgumentList (New-Object -TypeName System.Exception -ArgumentList 'Absent'), 'NoMatchingProvidersFound', 'ObjectNotFound', $null)
        }
        @(Get-TKEvtEvents -LogName 'System' -ProviderName 'X' -Days 7).Count | Should -Be 0
    }

    It 'propage une autre erreur (journal illisible)' {
        Mock Get-WinEvent { throw 'Accès refusé au journal' }
        { Get-TKEvtEvents -LogName 'System' -Days 7 } | Should -Throw '*Accès refusé*'
    }

    It 'filtre sur la période demandée' {
        Mock Get-WinEvent { @() }
        $null = Get-TKEvtEvents -LogName 'System' -Id 41 -Days 14
        Should -Invoke Get-WinEvent -Times 1 -Exactly -ParameterFilter {
            $FilterHashtable.LogName -eq 'System' -and $FilterHashtable.StartTime -lt (Get-Date).AddDays(-13)
        }
    }
}

Describe 'Get-TKEventChecks avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
    }

    It 'produit une vérification par type d''événement, toutes OK sans événement' {
        Mock Get-TKEvtEvents { @() }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKEventChecks -Days 7))
        $r.Count | Should -Be ($script:TKEvtRegles.Count + 1)
        @($r | Where-Object { $_.Status -ne 'OK' }).Count | Should -Be 0
    }

    It 'un journal illisible donne « non vérifié » sans casser les autres' {
        Mock Get-TKEvtEvents { throw 'Journal Application illisible' } -ParameterFilter { $LogName -eq 'Application' }
        Mock Get-TKEvtEvents { @() } -ParameterFilter { $LogName -eq 'System' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKEventChecks -Days 7))
        $nv = @($r | Where-Object { $_.Status -eq 'NonVerifie' })
        $nv.Count | Should -Be 2
        $nv[0].Finding | Should -Match 'Journal Application illisible'
        @($r | Where-Object { $_.Status -eq 'OK' }).Count | Should -Be ($r.Count - 2)
    }
}

Describe 'Invoke-TKEventDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKEventDiagnostic -Report None | Should -Be 2
    }
}
