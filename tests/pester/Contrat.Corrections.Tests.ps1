# Contrat des modules de correction (ModifiesSystem: true) : vérifié sur chaque module de
# modules/correction, présent ou futur, sans liste à tenir à jour.
# Les scripts des étapes sont remplacés par des témoins : aucune correction n'est exécutée.

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $racine 'core') 'TechKnife.Core.psm1') -Force
    $script:Corrections = @(Get-TKModules -Root $racine -Platform Windows | Where-Object { $_.ModifiesSystem -and $_.Type -ne 'Bash' } |
            ForEach-Object { @{ Id = $_.Id; Chemin = $_.Path; Admin = $_.RequiresAdmin; Categorie = $_.Category } })
}

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Contrat.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

Describe 'Le contrôle du contrat détecte un module fautif' {
    It 'signale chaque écart' {
        $f = Join-Path $TestDrive 'Repair-TKFautif.ps1'
        $code = @('param([switch] $DryRun)', '$c = "dir"', '& $c', 'Remove-Item -Path C:\x -Recurse', 'Invoke-Expression $c',
            'Restart-Computer', '[System.IO.Directory]::Delete("C:\x", $true)', 'gpupdate.exe ''/force'' ''/logoff''')
        [System.IO.File]::WriteAllText($f, ($code -join "`r`n"))
        $a = (Get-TKContratAnomalie -Path $f) -join "`n"
        foreach ($attendu in @('construite à l''exécution', 'Remove-Item', 'Invoke-Expression', 'Restart-Computer', 'Delete',
                'logoff', 'Get-TKFautifPlan absente', 'Invoke-TKRemediation', '-Force absent', '-Report absent', 'aide incomplète', 'non protégé')) {
            $a | Should -Match ([regex]::Escape($attendu))
        }
    }
}

Describe 'Contrat : <Id>' -AllowNullOrEmptyForEach -ForEach $script:Corrections {
    BeforeAll {
        . $Chemin
        $script:Nom = $Id -replace '^[A-Za-z]+-TK', ''
        $script:RacineTK = Join-Path $TestDrive $Id
        # Plan du module, prérequis satisfaits, chaque script remplacé par un témoin.
        function Get-PlanTemoin {
            $plan = & ('Get-TK' + $script:Nom + 'Plan')
            $script:Trace = New-Object -TypeName System.Collections.Generic.List[string]
            $plan.Prerequisite = { }
            $plan.Measure = $null
            foreach ($etape in $plan.Steps) {
                $etape.Script = { $script:Trace.Add('execute') }
                $etape.Skip = $null
                $etape.Preview = $null
            }
            return $plan
        }
        function Get-TypesJournal {
            @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'logs') -Filter 'intervention-*.jsonl' |
                    ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName) } | ForEach-Object { ($_ | ConvertFrom-Json).type })
        }
    }

    BeforeEach {
        if (Test-Path -LiteralPath $script:RacineTK) { Remove-Item -LiteralPath $script:RacineTK -Recurse -Force }
        Mock -ModuleName TechKnife.Core Test-TKAdmin { $true }
        Mock -ModuleName TechKnife.Core Test-TKRemoteSession { $false }
        Mock -ModuleName TechKnife.Core Write-TKCheckText { }
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Confirm-TKAction { [bool] $Force }
    }

    It 'respecte le contrat à la lecture du code' {
        (Get-TKContratAnomalie -Path $Chemin) -join "`n" | Should -BeNullOrEmpty
        $Categorie | Should -Be 'Correction'
    }

    It 'plan complet : prérequis, étapes décrites, impact annoncé, retour en arrière' {
        $plan = & ('Get-TK' + $script:Nom + 'Plan')
        $plan.Title | Should -Not -BeNullOrEmpty
        $plan.Rollback | Should -Not -BeNullOrEmpty
        $plan.Prerequisite | Should -BeOfType [scriptblock]
        [bool] $plan.RequireAdmin | Should -Be $Admin
        @($plan.Steps).Count | Should -BeGreaterThan 0
        foreach ($etape in $plan.Steps) {
            $etape.Description | Should -Not -BeNullOrEmpty
            $etape.Cible | Should -Not -BeNullOrEmpty -Because $etape.Description
            $etape.Script | Should -BeOfType [scriptblock]
            if ($etape.SeparateConfirm) { $etape.Id | Should -Not -BeNullOrEmpty }
        }
        @($plan.Steps | Where-Object { $_.Impact }).Count | Should -BeGreaterThan 0
    }

    It 'simulation : aucune étape exécutée, journal « Simulation » seulement' {
        Invoke-TKRemediation -Plan (Get-PlanTemoin) -Root $script:RacineTK -DryRun -Report None | Should -Be 0
        $script:Trace.Count | Should -Be 0
        Get-TypesJournal | Should -Contain 'Simulation'
        Get-TypesJournal | Should -Not -Contain 'Modification'
    }

    It 'refus de la confirmation : code 2, rien n''est exécuté' {
        Invoke-TKRemediation -Plan (Get-PlanTemoin) -Root $script:RacineTK -Report None | Should -Be 2
        $script:Trace.Count | Should -Be 0
    }

    It 'appliquée : chaque étape est inscrite « Modification » au journal' {
        $plan = Get-PlanTemoin
        $accepter = @($plan.Steps | Where-Object { $_.SeparateConfirm } | ForEach-Object { $_.Id })
        Invoke-TKRemediation -Plan $plan -Root $script:RacineTK -Report None -Force -Accept $accepter | Should -Be 0
        $script:Trace.Count | Should -Be @($plan.Steps).Count
        @(Get-TypesJournal | Where-Object { $_ -eq 'Modification' }).Count | Should -Be @($plan.Steps).Count
    }

    It 'sans droits administrateur : code 2 si le module les exige' -Skip:(-not $Admin) {
        Mock -ModuleName TechKnife.Core Test-TKAdmin { $false }
        Invoke-TKRemediation -Plan (Get-PlanTemoin) -Root $script:RacineTK -Report None -Force | Should -Be 2
        $script:Trace.Count | Should -Be 0
    }
}

# Sur un vrai Windows : le module complet, en simulation uniquement, par le launcher.
Describe 'Simulation réelle : <Id>' -Skip:(-not $script:SurWindows) -AllowNullOrEmptyForEach -ForEach $script:Corrections {
    It '-DryRun : code 0 ou 2, aucune modification au journal' {
        $copie = Join-Path $TestDrive ('tk-' + $Id)
        $null = New-Item -ItemType Directory -Path $copie -Force
        foreach ($d in @('core', 'config', 'modules')) {
            Copy-Item -LiteralPath (Join-Path $script:Racine $d) -Destination $copie -Recurse
        }
        Copy-Item -LiteralPath (Join-Path $script:Racine 'Launch.ps1') -Destination $copie
        $moteur = (Get-Process -Id $PID).Path
        $ErrorActionPreference = 'Continue'
        $sortie = (& $moteur -NoProfile -ExecutionPolicy Bypass -File (Join-Path $copie 'Launch.ps1') -Module $Id -DryRun 2>&1 | Out-String)
        @(0, 2) | Should -Contain $LASTEXITCODE -Because $sortie
        $journal = @(Get-ChildItem -LiteralPath (Join-Path $copie 'logs') -Filter 'intervention-*.jsonl' |
                ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName) })
        @($journal | Where-Object { $_ -match '"type":"Modification"' }).Count | Should -Be 0
    }
}
