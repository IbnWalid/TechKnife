# Tests du moteur commun des corrections (core/TechKnife.Remediation.ps1) : contrat,
# chemins sûrs, suppression limitée, commandes externes. Rien n'est modifié hors de TestDrive.

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Invoke-TKRemediation : contrat des corrections' {
    BeforeAll {
        function Get-Journal {
            $f = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'logs') -Filter 'intervention-*.jsonl')
            @($f | ForEach-Object { [System.IO.File]::ReadAllLines($_.FullName) } | ForEach-Object { $_ | ConvertFrom-Json })
        }
    }

    BeforeEach {
        $script:RacineTK = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Trace = New-Object -TypeName System.Collections.Generic.List[string]
        $script:Textes = New-Object -TypeName System.Collections.Generic.List[string]
        $script:Mesure = 10
        Mock -ModuleName TechKnife.Core Test-TKAdmin { $true }
        Mock -ModuleName TechKnife.Core Test-TKRemoteSession { $false }
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $true }
        Mock -ModuleName TechKnife.Core Write-TKCheckText { $script:Textes.Add($Text) }
        Mock -ModuleName TechKnife.Core Write-TKConsole { $script:Textes.Add($Message) }
        $script:Plan = @{
            Title    = 'Correction de test'
            Rollback = 'Relancer le service.'
            NextStep = 'Redémarrer la machine.'
            Steps    = @(
                @{ Description = 'Arrêter'; Cible = 'Service'; Impact = 'Coupure de 30 s.'; Script = { $script:Trace.Add('arreter') } },
                @{ Description = 'Purger'; Cible = 'Dossier'; Script = { param($n) $script:Trace.Add('purger' + $n); [pscustomobject]@{ Resume = '3 fichiers supprimés' } }; Arguments = @(7) })
            Measure  = { $script:Mesure -= 5; [ordered]@{ 'Espace' = $script:Mesure } }
            Compare  = { param($Avant, $Apres) "Gain : $($Avant['Espace'] - $Apres['Espace'])" }
        }
    }

    It 'affiche le plan, exécute les étapes dans l''ordre, mesure avant et après, renvoie 0' {
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None | Should -Be 0
        ($script:Trace -join ' ') | Should -Be 'arreter purger7'
        $t = $script:Textes -join "`n"
        $t | Should -Match '1\. Arrêter'
        $t | Should -Match 'Coupure de 30 s\.'
        $t | Should -Match 'Relancer le service\.'
        $t | Should -Match 'Gain : 5'
        $t | Should -Match 'Redémarrer la machine\.'
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 1 -Exactly -ParameterFilter { -not $Force }
        $j = Get-Journal
        @($j | Where-Object { $_.type -eq 'Modification' }).Count | Should -Be 2
        @($j | Where-Object { $_.resultat -match '3 fichiers supprimés' }).Count | Should -Be 1
        @($j | Where-Object { $_.type -eq 'Consultation' -and $_.action -match '^Mesure' }).Count | Should -Be 2
    }

    It 'simulation : rien n''est exécuté, pas de question, journal « Simulation » seulement' {
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -DryRun | Should -Be 0
        $script:Trace.Count | Should -Be 0
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 0 -Exactly
        $j = Get-Journal
        @($j | Where-Object { $_.type -eq 'Simulation' }).Count | Should -Be 2
        @($j | Where-Object { $_.type -eq 'Modification' }).Count | Should -Be 0
    }

    It 'refus du technicien : code 2, rien n''est exécuté' {
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $false }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None | Should -Be 2
        $script:Trace.Count | Should -Be 0
    }

    It 'prérequis manquant : code 2 même en simulation, avec la raison' -ForEach @(@{ Simulation = $false }, @{ Simulation = $true }) {
        $script:Plan.Prerequisite = { 'Le service Spooler est absent.' }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -DryRun:$Simulation | Should -Be 2
        $script:Trace.Count | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'Spooler est absent'
    }

    It 'prérequis qui échoue : code 1, rien n''est exécuté' {
        $script:Plan.Prerequisite = { throw 'lecture impossible' }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None | Should -Be 1
        $script:Trace.Count | Should -Be 0
    }

    It 'droits administrateur manquants : code 2 ; en simulation, un simple avertissement' {
        Mock -ModuleName TechKnife.Core Test-TKAdmin { $false }
        $script:Plan.RequireAdmin = $true
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 2
        $script:Trace.Count | Should -Be 0
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -DryRun | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'administrateur'
    }

    It 'session à distance : refus sans -Force avec un avertissement explicite ; accepté avec -Force' {
        Mock -ModuleName TechKnife.Core Test-TKRemoteSession { $true }
        $script:Plan.RemoteRisk = $true
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None | Should -Be 2
        $script:Trace.Count | Should -Be 0
        ($script:Textes -join "`n") | Should -Match 'vous allez perdre la main sur la machine'
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -DryRun | Should -Be 0
        $script:Trace.Count | Should -Be 0
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 0
        $script:Trace.Count | Should -Be 2
    }

    It 'étape en échec : les suivantes sont sautées, sauf les étapes « Always » ; code 1' {
        $script:Plan.Steps = @(
            @{ Description = 'Un'; Script = { $script:Trace.Add('un'); throw 'panne' } },
            @{ Description = 'Deux'; Script = { $script:Trace.Add('deux') } },
            @{ Description = 'Relancer'; Always = $true; Script = { $script:Trace.Add('relancer') } })
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 1
        ($script:Trace -join ' ') | Should -Be 'un relancer'
    }

    It 'étape réussie en partie : la suite s''exécute, code 0, réussite partielle annoncée et rapport « À surveiller »' {
        $script:Plan.Steps = @(
            @{ Description = 'Un'; Script = { [pscustomobject]@{ Resume = 'fait en partie'; Partiel = 'un élément refusé' } } },
            @{ Description = 'Deux'; Script = { $script:Trace.Add('deux') } })
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report Txt -Force | Should -Be 0
        ($script:Trace -join ' ') | Should -Be 'deux'
        ($script:Textes -join "`n") | Should -Match 'réussite partielle'
        $rapport = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter '*.txt')[0]
        $texte = [System.IO.File]::ReadAllText($rapport.FullName)
        $texte | Should -Match 'Réussite partielle : fait en partie - non fait : un élément refusé'
        $texte | Should -Match 'appliquée en partie'
    }

    It 'étape en échec avec OnError Continue : la suite s''exécute, code 1' {
        $script:Plan.Steps = @(
            @{ Description = 'Un'; OnError = 'Continue'; Script = { throw 'panne' } },
            @{ Description = 'Deux'; Script = { $script:Trace.Add('deux') } })
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 1
        ($script:Trace -join ' ') | Should -Be 'deux'
    }

    It 'confirmation séparée : posée à part ; refusée, l''étape est ignorée sans erreur' {
        Mock -ModuleName TechKnife.Core Confirm-TKAction { $Message -notmatch 'corbeille' }
        $script:Plan.Steps += @{ Description = 'Corbeille'; Id = 'Corbeille'; SeparateConfirm = 'Vider la corbeille ?'; Script = { $script:Trace.Add('corbeille') } }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None | Should -Be 0
        ($script:Trace -join ' ') | Should -Be 'arreter purger7'
        Should -Invoke -ModuleName TechKnife.Core Confirm-TKAction -Times 2 -Exactly -ParameterFilter { -not $Force }
    }

    It 'confirmation séparée : -Force seul ne suffit pas, il faut accepter l''étape nommément' {
        $script:Plan.Steps = @(@{ Description = 'Corbeille'; Id = 'Corbeille'; SeparateConfirm = 'Vider la corbeille ?'; Script = { $script:Trace.Add('corbeille') } })
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 0
        $script:Trace.Count | Should -Be 0
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force -Accept 'Corbeille' | Should -Be 0
        $script:Trace.Count | Should -Be 1
    }

    It 'Skip : l''étape inutile est ignorée avec sa raison' {
        $script:Plan.Steps[0].Skip = { 'Service déjà arrêté.' }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 0
        ($script:Trace -join ' ') | Should -Be 'purger7'
        ($script:Textes -join "`n") | Should -Match 'Service déjà arrêté'
    }

    It 'Skip : évalué aussi en simulation, pour ne pas annoncer une étape qui serait ignorée' {
        $script:Plan.Steps[0].Skip = { 'Service déjà arrêté.' }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -DryRun | Should -Be 0
        @(Get-Journal | Where-Object { $_.type -eq 'Simulation' }).Count | Should -Be 1
    }

    It 'aperçu : affiché dans le plan ; un aperçu ou une mesure en échec ne bloque rien' {
        $script:Plan.Steps[0].Preview = { '312 fichiers concernés' }
        $script:Plan.Steps[1].Preview = { throw 'illisible' }
        $script:Plan.Measure = { throw 'mesure impossible' }
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report None -Force | Should -Be 0
        ($script:Textes -join "`n") | Should -Match '312 fichiers concernés'
        $script:Trace.Count | Should -Be 2
    }

    It 'rapport : étapes, avant/après et retour en arrière' {
        Invoke-TKRemediation -Plan $script:Plan -Root $script:RacineTK -Report Txt -Force | Should -Be 0
        $f = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter '*.txt')
        $f.Count | Should -Be 1
        $txt = [System.IO.File]::ReadAllText($f[0].FullName)
        $txt | Should -Match 'Arrêter'
        $txt | Should -Match 'Gain : 5'
        $txt | Should -Match 'Relancer le service'
    }
}

Describe 'Test-TKSafePath' {
    BeforeAll {
        $script:Base = Join-Path $TestDrive 'base'
        $script:Autre = Join-Path $TestDrive 'base-autre'
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Base 'sous') -Force
        $null = New-Item -ItemType Directory -Path $script:Autre -Force
        # Jonction sous Windows (aucun droit requis), lien symbolique ailleurs.
        $type = 'SymbolicLink'
        if ($script:SurWindows) { $type = 'Junction' }
        $null = New-Item -ItemType $type -Path (Join-Path $script:Base 'lien') -Target $script:Autre
    }

    It 'accepte le dossier autorisé et ce qu''il contient' {
        Test-TKSafePath -Path $script:Base -AllowedRoot $script:Base | Should -BeTrue
        Test-TKSafePath -Path (Join-Path $script:Base 'sous') -AllowedRoot $script:Base | Should -BeTrue
    }

    It 'refuse un chemin vide, relatif ou une racine de disque' {
        Test-TKSafePath -Path '' -AllowedRoot $script:Base | Should -BeFalse
        Test-TKSafePath -Path '   ' -AllowedRoot $script:Base | Should -BeFalse
        Test-TKSafePath -Path 'sous' -AllowedRoot $script:Base | Should -BeFalse
        $racineDisque = [System.IO.Path]::GetPathRoot($script:Base)
        Test-TKSafePath -Path $racineDisque -AllowedRoot $racineDisque | Should -BeFalse
        Test-TKSafePath -Path $script:Base -AllowedRoot $racineDisque | Should -BeFalse
        Test-TKSafePath -Path $script:Base -AllowedRoot '' | Should -BeFalse
    }

    It 'refuse un chemin hors du dossier autorisé, y compris par « .. » ou nom voisin' {
        Test-TKSafePath -Path $script:Autre -AllowedRoot $script:Base | Should -BeFalse
        Test-TKSafePath -Path (Join-Path (Join-Path $script:Base '..') 'base-autre') -AllowedRoot $script:Base | Should -BeFalse
    }

    It 'refuse un lien ou une jonction, et tout ce qui passe au travers' {
        Test-TKSafePath -Path (Join-Path $script:Base 'lien') -AllowedRoot $script:Base | Should -BeFalse
        Test-TKSafePath -Path (Join-Path (Join-Path $script:Base 'lien') 'x.txt') -AllowedRoot $script:Base | Should -BeFalse
        Test-TKSafePath -Path (Join-Path $script:Base 'lien') -AllowedRoot (Join-Path $script:Base 'lien') | Should -BeFalse
    }
}

Describe 'Anciens fichiers : Get-TKOldFile et Remove-TKOldFile' {
    BeforeEach {
        $script:Temp = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Dehors = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:Dehors
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Temp 'vieux dossier') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Temp 'TechKnife') -Force
        $ecrire = {
            param($Chemin, $Jours)
            [System.IO.File]::WriteAllText($Chemin, ('x' * 1000))
            $date = (Get-Date).AddDays(-$Jours)
            [System.IO.File]::SetCreationTime($Chemin, $date)
            [System.IO.File]::SetLastWriteTime($Chemin, $date)
        }
        & $ecrire (Join-Path $script:Temp 'vieux.tmp') 30
        & $ecrire (Join-Path (Join-Path $script:Temp 'vieux dossier') 'vieux2.tmp') 30
        & $ecrire (Join-Path $script:Temp 'recent.tmp') 1
        & $ecrire (Join-Path (Join-Path $script:Temp 'TechKnife') 'journal.txt') 30
        & $ecrire (Join-Path $script:Dehors 'precieux.txt') 300
        $type = 'SymbolicLink'
        if ($script:SurWindows) { $type = 'Junction' }
        $null = New-Item -ItemType $type -Path (Join-Path $script:Temp 'lien') -Target $script:Dehors
    }

    It 'ne retient que les fichiers assez anciens, sans suivre les liens ni les exclusions' {
        $r = Get-TKOldFile -Path $script:Temp -Days 7 -Exclude (Join-Path $script:Temp 'TechKnife')
        (@($r.Files | ForEach-Object { $_.Name } | Sort-Object) -join ',') | Should -Be 'vieux.tmp,vieux2.tmp'
        $r.Bytes | Should -Be 2000
    }

    It 'supprime ces fichiers et rien d''autre ; la cible d''un lien est intacte' {
        $r = Remove-TKOldFile -Path $script:Temp -AllowedRoot $script:Temp -Days 7 -Exclude (Join-Path $script:Temp 'TechKnife') -Confirm:$false
        $r.Deleted | Should -Be 2
        $r.Bytes | Should -Be 2000
        $r.Resume | Should -Match '2 fichier'
        Test-Path -LiteralPath (Join-Path $script:Temp 'vieux.tmp') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:Temp 'recent.tmp') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path (Join-Path $script:Temp 'TechKnife') 'journal.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:Dehors 'precieux.txt') | Should -BeTrue
        Test-Path -LiteralPath $script:Temp | Should -BeTrue
    }

    It 'un fichier téléchargé hier mais daté de l''an dernier est conservé (date de création)' -Skip:(-not $script:SurWindows) {
        $f = Join-Path $script:Temp 'setup.exe'
        [System.IO.File]::WriteAllText($f, 'x')
        [System.IO.File]::SetLastWriteTime($f, (Get-Date).AddDays(-400))
        @((Get-TKOldFile -Path $script:Temp -Days 7).Files | Where-Object { $_.Name -eq 'setup.exe' }).Count | Should -Be 0
    }

    It 'fichier verrouillé : ignoré et compté, sans erreur (Windows)' -Skip:(-not $script:SurWindows) {
        $flux = [System.IO.File]::Open((Join-Path $script:Temp 'vieux.tmp'), 'Open', 'ReadWrite', 'None')
        try {
            # 2>&1 : ce qui s'afficherait en rouge (-ErrorVariable compte aussi les exceptions gérées).
            $sortie = @(Remove-TKOldFile -Path $script:Temp -AllowedRoot $script:Temp -Days 7 -Confirm:$false 2>&1)
            @($sortie | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 0
            $r = $sortie[0]
            $r.Skipped | Should -Be 1
            $r.Resume | Should -Match '1 ignoré'
        }
        finally { $flux.Dispose() }
    }

    It 'refuse un dossier hors du chemin autorisé : erreur, rien n''est supprimé' {
        { Remove-TKOldFile -Path $script:Dehors -AllowedRoot $script:Temp -Days 0 -Confirm:$false } | Should -Throw '*refusé*'
        { Remove-TKOldFile -Path (Join-Path $script:Temp 'lien') -AllowedRoot $script:Temp -Days 0 -Confirm:$false } | Should -Throw '*refusé*'
        Test-Path -LiteralPath (Join-Path $script:Dehors 'precieux.txt') | Should -BeTrue
    }

    It 'dossier absent : rien à faire' {
        (Get-TKOldFile -Path (Join-Path $TestDrive 'absent') -Days 7).Files.Count | Should -Be 0
    }
}

Describe 'Invoke-TKNativeCommand' {
    It 'renvoie le code et les lignes ; les arguments sont passés tels quels' {
        $moteur = (Get-Process -Id $PID).Path
        $vues = New-Object -TypeName System.Collections.Generic.List[string]
        $r = Invoke-TKNativeCommand -FilePath $moteur -ArgumentList @('-NoProfile', '-Command', 'Write-Output ligne1; Write-Output ligne2; exit 3') -OnLine { param($l) $vues.Add($l) }
        $r.ExitCode | Should -Be 3
        ($r.Lines -join ',') | Should -Be 'ligne1,ligne2'
        ($vues -join ',') | Should -Be 'ligne1,ligne2'
    }
    It 'répond à une question du programme avec -InputText' {
        $moteur = (Get-Process -Id $PID).Path
        $r = Invoke-TKNativeCommand -FilePath $moteur -ArgumentList @('-NoProfile', '-Command', '[Console]::In.ReadLine()') -InputText 'N'
        $r.Lines[0] | Should -Be 'N'
    }

    It 'programme introuvable : erreur claire' {
        { Invoke-TKNativeCommand -FilePath 'tk-programme-absent' } | Should -Throw '*tk-programme-absent*'
    }
}

Describe 'Format-TKSize' {
    It '<Octets> → <Attendu>' -ForEach @(
        @{ Octets = 4509715661; Attendu = '4,2 Go' }, @{ Octets = 5242880; Attendu = '5 Mo' },
        @{ Octets = 0; Attendu = '0 Ko' }, @{ Octets = 2048; Attendu = '2 Ko' }) {
        Format-TKSize -Bytes $Octets | Should -Be $Attendu
    }
}

Describe 'Test-TKRemoteSession' {
    BeforeEach { $script:Avant = $env:SESSIONNAME; $script:Ssh = $env:SSH_CONNECTION }
    AfterEach { $env:SESSIONNAME = $script:Avant; $env:SSH_CONNECTION = $script:Ssh }
    It 'SESSIONNAME « <Nom> » → <Attendu>' -ForEach @(
        @{ Nom = 'RDP-Tcp#3'; Attendu = $true }, @{ Nom = 'rdp-tcp#12'; Attendu = $true }, @{ Nom = 'Console'; Attendu = $false }) {
        Mock -ModuleName TechKnife.Core Get-TKTerminalServerSession { $false }
        $env:SSH_CONNECTION = $null
        $env:SESSIONNAME = $Nom
        Test-TKRemoteSession | Should -Be $Attendu
    }
    It 'session distante vue par Windows ou par SSH' {
        $env:SESSIONNAME = 'Console'
        $env:SSH_CONNECTION = $null
        Mock -ModuleName TechKnife.Core Get-TKTerminalServerSession { $true }
        Test-TKRemoteSession | Should -BeTrue
        Mock -ModuleName TechKnife.Core Get-TKTerminalServerSession { $false }
        $env:SSH_CONNECTION = '192.0.2.10 50000 192.0.2.20 22'
        Test-TKRemoteSession | Should -BeTrue
    }
}
