# Tests du socle TechKnife : détection de l'environnement (core/TechKnife.Core.psm1).

BeforeDiscovery {
    # Évalué à la découverte, car -Skip est lu avant les blocs BeforeAll :
    # chmod n'a d'effet ni sous Windows ni pour root.
    $script:SurWindowsDecouverte = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $script:SansChmod = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) -or
        ([System.Environment]::UserName -eq 'root')
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:CheminCore = Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1'
    Import-Module -Name $script:CheminCore -Force
    # Référence indépendante de la fonction testée : plateforme vue par .NET.
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Get-TKVersion' {
    BeforeAll {
        $script:FichierVersion = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'VERSION'
    }

    It 'lit la version dans le fichier VERSION (source unique)' {
        $attendu = ([System.IO.File]::ReadAllText($script:FichierVersion)).Trim()
        $attendu | Should -Match '^\d+\.\d+\.\d+$'
        Get-TKVersion | Should -Be $attendu
    }

    It 'renvoie « inconnue » si le fichier VERSION manque ou est invalide' {
        $racine = Join-Path $TestDrive 'sans-version'
        $null = New-Item -ItemType Directory -Path $racine -Force
        InModuleScope TechKnife.Core -Parameters @{ Racine = $racine } {
            param($Racine)
            Read-TKVersionFile -Root $Racine | Should -Be 'inconnue'
            Set-Content -LiteralPath (Join-Path $Racine 'VERSION') -Value 'pas une version'
            Read-TKVersionFile -Root $Racine | Should -Be 'inconnue'
            Set-Content -LiteralPath (Join-Path $Racine 'VERSION') -Value " 2.3.4 `r`n"
            Read-TKVersionFile -Root $Racine | Should -Be '2.3.4'
        }
    }
}

Describe 'Test-TKIsWindows' {
    It 'renvoie un booléen' {
        Test-TKIsWindows | Should -BeOfType [bool]
    }

    It 'renvoie $true sous Windows (5.1 Desktop ou 7) et $false ailleurs' {
        Test-TKIsWindows | Should -Be $script:SurWindows
    }
}

Describe 'Test-TKAdmin' {
    It 'renvoie un booléen sans erreur' {
        { Test-TKAdmin -ErrorAction Stop } | Should -Not -Throw
        Test-TKAdmin | Should -BeOfType [bool]
    }

    It 'hors Windows : renvoie $true pour root (UID 0)' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $false }
        Mock -ModuleName TechKnife.Core Get-TKUnixUid { 0 }
        Test-TKAdmin | Should -BeTrue
    }

    It 'hors Windows : renvoie $false pour un autre utilisateur' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $false }
        Mock -ModuleName TechKnife.Core Get-TKUnixUid { 1000 }
        Test-TKAdmin | Should -BeFalse
    }

    It 'hors Windows : renvoie $false sans erreur si l''UID est illisible' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $false }
        Mock -ModuleName TechKnife.Core Get-TKUnixUid { $null }
        { Test-TKAdmin -ErrorAction Stop } | Should -Not -Throw
        Test-TKAdmin | Should -BeFalse
    }

    It 'hors Windows sur la machine réelle : suit l''UID courant' -Skip:([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        Test-TKAdmin | Should -Be ((& id -u) -eq '0')
    }
}

Describe 'Initialize-TKEnvironment' {
    BeforeEach {
        # TEMP factice : le repli ne doit jamais écrire dans le vrai TEMP pendant les tests.
        $script:EnvSauve = @{ TEMP = $env:TEMP; TMP = $env:TMP; TMPDIR = $env:TMPDIR }
        $script:TempFactice = Join-Path $TestDrive ('temp-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $null = New-Item -ItemType Directory -Path $script:TempFactice
        $env:TEMP = $script:TempFactice
        $env:TMP = $script:TempFactice
        $env:TMPDIR = $script:TempFactice
        # Sous Linux, repli privé par utilisateur (DEC-014) : TechKnife-<uid>.
        $nomRepli = 'TechKnife'
        if (-not $script:SurWindows) {
            $nomRepli = 'TechKnife-' + (& id -u)
        }
        $script:RepliAttendu = Join-Path $script:TempFactice $nomRepli
    }

    AfterEach {
        $env:TEMP = $script:EnvSauve.TEMP
        $env:TMP = $script:EnvSauve.TMP
        $env:TMPDIR = $script:EnvSauve.TMPDIR
    }

    Context 'dossier inscriptible' {
        It 'crée logs/ et reports/ sous Root et ne se replie pas' {
            $racine = Join-Path $TestDrive 'Normal'
            $null = New-Item -ItemType Directory -Path $racine
            $resultat = Initialize-TKEnvironment -Root $racine
            $resultat.Root | Should -Be $racine
            $resultat.LogDir | Should -Be (Join-Path $racine 'logs')
            $resultat.ReportDir | Should -Be (Join-Path $racine 'reports')
            $resultat.LogDir | Should -Exist
            $resultat.ReportDir | Should -Exist
            $resultat.IsFallback | Should -BeFalse
        }

        It 'réutilise logs/ et reports/ existants' {
            $racine = Join-Path $TestDrive 'Existant'
            $null = New-Item -ItemType Directory -Path (Join-Path $racine 'logs') -Force
            $null = New-Item -ItemType Directory -Path (Join-Path $racine 'reports') -Force
            { Initialize-TKEnvironment -Root $racine -ErrorAction Stop } | Should -Not -Throw
        }

        It 'ne laisse aucun fichier de test d''écriture' {
            $racine = Join-Path $TestDrive 'Propre'
            $null = New-Item -ItemType Directory -Path $racine
            $resultat = Initialize-TKEnvironment -Root $racine
            @(Get-ChildItem -LiteralPath $resultat.LogDir -Force).Count | Should -Be 0
            @(Get-ChildItem -LiteralPath $resultat.ReportDir -Force).Count | Should -Be 0
            @(Get-ChildItem -LiteralPath $racine -Force -File).Count | Should -Be 0
        }

        It 'accepte un chemin avec espaces, accents et parenthèses' {
            $racine = Join-Path $TestDrive 'Clé USB (E) TechKnife v1'
            $null = New-Item -ItemType Directory -Path $racine
            $resultat = Initialize-TKEnvironment -Root $racine
            $resultat.Root | Should -Be $racine
            $resultat.LogDir | Should -Exist
            $resultat.IsFallback | Should -BeFalse
        }
    }

    Context 'dossier en lecture seule (clé USB verrouillée)' {
        # Simulation par le vrai système de fichiers, sans mock (un mock de New-Item ou
        # Set-Content sous Pester 6 ne laisse pas passer les appels non filtrés) :
        # - un Root situé « sous un fichier » ne peut être créé sur aucun système ;
        # - sous Linux, chmod 555 rend un dossier réellement non inscriptible.
        It 'se replie dans TEMP\TechKnife si les dossiers ne peuvent pas être créés' {
            $fichier = Join-Path $TestDrive 'pas-un-dossier.txt'
            Set-Content -Path $fichier -Value 'occupé'
            $racine = Join-Path $fichier 'TechKnife'

            $resultat = Initialize-TKEnvironment -Root $racine -WarningVariable avertissements -WarningAction SilentlyContinue
            $resultat.IsFallback | Should -BeTrue
            $resultat.Root | Should -Be $script:RepliAttendu
            $resultat.LogDir | Should -Be (Join-Path $script:RepliAttendu 'logs')
            $resultat.LogDir | Should -Exist
            $resultat.ReportDir | Should -Exist
            ($avertissements -join ' ') | Should -BeLike "*$script:RepliAttendu*"
        }

        It 'se replie sur un vrai dossier en lecture seule (Linux, hors root)' -Skip:$script:SansChmod {
            $racine = Join-Path $TestDrive 'Verrou-Reel'
            $null = New-Item -ItemType Directory -Path $racine
            & chmod 555 $racine
            try {
                $resultat = Initialize-TKEnvironment -Root $racine -WarningAction SilentlyContinue
                $resultat.IsFallback | Should -BeTrue
                $resultat.Root | Should -Be $script:RepliAttendu
            }
            finally {
                & chmod 755 $racine
            }
        }

        It 'se replie si logs/ et reports/ existent mais refusent l''écriture (Linux, hors root)' -Skip:$script:SansChmod {
            $racine = Join-Path $TestDrive 'Verrou-Ecriture'
            $logs = Join-Path $racine 'logs'
            $reports = Join-Path $racine 'reports'
            $null = New-Item -ItemType Directory -Path $logs -Force
            $null = New-Item -ItemType Directory -Path $reports -Force
            & chmod 555 $logs $reports
            try {
                $resultat = Initialize-TKEnvironment -Root $racine -WarningAction SilentlyContinue
                $resultat.IsFallback | Should -BeTrue
                @(Get-ChildItem -LiteralPath $logs -Force).Count | Should -Be 0
                @(Get-ChildItem -LiteralPath $resultat.LogDir -Force).Count | Should -Be 0
            }
            finally {
                & chmod 755 $logs $reports
            }
        }

        It 'Linux : le repli est privé (droits 700)' -Skip:$script:SurWindowsDecouverte {
            $fichier = Join-Path $TestDrive 'occupe-700.txt'
            Set-Content -Path $fichier -Value 'occupé'
            $resultat = Initialize-TKEnvironment -Root (Join-Path $fichier 'TechKnife') -WarningAction SilentlyContinue
            $resultat.Root | Should -Be $script:RepliAttendu
            (& stat -c '%a' $script:RepliAttendu) | Should -Be '700'
        }

        It 'Linux : refuse un repli remplacé par un lien symbolique' -Skip:$script:SurWindowsDecouverte {
            $fichier = Join-Path $TestDrive 'occupe-lien.txt'
            Set-Content -Path $fichier -Value 'occupé'
            $ailleurs = Join-Path $TestDrive ('ailleurs-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
            $null = New-Item -ItemType Directory -Path $ailleurs
            & ln -s $ailleurs $script:RepliAttendu
            { Initialize-TKEnvironment -Root (Join-Path $fichier 'TechKnife') -WarningAction SilentlyContinue } |
                Should -Throw '*lien symbolique*'
            @(Get-ChildItem -LiteralPath $ailleurs -Force).Count | Should -Be 0
        }

        It 'Linux : refuse un repli qui appartient à un autre utilisateur' -Skip:$script:SurWindowsDecouverte {
            Mock -ModuleName TechKnife.Core Get-TKUnixOwner { 4242 }
            $fichier = Join-Path $TestDrive 'occupe-proprio.txt'
            Set-Content -Path $fichier -Value 'occupé'
            { Initialize-TKEnvironment -Root (Join-Path $fichier 'TechKnife') -WarningAction SilentlyContinue } |
                Should -Throw '*autre utilisateur*'
        }

        It 'lève une erreur claire si le repli est aussi impossible' {
            $fichier = Join-Path $TestDrive 'bloque.txt'
            Set-Content -Path $fichier -Value 'occupé'
            $env:TEMP = $fichier
            $env:TMP = $fichier
            $env:TMPDIR = $fichier
            { Initialize-TKEnvironment -Root (Join-Path $fichier 'TechKnife') -WarningAction SilentlyContinue } |
                Should -Throw '*inscriptible*'
        }
    }

    Context 'SessionId' {
        It 'est compatible FAT32 (horodatage + aléa court, sans caractère interdit)' {
            $racine = Join-Path $TestDrive 'Session'
            $resultat = Initialize-TKEnvironment -Root $racine
            $resultat.SessionId | Should -Match '^\d{8}-\d{6}-[0-9a-f]{6}$'
            $resultat.SessionId.IndexOfAny([char[]]':*?"<>|\/ ') | Should -Be -1
        }

        It 'réutilise le SessionId transmis par -SessionId' {
            $resultat = Initialize-TKEnvironment -Root (Join-Path $TestDrive 'Transmis') -SessionId '20261213-101500-abc123'
            $resultat.SessionId | Should -Be '20261213-101500-abc123'
        }

        It 'réutilise le SessionId de TK_SESSION_ID (module lancé par le launcher)' {
            $ancien = $env:TK_SESSION_ID
            $env:TK_SESSION_ID = '20261213-101500-def456'
            try {
                (Initialize-TKEnvironment -Root (Join-Path $TestDrive 'Herite')).SessionId | Should -Be '20261213-101500-def456'
            }
            finally {
                $env:TK_SESSION_ID = $ancien
            }
        }

        It 'ignore un TK_SESSION_ID mal formé et en génère un nouveau' {
            $ancien = $env:TK_SESSION_ID
            $env:TK_SESSION_ID = '..\..\Windows'
            try {
                (Initialize-TKEnvironment -Root (Join-Path $TestDrive 'Malforme')).SessionId | Should -Match '^\d{8}-\d{6}-[0-9a-f]{6}$'
            }
            finally {
                $env:TK_SESSION_ID = $ancien
            }
        }

        It 'refuse un -SessionId mal formé' {
            { Initialize-TKEnvironment -Root (Join-Path $TestDrive 'Refus') -SessionId 'a/b' } | Should -Throw
        }

        It 'diffère d''une session à l''autre' {
            $racine = Join-Path $TestDrive 'Sessions'
            $premier = (Initialize-TKEnvironment -Root $racine).SessionId
            $second = (Initialize-TKEnvironment -Root $racine).SessionId
            $premier | Should -Not -Be $second
        }
    }
}

Describe 'Invoke-TKFallbackCleanup' {
    BeforeEach {
        $script:EnvSauve = @{ TEMP = $env:TEMP; TMPDIR = $env:TMPDIR }
        $script:TempFactice = Join-Path $TestDrive ('tmp-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        $null = New-Item -ItemType Directory -Path $script:TempFactice
        $env:TEMP = $script:TempFactice
        $env:TMPDIR = $script:TempFactice
        $nom = 'TechKnife'
        if (-not $script:SurWindows) {
            $nom = 'TechKnife-' + (& id -u)
        }
        $script:Repli = Join-Path $script:TempFactice $nom
        $null = New-Item -ItemType Directory -Path (Join-Path $script:Repli 'reports') -Force
        Set-Content -LiteralPath (Join-Path (Join-Path $script:Repli 'reports') 'rapport.txt') -Value 'x'
        $script:EnvRepli = [pscustomobject]@{ Root = $script:Repli; IsFallback = $true; SessionId = '20261213-101500-abc123' }
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Open-TKPath { }
        Mock -ModuleName TechKnife.Core Test-TKInteractive { $true }
    }

    AfterEach {
        $env:TEMP = $script:EnvSauve.TEMP
        $env:TMPDIR = $script:EnvSauve.TMPDIR
    }

    It 'ne fait rien quand on travaille sur la clé' {
        $surCle = [pscustomobject]@{ Root = $script:Repli; IsFallback = $false; SessionId = '20261213-101500-abc123' }
        Invoke-TKFallbackCleanup -Environnement $surCle | Should -BeFalse
        Should -Invoke -ModuleName TechKnife.Core Open-TKPath -Times 0 -Exactly
        Test-Path -LiteralPath $script:Repli | Should -BeTrue
    }

    It 'affiche le chemin, ouvre le dossier puis le supprime après deux confirmations' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'o' }
        Invoke-TKFallbackCleanup -Environnement $script:EnvRepli | Should -BeTrue
        Should -Invoke -ModuleName TechKnife.Core Open-TKPath -Times 1 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Write-TKConsole -ParameterFilter { $Message -like "*$($script:Repli)*" }
        Test-Path -LiteralPath $script:Repli | Should -BeFalse
    }

    It 'ne supprime rien si la suppression est refusée' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        Invoke-TKFallbackCleanup -Environnement $script:EnvRepli | Should -BeFalse
        Test-Path -LiteralPath (Join-Path (Join-Path $script:Repli 'reports') 'rapport.txt') | Should -BeTrue
    }

    It 'refuse de supprimer un dossier qui n''est pas un repli TechKnife du dossier temporaire' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'o' }
        $autre = Join-Path $TestDrive 'Clé TechKnife'
        $null = New-Item -ItemType Directory -Path $autre -Force
        $faux = [pscustomobject]@{ Root = $autre; IsFallback = $true; SessionId = '20261213-101500-abc123' }
        Invoke-TKFallbackCleanup -Environnement $faux -WarningAction SilentlyContinue | Should -BeFalse
        Test-Path -LiteralPath $autre | Should -BeTrue
    }
}

Describe 'Get-TKPendingReboot' {
    BeforeAll {
        . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    }

    BeforeEach {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $true }
        Mock -ModuleName TechKnife.Core Test-Path { $false }
        Mock -ModuleName TechKnife.Core Get-ItemProperty { $null }
        Mock -ModuleName TechKnife.Core Invoke-CimMethod { throw 'Espace de noms invalide' }
    }

    It 'aucune source : liste vide' {
        @(Get-TKPendingReboot).Count | Should -Be 0
    }

    It 'détecte CBS, Windows Update, renommages de fichiers et SCCM' {
        Mock -ModuleName TechKnife.Core Test-Path { $true }
        Mock -ModuleName TechKnife.Core Get-ItemProperty { [pscustomobject]@{ PendingFileRenameOperations = @('\??\C:\a.tmp', '') } }
        Mock -ModuleName TechKnife.Core Invoke-CimMethod { [pscustomobject]@{ RebootPending = $true; IsHardRebootPending = $false } }
        Get-TKPendingReboot | Should -Be @('CBS', 'WindowsUpdate', 'FileRename', 'SCCM')
    }

    It 'une liste de renommages vide ne compte pas' {
        Mock -ModuleName TechKnife.Core Get-ItemProperty { [pscustomobject]@{ PendingFileRenameOperations = @('', '') } }
        @(Get-TKPendingReboot).Count | Should -Be 0
    }

    It 'hors Windows : liste vide, rien n''est lu' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $false }
        @(Get-TKPendingReboot).Count | Should -Be 0
        Should -Invoke -ModuleName TechKnife.Core Test-Path -Times 0 -Exactly
    }
}

Describe 'Get-TKBitLockerState et Test-TKLaptop' {
    BeforeAll {
        . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    }

    It 'avec droits administrateur : lit Get-BitLockerVolume et traduit l''état' {
        Mock -ModuleName TechKnife.Core Test-TKAdmin { $true }
        Mock -ModuleName TechKnife.Core Get-BitLockerVolume {
            @([pscustomobject]@{ MountPoint = 'C:'; ProtectionStatus = 'On'; VolumeStatus = 'FullyEncrypted' },
                [pscustomobject]@{ MountPoint = 'D:'; ProtectionStatus = 'Off'; VolumeStatus = 'FullyDecrypted' })
        }
        $r = @(Get-TKBitLockerState -Drive 'C:', 'D:')
        $r[0].Code | Should -Be 1
        $r[0].Label | Should -Be 'activé (FullyEncrypted, protection On)'
        $r[1].Code | Should -Be 2
        $r[1].Label | Should -Match '^désactivé'
    }

    It 'Test-TKLaptop : vrai seulement si une batterie est présente' {
        Mock -ModuleName TechKnife.Core Test-TKIsWindows { $true }
        Mock -ModuleName TechKnife.Core Get-CimInstance { [pscustomobject]@{ Name = 'Batterie' } }
        Test-TKLaptop | Should -BeTrue
        Mock -ModuleName TechKnife.Core Get-CimInstance { }
        Test-TKLaptop | Should -BeFalse
    }
}
