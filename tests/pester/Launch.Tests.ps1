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
            '    { New-TKCheck -Id ''d1'' -Category ''Test'' -Name ''Un'' -Status OK -Finding ''Point correct.'' },',
            '    { New-TKCheck -Id ''d2'' -Category ''Test'' -Name ''Deux'' -Status Critique -Finding ''Point critique.'' -Explanation ''Grave.'' -Advice ''Agir.'' }',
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
