# Tests du module Fiche système (modules/inventaire/Get-TKSystemInfo.ps1).
# Les classes CIM sont mockées : aucune lecture réelle de la machine, sauf le test
# de bout en bout (Windows uniquement, lecture seule).

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'inventaire') 'Get-TKSystemInfo.ps1'
    # Get-CimInstance n'existe pas dans PowerShell 7 sous Linux : on le déclare pour pouvoir le mocker.
    if (-not (Get-Command -Name Get-CimInstance -ErrorAction SilentlyContinue)) {
        $null = New-Item -Path Function:\ -Name 'Get-CimInstance' -Value {
            param([string] $ClassName, [string] $Filter)
            $null = $ClassName, $Filter
        }
    }
    . $script:Chemin

    $script:Demarrage = (Get-Date).AddDays(-45)
    function Initialize-MocksCim {
        param([double] $LibreC = 50)
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } {
            [pscustomobject]@{
                Caption = 'Microsoft Windows 11 Professionnel'; Version = '10.0.22631'; BuildNumber = '22631'
                OSArchitecture = '64 bits'; LastBootUpTime = $script:Demarrage
                TotalVisibleMemorySize = 16777216; FreePhysicalMemory = 8388608
            }
        }
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } {
            [pscustomobject]@{ Manufacturer = 'Fabricant'; Model = 'Modèle X'; Name = 'POSTE-TEST' }
        }
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } {
            [pscustomobject]@{ Name = 'Processeur de test'; NumberOfCores = 4; NumberOfLogicalProcessors = 8 }
        }
        $script:LibreC = $LibreC
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' } {
            @(
                [pscustomobject]@{ DeviceID = 'C:'; VolumeName = 'Système'; Size = 500GB; FreeSpace = [math]::Round(500GB * $script:LibreC / 100) },
                [pscustomobject]@{ DeviceID = 'D:'; VolumeName = '<script>x</script>'; Size = 1000GB; FreeSpace = 600GB }
            )
        }
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_NetworkAdapterConfiguration' } {
            [pscustomobject]@{
                Description = 'Carte réseau de test'; MACAddress = '00-00-5E-00-53-01'; IPAddress = @('192.0.2.10')
                DefaultIPGateway = @('192.0.2.1'); DNSServerSearchOrder = @('198.51.100.53'); DHCPEnabled = $true
            }
        }
    }
}

Describe 'Get-TKSystemInfo : en-tête' {
    It 'déclare un module Windows N1 en lecture seule' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Name | Should -Be 'Fiche système'
        $info.Platform | Should -Be 'Windows'
        $info.Level | Should -Be 'N1'
        $info.ModifiesSystem | Should -BeFalse
        $info.RequiresAdmin | Should -BeFalse
    }
}

Describe 'Get-TKSystemInfo : collecte (CIM mockés)' {
    BeforeEach {
        $script:EnvTK = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock Test-TKIsWindows { $true }
        Initialize-MocksCim
    }

    It 'produit les sections système, processeur, mémoire, démarrage, disques et réseau' {
        $sections = @(Get-TKSystemInfoSection)
        ($sections | ForEach-Object { $_.Title }) -join '|' | Should -Be 'Système|Processeur|Mémoire|Démarrage|Disques|Réseau'
        $sections | ForEach-Object { $_.Summary | Should -Not -BeNullOrEmpty }
    }

    It 'calcule la mémoire libre et le statut OK' {
        $memoire = Get-TKSystemInfoSection | Where-Object { $_.Title -eq 'Mémoire' }
        $memoire.Status | Should -Be 'OK'
        $memoire.Data['Mémoire totale'] | Should -Be '16 Go'
        $memoire.Data['Mémoire libre'] | Should -Be '8 Go (50 %)'
    }

    It 'signale un démarrage ancien (plus de 30 jours)' {
        (Get-TKSystemInfoSection | Where-Object { $_.Title -eq 'Démarrage' }).Status | Should -Be 'Attention'
    }

    It 'classe un disque à <Libre> % libres en <Statut>' -ForEach @(
        @{ Libre = 50; Statut = 'OK' }, @{ Libre = 15; Statut = 'Attention' }, @{ Libre = 5; Statut = 'Critique' }
    ) {
        Initialize-MocksCim -LibreC $Libre
        (Get-TKSystemInfoSection | Where-Object { $_.Title -eq 'Disques' }).Status | Should -Be $Statut
    }

    It 'n''alerte pas pour un volume sans taille lisible (BitLocker verrouillé, RAW)' {
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' } {
            @(
                [pscustomobject]@{ DeviceID = 'C:'; VolumeName = 'Système'; Size = 500GB; FreeSpace = 250GB },
                [pscustomobject]@{ DeviceID = 'D:'; VolumeName = 'Données'; Size = $null; FreeSpace = $null }
            )
        }
        $disques = Get-TKSystemInfoSection | Where-Object { $_.Title -eq 'Disques' }
        $disques.Status | Should -Be 'OK'
        ($disques.Data | Where-Object { $_.Lecteur -eq 'D:' }).'% libre' | Should -Be 'illisible'
    }

    It 'écrit une entrée « Consultation » par lecture dans le journal d''intervention' {
        $null = Get-TKSystemInfoSection
        $journal = Join-Path $script:EnvTK.LogDir ('intervention-' + $script:EnvTK.SessionId + '.jsonl')
        $entrees = @(Get-Content -LiteralPath $journal -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json })
        $entrees.Count | Should -Be 5
        @($entrees | Where-Object { $_.type -ne 'Consultation' }).Count | Should -Be 0
        $entrees[0].module | Should -Be 'Fiche système'
    }

    It 'continue si une classe CIM est illisible (section en Attention)' {
        Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } { throw 'Accès refusé' }
        $processeur = Get-TKSystemInfoSection | Where-Object { $_.Title -eq 'Processeur' }
        $processeur.Status | Should -Be 'Attention'
        $processeur.Summary | Should -Match 'pas pu être lu'
    }
}

Describe 'Get-TKSystemInfo : point d''entrée' {
    BeforeEach {
        $script:RacineTK = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock Test-TKIsWindows { $true }
        Initialize-MocksCim
    }

    It 'crée le rapport HTML échappé et renvoie 0' {
        $code = Invoke-TKSystemInfo -Root $script:RacineTK -Report Html
        $code | Should -Be 0
        $rapport = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'rapport-fiche-systeme-*.html')
        $rapport.Count | Should -Be 1
        $html = Get-Content -LiteralPath $rapport[0].FullName -Raw -Encoding UTF8
        $html | Should -Match '&lt;script&gt;'
        $html | Should -Not -Match '<script'
    }

    It 'ne crée aucun rapport avec -Report None' {
        Invoke-TKSystemInfo -Root $script:RacineTK -Report None | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports')).Count | Should -Be 0
    }

    It 'renvoie 2 (prérequis manquant) hors Windows' {
        Mock Test-TKIsWindows { $false }
        Invoke-TKSystemInfo -Root $script:RacineTK -Report None | Should -Be 2
    }
}

Describe 'Get-TKSystemInfo : bout en bout via Launch.ps1 -DryRun (Windows, lecture seule)' -Skip:(-not $script:SurWindows) {
    It 'produit un rapport et un journal d''intervention' {
        $racineTK = Join-Path $TestDrive 'TechKnife bout en bout'
        $null = New-Item -ItemType Directory -Path (Join-Path $racineTK 'modules') -Force
        Copy-Item -Path (Join-Path $script:Racine 'Launch.ps1') -Destination $racineTK
        Copy-Item -Path (Join-Path $script:Racine 'core') -Destination $racineTK -Recurse
        Copy-Item -Path (Join-Path $script:Racine 'config') -Destination $racineTK -Recurse
        Copy-Item -Path (Join-Path (Join-Path $script:Racine 'modules') 'inventaire') -Destination (Join-Path $racineTK 'modules') -Recurse
        $moteur = (Get-Process -Id $PID).Path
        $ErrorActionPreference = 'Continue'
        $null = & $moteur -NoProfile -ExecutionPolicy Bypass -File (Join-Path $racineTK 'Launch.ps1') -Module Get-TKSystemInfo -DryRun 2>&1
        $LASTEXITCODE | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $racineTK 'reports') -Filter 'rapport-fiche-systeme-*.html').Count | Should -Be 1
        $journal = @(Get-ChildItem -LiteralPath (Join-Path $racineTK 'logs') -Filter 'intervention-*.jsonl')
        $journal.Count | Should -Be 1
        (Get-Content -LiteralPath $journal[0].FullName -Encoding UTF8 | Select-Object -First 1 | ConvertFrom-Json).type | Should -Be 'Consultation'
    }
}
