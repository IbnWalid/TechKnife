# Tests du launcher Windows (Launch.ps1 et Launch.cmd) sur des modules de test.

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

BeforeAll {
    # Variables de BeforeDiscovery absentes à l'exécution : la plateforme est recalculée ici.
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Launch = Join-Path $script:Racine 'Launch.ps1'
    $script:Moteur = (Get-Process -Id $PID).Path

    # Crée une racine TechKnife factice avec quatre modules de test (plateforme All).
    function Initialize-RacineTest {
        param([string] $Chemin)
        $dossier = Join-Path (Join-Path $Chemin 'modules') 'tests'
        $null = New-Item -ItemType Directory -Path $dossier -Force
        $entete = {
            param($Nom, $Admin, $Modifie)
            @('# .TOOLKIT', "# Name: $Nom", '# Category: Tests', '# Level: N1', '# Platform: All',
                "# RequiresAdmin: $Admin", "# ModifiesSystem: $Modifie", '# Description: Module de test.', '# .ENDTOOLKIT')
        }
        $utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
        $ecrire = {
            param($Nom, $Lignes)
            [System.IO.File]::WriteAllText((Join-Path $dossier $Nom), ($Lignes -join "`r`n") + "`r`n", $utf8)
        }
        & $ecrire 'Ok.ps1' ((& $entete 'Module OK' 'false' 'false') + @(
                'param([switch] $DryRun)',
                'Write-Output ("MODULE-OK DRYRUN=" + $DryRun + " SESSION=" + $env:TK_SESSION_ID + " EDITION=" + $PSVersionTable.PSEdition + " ENVDRY=" + $env:TK_DRY_RUN)',
                'exit 0'))
        & $ecrire 'Plante.ps1' ((& $entete 'Module qui plante' 'false' 'false') + @('throw ''panne simulée''') )
        & $ecrire 'Sortie.ps1' ((& $entete 'Module code 3' 'false' 'false') + @('exit 3'))
        & $ecrire 'Admin.ps1' ((& $entete 'Module admin' 'true' 'true') + @('Write-Output ''MODULE-ADMIN''', 'exit 0'))
        # Module de diagnostic factice (catégorie Diagnostic, N1, lecture seule : retenu par le bilan rapide).
        $core = Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1'
        $diag = @('# .TOOLKIT', '# Name: Diagnostic factice', '# Category: Diagnostic', '# Level: N1', '# Platform: All',
            '# RequiresAdmin: false', '# ModifiesSystem: false', '# Description: Diagnostic de test.', '# .ENDTOOLKIT',
            'param([switch] $DryRun, [string] $Report = ''Html'')',
            "Import-Module -Name '$core'",
            'exit (Invoke-TKDiagnostic -Title ''Diagnostic factice'' -ModuleId ''Diag'' -Root $env:TK_ROOT -Report $Report -Checks @(',
            '    @{ Id = ''d1''; Category = ''Test''; Name = ''Un''; Script = { New-TKCheck -Id ''d1'' -Category ''Test'' -Name ''Un'' -Status OK -Finding ''Point correct.'' } },',
            '    @{ Id = ''d2''; Category = ''Test''; Name = ''Deux''; Script = { New-TKCheck -Id ''d2'' -Category ''Test'' -Name ''Deux'' -Status Critique -Finding ''Point critique.'' -Explanation ''Grave.'' -Advice ''Agir.'' } }',
            '))')
        & $ecrire 'Diag.ps1' $diag
    }

    function Invoke-Launcher {
        param([string[]] $Arguments)
        # Le stderr du module (ex. throw) ne doit pas interrompre le test : en 5.1, 2>&1 le change en erreur.
        $ErrorActionPreference = 'Continue'
        $sortie = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Launch @Arguments 2>&1
        return @{ Code = $LASTEXITCODE; Texte = ($sortie | Out-String) }
    }
}

Describe 'Launch.ps1 (processus)' {
    BeforeAll {
        $script:RacineTK = Join-Path $TestDrive 'Racine TK (test)'
        Initialize-RacineTest -Chemin $script:RacineTK
    }

    It '-Module sur un diagnostic affiche le récapitulatif sur une ligne' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Diag')
        $r.Code | Should -Be 0
        $r.Texte | Should -Match '1 OK · 0 à surveiller · 1 critique · 0 non vérifiée'
    }

    It '-QuickScan enchaîne les diagnostics N1 et produit un seul rapport de bilan' {
        $avant = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'rapport-diagnostic-factice-*' -ErrorAction SilentlyContinue).Count
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-QuickScan')
        $r.Code | Should -Be 0
        $r.Texte | Should -Match 'Module\s+OK\s+À surveiller'
        $r.Texte | Should -Match 'Diagnostic factice'
        $r.Texte | Should -Not -Match 'MODULE-OK'
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'rapport-bilan-rapide-*.html').Count | Should -Be 1
        # Aucun rapport individuel ajouté par le bilan.
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'rapport-diagnostic-factice-*').Count | Should -Be $avant
    }

    It 'sans couleur quand la sortie est redirigée (aucune séquence ANSI)' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Diag')
        $r.Texte | Should -Not -Match ([char] 27)
    }

    It '-List affiche les modules par catégorie avec niveau et marqueurs' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-List')
        $r.Code | Should -Be 0
        $r.Texte | Should -Match 'Tests'
        $r.Texte | Should -Match '\[N1\] Module OK'
        $r.Texte | Should -Match 'Module admin.*\[ADMIN\].*\[MODIFIE\]'
        $r.Texte | Should -Not -Match 'Module OK.*\[MODIFIE\]'
    }

    It '-Module lance le module dans un processus enfant du même moteur, avec la session' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Ok')
        $r.Code | Should -Be 0
        $r.Texte | Should -Match 'MODULE-OK DRYRUN=False SESSION=\d{8}-\d{6}-[0-9a-f]{6}'
        $r.Texte | Should -Match ('EDITION=' + $PSVersionTable.PSEdition)
    }

    It '-Module accepte aussi le nom affiché' {
        (Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'module ok')).Texte | Should -Match 'MODULE-OK'
    }

    It '-DryRun transmet -DryRun et TK_DRY_RUN=1 au module' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Ok', '-DryRun')
        $r.Texte | Should -Match 'MODULE-OK DRYRUN=True'
        $r.Texte | Should -Match 'ENVDRY=1'
    }

    It 'un module qui fait throw ne fait pas tomber le launcher, qui affiche le code retour' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Plante')
        $r.Code | Should -Be 1
        $r.Texte | Should -Match 'Module qui plante.*code retour 1'
    }

    It 'un module qui fait exit 3 : le launcher affiche et renvoie 3' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Sortie')
        $r.Code | Should -Be 3
        $r.Texte | Should -Match 'code retour 3'
    }

    It 'un module inconnu donne un message clair et le code 1' {
        $r = Invoke-Launcher -Arguments @('-Root', $script:RacineTK, '-Module', 'Inexistant')
        $r.Code | Should -Be 1
        $r.Texte | Should -Match 'introuvable'
    }
}

Describe 'Launch.ps1 (fonctions)' {
    BeforeAll {
        . $script:Launch
        $script:RacineTK = Join-Path $TestDrive 'Racine fonctions'
        Initialize-RacineTest -Chemin $script:RacineTK
        $script:EnvTK = Initialize-TKEnvironment -Root $script:RacineTK
        $script:Modules = @(Get-TKModules -Root $script:RacineTK -Platform Linux)
        if ($script:SurWindows) {
            $script:Modules = @(Get-TKModules -Root $script:RacineTK -Platform Windows)
        }
    }

    BeforeEach {
        Mock Write-TKMenuLine { }
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
    }

    It 'continue après un module qui plante puis lance le suivant' {
        $plante = $script:Modules | Where-Object { $_.Id -eq 'Plante' }
        $ok = $script:Modules | Where-Object { $_.Id -eq 'Ok' }
        $codes = @()
        $codes += Invoke-TKModule -Info $plante -Environnement $script:EnvTK -Root $script:RacineTK
        $codes += Invoke-TKModule -Info $ok -Environnement $script:EnvTK -Root $script:RacineTK
        $codes | Should -Be @(1, 0)
    }

    It 'refuse un module [ADMIN] sans droits administrateur (code 2) hors simulation' {
        Mock Test-TKAdmin { $false }
        $admin = $script:Modules | Where-Object { $_.Id -eq 'Admin' }
        Invoke-TKModule -Info $admin -Environnement $script:EnvTK -Root $script:RacineTK | Should -Be 2
    }

    It 'construit la commande enfant : même moteur, -NoProfile, -File et -DryRun en simulation' {
        $ok = $script:Modules | Where-Object { $_.Id -eq 'Ok' }
        $commande = Get-TKModuleCommand -Info $ok -DryRun
        # Calculé depuis $PSHOME (et non depuis le processus hôte, qui peut être l'ISE).
        $attendu = Join-Path $PSHOME 'pwsh'
        if ($PSVersionTable.PSEdition -ne 'Core') {
            $attendu = Join-Path $PSHOME 'powershell.exe'
        }
        elseif ($script:SurWindows) {
            $attendu = Join-Path $PSHOME 'pwsh.exe'
        }
        $commande.Executable | Should -Be $attendu
        $commande.Arguments | Should -Contain '-NoProfile'
        $commande.Arguments | Should -Contain '-File'
        $commande.Arguments[-1] | Should -Be '-DryRun'
    }

    It 'PowerShell 7 : pwsh.exe sous Windows, pwsh ailleurs (plateforme simulée)' -Skip:($PSVersionTable.PSEdition -ne 'Core') {
        $ok = $script:Modules | Where-Object { $_.Id -eq 'Ok' }
        Mock Test-TKIsWindows { $true }
        (Get-TKModuleCommand -Info $ok).Executable | Should -Be (Join-Path $PSHOME 'pwsh.exe')
        Mock Test-TKIsWindows { $false }
        (Get-TKModuleCommand -Info $ok).Executable | Should -Be (Join-Path $PSHOME 'pwsh')
    }

    It 'restaure les variables d''environnement après le module' {
        $avant = $env:TK_MODULE
        $ok = $script:Modules | Where-Object { $_.Id -eq 'Ok' }
        $null = Invoke-TKModule -Info $ok -Environnement $script:EnvTK -Root $script:RacineTK
        $env:TK_MODULE | Should -Be $avant
    }

    It 'menu : S active la simulation, 1 lance le module en simulation, Q quitte' {
        $script:Reponses = New-Object -TypeName System.Collections.Queue
        @('S', '1', '', 'Q') | ForEach-Object { $script:Reponses.Enqueue($_) }
        Mock Read-TKHost { $script:Reponses.Dequeue() }
        Mock Test-TKInteractive { $true }
        Mock Invoke-TKModule { 0 }
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        $code = Invoke-TKMenu -Environnement $script:EnvTK -Modules $script:Modules -Root $script:RacineTK
        $code | Should -Be 0
        Should -Invoke Invoke-TKModule -Times 1 -Exactly -ParameterFilter { $DryRun -eq $true }
    }

    It 'après un module : D affiche le détail, R ouvre le rapport, Entrée revient' {
        $checks = @(New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status Critique -Finding 'f' -Advice 'a')
        Mock Get-TKModuleResults { [pscustomobject]@{ ModuleId = 'Diag'; Title = 'Diag'; Reports = @('C:\r.html'); Checks = $checks } }
        Mock Show-TKCheckResults { }
        Mock Open-TKPath { }
        $script:Reponses = New-Object -TypeName System.Collections.Queue
        @('D', 'R', '') | ForEach-Object { $script:Reponses.Enqueue($_) }
        Mock Read-TKHost { $script:Reponses.Dequeue() }
        $diag = $script:Modules | Where-Object { $_.Id -eq 'Diag' }
        Show-TKModuleOutcome -Info $diag -Environnement $script:EnvTK -Interactive
        Should -Invoke Show-TKCheckResults -Times 1 -Exactly -ParameterFilter { $Detail }
        Should -Invoke Open-TKPath -Times 1 -Exactly -ParameterFilter { $Path -eq 'C:\r.html' }
        Should -Invoke Read-TKHost -Times 3 -Exactly
    }

    It 'après un module sans résultats de vérification : rien à proposer' {
        Mock Get-TKModuleResults { $null }
        Mock Read-TKHost { '' }
        $ok = $script:Modules | Where-Object { $_.Id -eq 'Ok' }
        Show-TKModuleOutcome -Info $ok -Environnement $script:EnvTK -Interactive
        Should -Invoke Read-TKHost -Times 0 -Exactly
    }

    It 'menu : 0 lance le bilan rapide' {
        $script:Reponses = New-Object -TypeName System.Collections.Queue
        @('0', 'Q') | ForEach-Object { $script:Reponses.Enqueue($_) }
        Mock Read-TKHost { $script:Reponses.Dequeue() }
        Mock Test-TKInteractive { $true }
        Mock Invoke-TKQuickScan { 0 }
        Mock Invoke-TKFallbackCleanup { $false }
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        Invoke-TKMenu -Environnement $script:EnvTK -Modules $script:Modules -Root $script:RacineTK | Should -Be 0
        Should -Invoke Invoke-TKQuickScan -Times 1 -Exactly
    }

    It 'bilan rapide : uniquement les diagnostics N1 en lecture seule, lancés sans rapport individuel' {
        Mock Invoke-TKModule { 0 }
        Mock Get-TKModuleResults { [pscustomobject]@{ ModuleId = 'Diag'; Title = 'Diagnostic factice'; Reports = @(); Checks = @(New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status OK -Finding 'f') } }
        Mock New-TKReport { }
        Invoke-TKQuickScan -Modules $script:Modules -Environnement $script:EnvTK -Root $script:RacineTK | Should -Be 0
        Should -Invoke Invoke-TKModule -Times 1 -Exactly -ParameterFilter { $Info.Id -eq 'Diag' -and $QuickScan }
        Should -Invoke New-TKReport -Times 1 -Exactly -ParameterFilter { $Title -eq 'Bilan rapide' }
    }

    It 'bilan rapide : ajoute le module QuickScan: Server seulement sur un Windows Server' {
        $srv = [pscustomobject]@{ Id = 'Srv'; Name = 'Serveur'; Category = 'Diagnostic'; Level = 'N2'; Platform = 'Windows'; RequiresAdmin = $false; ModifiesSystem = $false; QuickScan = 'Server' }
        $liste = @($script:Modules) + $srv
        Mock Invoke-TKModule { 0 }
        Mock Get-TKModuleResults { [pscustomobject]@{ ModuleId = 'Diag'; Title = 'Diagnostic factice'; Reports = @(); Checks = @(New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status OK -Finding 'f') } }
        Mock New-TKReport { }
        Mock Get-TKLauncherHost { [pscustomobject]@{ IsServer = $false } }
        $null = Invoke-TKQuickScan -Modules $liste -Environnement $script:EnvTK -Root $script:RacineTK
        Should -Invoke Invoke-TKModule -Times 0 -Exactly -ParameterFilter { $Info.Id -eq 'Srv' }
        Mock Get-TKLauncherHost { [pscustomobject]@{ IsServer = $true } }
        $null = Invoke-TKQuickScan -Modules $liste -Environnement $script:EnvTK -Root $script:RacineTK
        Should -Invoke Invoke-TKModule -Times 1 -Exactly -ParameterFilter { $Info.Id -eq 'Srv' }
    }

    It 'menu : Q propose le nettoyage du repli en fin de session' {
        Mock Read-TKHost { 'Q' }
        Mock Test-TKInteractive { $true }
        Mock Invoke-TKFallbackCleanup { $false }
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        Invoke-TKMenu -Environnement $script:EnvTK -Modules $script:Modules -Root $script:RacineTK | Should -Be 0
        Should -Invoke Invoke-TKFallbackCleanup -Times 1 -Exactly
    }
}

Describe 'C Corriger : diagnostic, correction, revérification' {
    BeforeAll {
        . $script:Launch
        $script:RacineTK = Join-Path $TestDrive 'Racine correction'
        Initialize-RacineTest -Chemin $script:RacineTK
        $script:EnvTK = Initialize-TKEnvironment -Root $script:RacineTK
        $script:Journal = Join-Path $script:EnvTK.LogDir ('intervention-' + $script:EnvTK.SessionId + '.jsonl')
        $script:ModDiag = [pscustomobject]@{ Id = 'Get-TKTest'; Name = 'Diagnostic test'; Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $false }
        $script:ModCorr = [pscustomobject]@{ Id = 'Clear-TKTest'; Name = 'Correction test'; Category = 'Correction'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $true }
        $script:ModsC = @($script:ModDiag, $script:ModCorr)
        function Get-PointTest {
            param([string] $Statut = 'Critique', [string] $Correction = 'Clear-TKTest', [string] $Constat = 'Disque plein.')
            $c = New-TKCheck -Id 'test-disque' -Category 'Stockage' -Name 'Disque' -Status $Statut -Finding $Constat -Remediation $Correction
            $c.Module = 'Diagnostic test'
            return $c
        }
        function Initialize-Reponse {
            param([string[]] $Valeurs)
            $script:Reponses = New-Object -TypeName System.Collections.Queue
            $Valeurs | ForEach-Object { $script:Reponses.Enqueue($_) }
        }
    }

    BeforeEach {
        Mock Write-TKMenuLine { }
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock Show-TKCheckResults { }
        Mock Read-TKHost { $script:Reponses.Dequeue() }
        Mock Confirm-TKAction { $true }
        Mock Test-TKAdmin { $true }
        $script:Appels = New-Object -TypeName System.Collections.Generic.List[string]
        $script:CodeSimulation = 0
        $script:CodeReel = 0
        Mock Invoke-TKModule {
            $mode = 'reel'
            if ($DryRun) { $mode = 'simulation' }
            if ($OnlyCheck) { $mode = 'verification:' + $OnlyCheck }
            $script:Appels.Add($Info.Id + ':' + $mode)
            if ($OnlyCheck) { return 0 }
            if ($DryRun) { return $script:CodeSimulation }
            return $script:CodeReel
        }
        Mock Get-TKModuleResults { [pscustomobject]@{ ModuleId = 'x'; Title = 'x'; Reports = @(); Checks = @(Get-PointTest -Statut OK -Constat 'Place suffisante.') } }
    }

    It 'simulation d''abord, puis application, puis revérification du seul point concerné' {
        Initialize-Reponse -Valeurs @('1')
        $point = Get-PointTest
        $r = @(Invoke-TKCorrection -Checks @($point) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK)
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation Clear-TKTest:reel Get-TKTest:verification:test-disque'
        $r.Count | Should -Be 1
        $r[0].Status | Should -Be 'OK'
        $r[0].Finding | Should -Be 'Place suffisante.'
    }

    It 'inscrit l''état avant et l''état après dans le journal d''intervention' {
        if (Test-Path -LiteralPath $script:Journal) { Remove-Item -LiteralPath $script:Journal }
        Initialize-Reponse -Valeurs @('1')
        $null = Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK
        $entrees = @([System.IO.File]::ReadAllLines($script:Journal) | ForEach-Object { $_ | ConvertFrom-Json })
        $avant = @($entrees | Where-Object { $_.action -match '^État avant correction' })
        $apres = @($entrees | Where-Object { $_.action -match '^État après correction' })
        $avant.Count | Should -Be 1
        $avant[0].resultat | Should -Match 'Critique - Disque plein'
        $apres.Count | Should -Be 1
        $apres[0].resultat | Should -Match 'OK - Place suffisante'
        $avant[0].type | Should -Be 'Consultation'
    }

    It 'simulation en échec ou prérequis manquant (code <Code>) : rien n''est appliqué' -ForEach @(@{ Code = 1 }, @{ Code = 2 }) {
        $script:CodeSimulation = $Code
        Initialize-Reponse -Valeurs @('1')
        $r = @(Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK)
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation'
        $r[0].Status | Should -Be 'Critique'
    }

    It 'simulation active dans le launcher : la correction n''est jamais appliquée' {
        Initialize-Reponse -Valeurs @('1')
        $null = Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK -DryRun
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation'
    }

    It 'correction [ADMIN] sans les droits : simulation seulement, avec un message clair' {
        Mock Test-TKAdmin { $false }
        $admin = $script:ModCorr.PSObject.Copy()
        $admin.RequiresAdmin = $true
        Initialize-Reponse -Valeurs @('1')
        $null = Invoke-TKCorrection -Checks @(Get-PointTest) -Modules @($script:ModDiag, $admin) -Environnement $script:EnvTK -Root $script:RacineTK
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation'
        Should -Invoke Write-TKMenuLine -ParameterFilter { $Text -match 'administrateur' }
    }

    It 'correction annulée par le technicien (code 2) : pas de revérification' {
        $script:CodeReel = 2
        Initialize-Reponse -Valeurs @('1')
        $null = Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation Clear-TKTest:reel'
    }

    It 'revérification refusée : l''état affiché reste celui d''avant' {
        Mock Confirm-TKAction { $false }
        Initialize-Reponse -Valeurs @('1')
        $r = @(Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK)
        ($script:Appels -join ' ') | Should -Be 'Clear-TKTest:simulation Clear-TKTest:reel'
        $r[0].Status | Should -Be 'Critique'
    }

    It 'choix <Choix> : rien n''est lancé' -ForEach @(@{ Choix = '' }, @{ Choix = '0' }, @{ Choix = '9' }, @{ Choix = 'abc' }, @{ Choix = '99999999999999' }) {
        Initialize-Reponse -Valeurs @($Choix)
        $null = Invoke-TKCorrection -Checks @(Get-PointTest) -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK
        $script:Appels.Count | Should -Be 0
    }

    It 'le récapitulatif ne propose C que s''il existe une correction' {
        Mock Invoke-TKCorrection { $Checks }
        Initialize-Reponse -Valeurs @('C', '')
        Show-TKResultsMenu -Results ([pscustomobject]@{ Checks = @(Get-PointTest); Reports = @() }) -Interactive -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK
        Should -Invoke Invoke-TKCorrection -Times 1 -Exactly
        Should -Invoke Read-TKHost -ParameterFilter { $Prompt -match 'Corriger \(C\)' }
        Initialize-Reponse -Valeurs @('C', '')
        Show-TKResultsMenu -Results ([pscustomobject]@{ Checks = @(Get-PointTest -Correction ''); Reports = @() }) -Interactive -Modules $script:ModsC -Environnement $script:EnvTK -Root $script:RacineTK
        Should -Invoke Invoke-TKCorrection -Times 1 -Exactly
    }
}

Describe 'Correction lancée seule : revérification des points qu''elle traite' {
    BeforeAll {
        . $script:Launch
        $script:RacineS = Join-Path $TestDrive 'Racine seule'
        Initialize-RacineTest -Chemin $script:RacineS
        $script:EnvS = Initialize-TKEnvironment -Root $script:RacineS
        $null = New-Item -ItemType Directory -Path (Join-Path $script:RacineS 'core') -Force
        $t = "`t"
        [System.IO.File]::WriteAllLines((Join-Path (Join-Path $script:RacineS 'core') 'liens-corrections.tsv'), [string[]] @(
                ('Clear-TKTest', 'Get-TKTest', 'test-un', 'Point un' -join $t),
                ('Clear-TKTest', 'Get-TKTest', 'test-deux', 'Point deux' -join $t),
                ('Clear-TKTest', 'Get-TKAbsent', 'absent-un', 'Module absent ici' -join $t)))
        $script:DiagS = [pscustomobject]@{ Id = 'Get-TKTest'; Name = 'Diagnostic test'; Category = 'Diagnostic'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $false }
        $script:CorrS = [pscustomobject]@{ Id = 'Clear-TKTest'; Name = 'Correction test'; Category = 'Correction'; Level = 'N1'; RequiresAdmin = $false; ModifiesSystem = $true }
        $script:ModsS = @($script:DiagS, $script:CorrS)
        $script:JournalS = Join-Path $script:EnvS.LogDir ('intervention-' + $script:EnvS.SessionId + '.jsonl')
    }

    BeforeEach {
        Mock Write-TKMenuLine { $script:Lignes.Add($Text) }
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock Confirm-TKAction { $true }
        $script:Lignes = New-Object -TypeName System.Collections.Generic.List[string]
        $script:Appels = New-Object -TypeName System.Collections.Generic.List[string]
        Mock Invoke-TKModule { $script:Appels.Add($Info.Id + ':' + $OnlyCheck); return 0 }
        Mock Get-TKModuleResults {
            [pscustomobject]@{ ModuleId = $ModuleId; Title = 'x'; Reports = @(); Checks = @(
                    (New-TKCheck -Id 'test-un' -Category 'c' -Name 'Point un' -Status OK -Finding 'Réglé.'),
                    (New-TKCheck -Id 'test-deux' -Category 'c' -Name 'Point deux' -Status Attention -Finding 'Encore à surveiller.')) }
        }
    }

    It 'propose de refaire les vérifications liées, sur les seuls diagnostics présents, et journalise l''état après' {
        if (Test-Path -LiteralPath $script:JournalS) { Remove-Item -LiteralPath $script:JournalS }
        Invoke-TKReverification -Correction $script:CorrS -Modules $script:ModsS -Environnement $script:EnvS -Root $script:RacineS
        Should -Invoke Confirm-TKAction -Times 1 -Exactly -ParameterFilter { $Message -match 'Point un' -and $Message -match 'Point deux' }
        ($script:Appels -join ' ') | Should -Be 'Get-TKTest:test-un,test-deux'
        Should -Invoke Get-TKModuleResults -ParameterFilter { $ModuleId -eq 'Get-TKTest-verification' }
        ($script:Lignes -join "`n") | Should -Match 'Après : .*Réglé\.'
        ($script:Lignes -join "`n") | Should -Match 'Après : .*Encore à surveiller\.'
        $entrees = @([System.IO.File]::ReadAllLines($script:JournalS) | ForEach-Object { $_ | ConvertFrom-Json })
        @($entrees | Where-Object { $_.action -eq 'État après correction : Point un' -and $_.type -eq 'Consultation' }).Count | Should -Be 1
        @($entrees | Where-Object { $_.action -eq 'État après correction : Point deux' }).Count | Should -Be 1
    }

    It 'revérification refusée : aucun diagnostic relancé' {
        Mock Confirm-TKAction { $false }
        Invoke-TKReverification -Correction $script:CorrS -Modules $script:ModsS -Environnement $script:EnvS -Root $script:RacineS
        $script:Appels.Count | Should -Be 0
    }

    It 'correction sans vérification liée sur cette machine : rien n''est proposé' {
        $autre = $script:CorrS.PSObject.Copy()
        $autre.Id = 'Repair-TKSansLien'
        Invoke-TKReverification -Correction $autre -Modules $script:ModsS -Environnement $script:EnvS -Root $script:RacineS
        Should -Invoke Confirm-TKAction -Times 0 -Exactly
    }

    It '-Module : proposée après une correction appliquée (code <Code>), jamais en simulation ni pour un diagnostic' -ForEach @(@{ Code = 0 }, @{ Code = 1 }) {
        Mock Invoke-TKReverification { }
        Mock Get-TKModules { $script:ModsS }
        Mock Show-TKModuleOutcome { }
        $script:CodeModule = $Code
        Mock Invoke-TKModule { $script:CodeModule }
        Invoke-TKLauncher -Module 'Clear-TKTest' -Root $script:RacineS | Should -Be $Code
        Should -Invoke Invoke-TKReverification -Times 1 -Exactly
        Invoke-TKLauncher -Module 'Clear-TKTest' -Root $script:RacineS -DryRun | Out-Null
        Invoke-TKLauncher -Module 'Get-TKTest' -Root $script:RacineS | Out-Null
        Should -Invoke Invoke-TKReverification -Times 1 -Exactly
    }

    It '-Module : correction non appliquée (code 2) : pas de revérification' {
        Mock Invoke-TKReverification { }
        Mock Get-TKModules { $script:ModsS }
        Mock Show-TKModuleOutcome { }
        Mock Invoke-TKModule { 2 }
        Invoke-TKLauncher -Module 'Clear-TKTest' -Root $script:RacineS | Should -Be 2
        Should -Invoke Invoke-TKReverification -Times 0 -Exactly
    }
}

Describe 'Revérification réelle d''un module factice' {
    It 'Invoke-TKModule -OnlyCheck : un seul point, résultats du diagnostic d''origine conservés' {
        . $script:Launch
        $racineR = Join-Path $TestDrive 'Racine reverif'
        Initialize-RacineTest -Chemin $racineR
        $envR = Initialize-TKEnvironment -Root $racineR
        $diag = @(Get-TKModules -Root $racineR -Platform Linux | Where-Object { $_.Id -eq 'Diag' })[0]
        Invoke-TKModule -Info $diag -Environnement $envR -Root $racineR | Should -Be 0
        Invoke-TKModule -Info $diag -Environnement $envR -Root $racineR -OnlyCheck 'd2' | Should -Be 0
        @((Get-TKModuleResults -ModuleId 'Diag' -SessionId $envR.SessionId -LogDir $envR.LogDir).Checks).Count | Should -Be 2
        $r = @((Get-TKModuleResults -ModuleId 'Diag-verification' -SessionId $envR.SessionId -LogDir $envR.LogDir).Checks)
        $r.Count | Should -Be 1
        $r[0].Id | Should -Be 'd2'
    }
}

Describe 'Launch.cmd' {
    It 'est en CRLF et en ASCII' {
        $octets = [System.IO.File]::ReadAllBytes((Join-Path $script:Racine 'Launch.cmd'))
        @($octets | Where-Object { $_ -gt 127 }).Count | Should -Be 0
        $texte = [System.Text.Encoding]::ASCII.GetString($octets)
        ($texte -replace "`r`n", '').Contains("`n") | Should -BeFalse
    }

    It 'fonctionne depuis un dossier avec espaces, accents et parenthèses (Windows)' -Skip:(-not $script:SurWindows) {
        $cle = Join-Path $TestDrive 'Clé USB (E) TechKnife'
        Initialize-RacineTest -Chemin $cle
        Copy-Item -Path (Join-Path $script:Racine 'Launch.cmd'), (Join-Path $script:Racine 'Launch.ps1') -Destination $cle
        Copy-Item -Path (Join-Path $script:Racine 'core'), (Join-Path $script:Racine 'config') -Destination $cle -Recurse
        $info = New-Object -TypeName System.Diagnostics.ProcessStartInfo
        $info.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
        $info.Arguments = '/d /c ""' + (Join-Path $cle 'Launch.cmd') + '" -List"'
        $info.UseShellExecute = $false
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $processus = [System.Diagnostics.Process]::Start($info)
        $sortie = $processus.StandardOutput.ReadToEnd()
        $null = $processus.StandardError.ReadToEnd()
        $processus.WaitForExit()
        $processus.ExitCode | Should -Be 0
        $sortie | Should -Match 'Module OK'
    }
}
