# Tests de l'interface en ligne de commande (core/TechKnife.Interface.ps1) et du
# lanceur commun des diagnostics (Invoke-TKDiagnostic).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
    $script:Env = [pscustomobject]@{ Root = 'R'; LogDir = 'C:\TK\logs'; ReportDir = 'C:\TK\reports'; IsFallback = $false; SessionId = '20261213-101500-abc123' }
    $script:Hote = [pscustomobject]@{ Machine = 'PC-ACCUEIL'; OS = 'Windows 11 Pro'; User = 'technicien'; DomainLabel = 'Groupe de travail'; Domain = 'WORKGROUP' }
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Format-TKBanner' {
    It 'encadre machine, OS, utilisateur, domaine, droits, simulation, journaux et session (ASCII)' {
        $lignes = @(Format-TKBanner -HostInfo $script:Hote -Environnement $script:Env -Simulation $false -Admin $false)
        $texte = ($lignes | ForEach-Object { $_.Text }) -join "`n"
        $texte | Should -Match 'PC-ACCUEIL'
        $texte | Should -Match 'Windows 11 Pro'
        $texte | Should -Match 'technicien'
        $texte | Should -Match 'Groupe de travail\s*: WORKGROUP'
        $texte | Should -Match 'Droits admin\s*: non'
        $texte | Should -Match 'C:\\TK\\logs'
        $texte | Should -Match '20261213-101500-abc123'
        $lignes[0].Text | Should -Match '^\+-+\+$'
        $lignes[-1].Text | Should -Match '^\+-+\+$'
        # Toutes les lignes du cadre ont la même largeur.
        @($lignes | ForEach-Object { $_.Text.Length } | Select-Object -Unique).Count | Should -Be 1
        # Cadre en ASCII (les accents du texte sont permis, pas les caractères de dessin).
        ($texte -match '[\u2500-\u257F]') | Should -BeFalse
    }

    It 'rend la simulation bien visible quand elle est active' {
        $lignes = @(Format-TKBanner -HostInfo $script:Hote -Environnement $script:Env -Simulation $true -Admin $true)
        $sim = $lignes | Where-Object { $_.Text -match 'SIMULATION ACTIVE' }
        $sim | Should -Not -BeNullOrEmpty
        $sim.Color | Should -Be 'Green'
        ($lignes | Where-Object { $_.Text -match 'Droits admin\s*: oui' }) | Should -Not -BeNullOrEmpty
    }

    It 'affiche « Serveur » sur un Windows Server, rien de tel sur un poste' {
        $serveur = [pscustomobject]@{ Machine = 'SRV'; OS = 'Windows Server 2022'; User = 'technicien'; DomainLabel = 'Domaine'; Domain = 'example.com'; IsServer = $true }
        $lignes = @(Format-TKBanner -HostInfo $serveur -Environnement $script:Env -Simulation $false -Admin $false)
        @($lignes | Where-Object { $_.Text -match 'Type de machine\s*: Serveur' }).Count | Should -Be 1
        @($lignes | ForEach-Object { $_.Text.Length } | Select-Object -Unique).Count | Should -Be 1
        $poste = @(Format-TKBanner -HostInfo $script:Hote -Environnement $script:Env -Simulation $false -Admin $false)
        @($poste | Where-Object { $_.Text -match 'Serveur' }).Count | Should -Be 0
    }

    It 'signale le repli dans le dossier temporaire' {
        $repli = [pscustomobject]@{ Root = 'R'; LogDir = '/tmp/TechKnife-1000/logs'; ReportDir = 'x'; IsFallback = $true; SessionId = '20261213-101500-abc123' }
        $texte = (Format-TKBanner -HostInfo $script:Hote -Environnement $repli -Simulation $false -Admin $false | ForEach-Object { $_.Text }) -join "`n"
        $texte | Should -Match 'repli'
    }

    It 'coupe un chemin trop long sans casser le cadre' {
        $long = [pscustomobject]@{ Root = 'R'; LogDir = ('C:\' + ('dossier\' * 30) + 'logs'); ReportDir = 'x'; IsFallback = $false; SessionId = '20261213-101500-abc123' }
        $lignes = @(Format-TKBanner -HostInfo $script:Hote -Environnement $long -Simulation $false -Admin $false)
        @($lignes | ForEach-Object { $_.Text.Length } | Select-Object -Unique).Count | Should -Be 1
        ($lignes | Where-Object { $_.Text -match '\.\.\.' }) | Should -Not -BeNullOrEmpty
    }
}

Describe 'Get-TKHostInfo : poste ou serveur' {
    It 'ProductType <Type> : IsServer <Attendu>' -ForEach @(
        @{ Type = 1; Attendu = $false }
        @{ Type = 2; Attendu = $true }
        @{ Type = 3; Attendu = $true }
    ) {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $true }
        $script:TypeMachine = $Type
        Mock -ModuleName TechKnife.Core Get-CimInstance { [pscustomobject]@{ Caption = 'Windows'; ProductType = $script:TypeMachine; PartOfDomain = $false; Workgroup = 'WORKGROUP' } }
        (Get-TKHostInfo).IsServer | Should -Be $Attendu
    }
}

Describe 'Format-TKMenu' {
    BeforeAll {
        $script:Modules = @(
            [pscustomobject]@{ Id = 'a'; Name = 'Événements'; Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $false },
            [pscustomobject]@{ Id = 'b'; Name = 'Serveur'; Category = 'Diagnostic'; Level = 'N2'; RequiresAdmin = $true; ModifiesSystem = $false },
            [pscustomobject]@{ Id = 'c'; Name = 'Fiche'; Category = 'Inventaire'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $true }
        )
    }

    It 'commence par 0 Bilan rapide puis liste par catégorie, numéros alignés' {
        $lignes = @(Format-TKMenu -Modules $script:Modules -Admin $true)
        $textes = @($lignes | ForEach-Object { $_.Text })
        ($textes | Where-Object { $_ -match '^\s+0\. Bilan rapide' }) | Should -Not -BeNullOrEmpty
        [array]::IndexOf($textes, ($textes | Where-Object { $_ -match 'Bilan rapide' } | Select-Object -First 1)) |
            Should -BeLessThan ([array]::IndexOf($textes, '  Diagnostic'))
        $textes | Should -Contain '    1. [N1] Événements'
        $textes | Should -Contain '    2. [N2] Serveur [ADMIN]'
        $textes | Should -Contain '    3. [N1] Fiche [MODIFIE]'
        $textes | Should -Contain '  Inventaire'
    }

    It 'grise les modules [ADMIN] sans les droits' {
        $ligne = @(Format-TKMenu -Modules $script:Modules -Admin $false) | Where-Object { $_.Text -match 'Serveur' }
        $ligne.Color | Should -Be 'DarkGray'
        $ligne.Text | Should -Match 'droits requis'
    }
}

Describe 'Test-TKQuickScanModule' {
    It 'retient les diagnostics N1 en lecture seule, sans droits admin' {
        Test-TKQuickScanModule -Info ([pscustomobject]@{ Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $false }) | Should -BeTrue
    }

    It 'module QuickScan: Server : seulement sur un serveur, jamais s''il exige les droits ou modifie' {
        $info = [pscustomobject]@{ Category = 'Diagnostic'; Level = 'N2'; RequiresAdmin = $false; ModifiesSystem = $false; QuickScan = 'Server' }
        Test-TKQuickScanModule -Info $info | Should -BeFalse
        Test-TKQuickScanModule -Info $info -Server | Should -BeTrue
        $info.ModifiesSystem = $true
        Test-TKQuickScanModule -Info $info -Server | Should -BeFalse
        $info.ModifiesSystem = $false
        $info.RequiresAdmin = $true
        Test-TKQuickScanModule -Info $info -Server | Should -BeFalse
    }

    It 'écarte N2, ADMIN, MODIFIE et les autres catégories' {
        Test-TKQuickScanModule -Info ([pscustomobject]@{ Category = 'Diagnostic'; Level = 'N2'; RequiresAdmin = $false; ModifiesSystem = $false }) | Should -BeFalse
        Test-TKQuickScanModule -Info ([pscustomobject]@{ Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $true; ModifiesSystem = $false }) | Should -BeFalse
        Test-TKQuickScanModule -Info ([pscustomobject]@{ Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $true }) | Should -BeFalse
        Test-TKQuickScanModule -Info ([pscustomobject]@{ Category = 'Inventaire'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $false }) | Should -BeFalse
    }
}

Describe 'Format-TKQuickScanTable' {
    It 'aligne une ligne par module avec les comptes par statut' {
        $c = { param($s) New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status $s -Finding 'f' }
        $resultats = @(
            [pscustomobject]@{ Title = 'Événements critiques'; Checks = @((& $c OK), (& $c Critique)) },
            [pscustomobject]@{ Title = 'Réseau'; Checks = @((& $c Attention), (& $c NonVerifie), (& $c OK)) }
        )
        $lignes = @(Format-TKQuickScanTable -Results $resultats)
        $lignes[0] | Should -Match '^Module\s+OK\s+À surveiller\s+Critique\s+Non vérifiée$'
        $lignes | Should -Contain ('Événements critiques'.PadRight(30) + '   1             0         1             0')
        @($lignes | ForEach-Object { $_.Length } | Select-Object -Unique).Count | Should -BeLessOrEqual 2
    }
}

Describe 'Get-TKModuleResults' {
    It 'lit les résultats JSON d''un module PowerShell' {
        $logs = Join-Path $TestDrive 'logs-json'
        $null = New-Item -ItemType Directory -Path $logs -Force
        $null = Save-TKCheckResults -Checks @(New-TKCheck -Id 'a' -Category 'c' -Name 'n' -Status Attention -Finding 'f') `
            -ModuleId 'Get-TKTest' -Title 'Test' -SessionId '20261213-101500-abc123' -LogDir $logs -ReportPaths 'r.html'
        $r = Get-TKModuleResults -ModuleId 'Get-TKTest' -SessionId '20261213-101500-abc123' -LogDir $logs
        $r.Title | Should -Be 'Test'
        @($r.Checks)[0].Status | Should -Be 'Attention'
        $r.Reports | Should -Be @('r.html')
    }

    It 'lit les résultats TSV d''un module Bash et son rapport' {
        $logs = Join-Path $TestDrive 'logs-tsv'
        $null = New-Item -ItemType Directory -Path $logs -Force
        $base = Join-Path $logs 'resultats-tk-test-20261213-101500-abc123'
        [System.IO.File]::WriteAllText($base + '.tsv', "a`tCritique`tServices`tEn échec`tArrêté`tRedémarrer|Escalader`n")
        [System.IO.File]::WriteAllText($base + '.rapport', "/tmp/r.txt`n")
        $r = Get-TKModuleResults -ModuleId 'tk-test' -SessionId '20261213-101500-abc123' -LogDir $logs
        @($r.Checks)[0].Status | Should -Be 'Critique'
        @(@($r.Checks)[0].Advice).Count | Should -Be 2
        $r.Reports | Should -Be @('/tmp/r.txt')
    }

    It 'renvoie $null quand le module n''a pas produit de résultats' {
        Get-TKModuleResults -ModuleId 'absent' -SessionId '20261213-101500-abc123' -LogDir $TestDrive | Should -BeNullOrEmpty
    }
}

Describe 'Invoke-TKDiagnostic' {
    BeforeEach {
        $script:RacineDiag = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = Initialize-TKEnvironment -Root $script:RacineDiag
        Mock -ModuleName TechKnife.Core Write-TKCheckText { }
    }

    It 'exécute les vérifications, écrit le rapport et les résultats, renvoie 0' {
        $code = Invoke-TKDiagnostic -Title 'Diagnostic de test' -ModuleId 'Get-TKTest' -Root $script:RacineDiag -Report Html -NoProgress -Checks @(
            @{ Id = 't1'; Category = 'Test'; Name = 'Un'; Script = { New-TKCheck -Id 't1' -Category 'Test' -Name 'Un' -Status OK -Finding 'ok' } }
        )
        $code | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineDiag 'reports') -Filter 'rapport-diagnostic-de-test-*.html').Count | Should -Be 1
        $sid = (Get-ChildItem -LiteralPath (Join-Path $script:RacineDiag 'logs') -Filter 'resultats-Get-TKTest-*.json').Count
        $sid | Should -Be 1
    }

    It 'sans rapport avec -Report None, et n''affiche que le récapitulatif pendant un bilan rapide' {
        $ancien = $env:TK_QUICKSCAN
        $env:TK_QUICKSCAN = '1'
        try {
            $null = Invoke-TKDiagnostic -Title 'Diag bilan' -ModuleId 'Get-TKBilan' -Root $script:RacineDiag -Report None -NoProgress -Checks @(
                { New-TKCheck -Id 't1' -Category 'Test' -Name 'Un' -Status Critique -Finding 'ko' }
            )
        }
        finally {
            $env:TK_QUICKSCAN = $ancien
        }
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineDiag 'reports') -Filter 'rapport-*').Count | Should -Be 0
        Should -Invoke -ModuleName TechKnife.Core Write-TKCheckText -ParameterFilter { $Text -match '^\[ X \]' } -Times 0 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Write-TKCheckText -ParameterFilter { $Text -match '1 critique' } -Times 1 -Exactly
    }

    It 'lancé par le launcher (TK_LAUNCHER=1) : le récapitulatif est laissé au launcher' {
        $ancien = $env:TK_LAUNCHER
        $env:TK_LAUNCHER = '1'
        try {
            $null = Invoke-TKDiagnostic -Title 'Diag launcher' -ModuleId 'Get-TKL' -Root $script:RacineDiag -Report None -NoProgress -Checks @(
                { New-TKCheck -Id 't1' -Category 'Test' -Name 'Un' -Status OK -Finding 'ok' }
            )
        }
        finally {
            $env:TK_LAUNCHER = $ancien
        }
        Should -Invoke -ModuleName TechKnife.Core Write-TKCheckText -ParameterFilter { $Text -match 'Bilan :' } -Times 0 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Write-TKCheckText -ParameterFilter { $Text -match '\[ OK \]' } -Times 1 -Exactly
    }

    It 'utilise TK_MODULE_ID transmis par le launcher' {
        $ancien = $env:TK_MODULE_ID
        $env:TK_MODULE_ID = 'Id-Launcher'
        try {
            $null = Invoke-TKDiagnostic -Title 'Diag id' -ModuleId 'Get-TKAutre' -Root $script:RacineDiag -Report None -NoProgress -Checks @(
                { New-TKCheck -Id 't1' -Category 'Test' -Name 'Un' -Status OK -Finding 'ok' }
            )
        }
        finally {
            $env:TK_MODULE_ID = $ancien
        }
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineDiag 'logs') -Filter 'resultats-Id-Launcher-*.json').Count | Should -Be 1
    }
}

Describe 'Revérification d''un seul point (TK_ONLY_CHECK)' {
    AfterEach { $env:TK_ONLY_CHECK = $null }

    It 'n''exécute que la vérification demandée' {
        $racineTest = Join-Path $TestDrive 'seule'
        $environnement = Initialize-TKEnvironment -Root $racineTest
        $definitions = @(
            @{ Id = 'un'; Category = 'c'; Name = 'Un'; Script = { New-TKCheck -Id 'un' -Category 'c' -Name 'Un' -Status OK -Finding 'f' } },
            @{ Id = 'deux'; Category = 'c'; Name = 'Deux'; Script = { New-TKCheck -Id 'deux' -Category 'c' -Name 'Deux' -Status OK -Finding 'f' } })
        $env:TK_ONLY_CHECK = 'deux'
        Invoke-TKDiagnostic -Title 'T' -ModuleId 'M' -Root $racineTest -Checks $definitions -Report None -NoProgress | Should -Be 0
        $fichiers = @(Get-ChildItem -LiteralPath $environnement.LogDir -Filter 'resultats-M-*.json')
        $fichiers.Count | Should -Be 1
        $r = Read-TKCheckResults -Path $fichiers[0].FullName
        @($r.Checks).Count | Should -Be 1
        @($r.Checks)[0].Id | Should -Be 'deux'
    }

    It 'accepte une liste séparée par des virgules (revérification après une correction lancée seule)' {
        $racineTest = Join-Path $TestDrive 'liste'
        $environnement = Initialize-TKEnvironment -Root $racineTest
        $definitions = @(
            @{ Id = 'un'; Category = 'c'; Name = 'Un'; Script = { New-TKCheck -Id 'un' -Category 'c' -Name 'Un' -Status OK -Finding 'f' } },
            @{ Id = 'deux'; Category = 'c'; Name = 'Deux'; Script = { New-TKCheck -Id 'deux' -Category 'c' -Name 'Deux' -Status OK -Finding 'f' } },
            @{ Id = 'trois'; Category = 'c'; Name = 'Trois'; Script = { New-TKCheck -Id 'trois' -Category 'c' -Name 'Trois' -Status OK -Finding 'f' } })
        $env:TK_ONLY_CHECK = 'un, trois'
        Invoke-TKDiagnostic -Title 'T' -ModuleId 'L' -Root $racineTest -Checks $definitions -Report None -NoProgress | Should -Be 0
        $f = @(Get-ChildItem -LiteralPath $environnement.LogDir -Filter 'resultats-L-*.json')[0]
        @((Read-TKCheckResults -Path $f.FullName).Checks | ForEach-Object { $_.Id }) | Should -Be @('un', 'trois')
    }
}

Describe 'Résultats Bash (TSV) : correction et module d''origine' {
    It 'lit les colonnes 7 (correction) et 8 (module), et accepte un fichier à 6 colonnes' {
        $dossier = Join-Path $TestDrive 'tsv'
        $null = New-Item -ItemType Directory -Path $dossier -Force
        $t = "`t"
        $lignes = @(
            ('a', 'Critique', 'cat', 'constat', '', '', 'tk-test', 'tk-diag' -join $t),
            ('b', 'OK', 'cat', 'constat', '', '' -join $t))
        [System.IO.File]::WriteAllLines((Join-Path $dossier 'resultats-tk-diag-s1.tsv'), $lignes)
        $checks = @((Get-TKModuleResults -ModuleId 'tk-diag' -SessionId 's1' -LogDir $dossier).Checks)
        $checks.Count | Should -Be 2
        $checks[0].Remediation | Should -Be 'tk-test'
        $checks[1].Remediation | Should -Be ''
    }
}
