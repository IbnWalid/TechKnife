# Tests du launcher Windows (Launch.ps1 et Launch.cmd) sur des modules de test.

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

BeforeAll {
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
