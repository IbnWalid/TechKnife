# Tests du module « Stockage et santé des disques » (modules/diagnostic/Get-TKStorageDiagnostic.ps1).
# Disques, volumes et dossiers simulés : rien n'est lu ni supprimé.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKStorageDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-VolumeFactice {
        param([string] $Lettre = 'C:', [double] $LibrePct = 50)
        [pscustomobject]@{ DeviceID = $Lettre; VolumeName = ''; Size = 100GB; FreeSpace = 1GB * $LibrePct }
    }
    function Get-DisqueFactice {
        param([string] $Nom = 'Disque SSD', [string] $Sante = 'Healthy')
        [pscustomobject]@{ FriendlyName = $Nom; MediaType = 'SSD'; BusType = 'NVMe'; Size = 500GB; HealthStatus = $Sante; OperationalStatus = 'OK' }
    }
}

Describe 'En-tête' {
    It 'déclare un diagnostic Windows N1 en lecture seule, sans droits administrateur' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.RequiresAdmin | Should -BeFalse
        $info.ModifiesSystem | Should -BeFalse
    }
}

Describe 'Espace libre' {
    It 'OK, Attention puis Critique selon les seuils ; le constat ne cite que les volumes en cause' {
        $att = Get-TKThreshold -Name 'DisqueLibreAttentionPct'
        $crit = Get-TKThreshold -Name 'DisqueLibreCritiquePct'
        (Get-TKVolumeSpaceCheck -Id 'stockage-espace' -Volumes @(Get-VolumeFactice -LibrePct 50)).Status | Should -Be 'OK'
        (Get-TKVolumeSpaceCheck -Id 'stockage-espace' -Volumes @(Get-VolumeFactice -LibrePct ($att - 1))).Status | Should -Be 'Attention'
        $c = Get-TKVolumeSpaceCheck -Id 'stockage-espace' -Volumes @((Get-VolumeFactice -LibrePct ($crit - 1)), (Get-VolumeFactice -Lettre 'D:' -LibrePct 80))
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'C: '
        $c.Finding | Should -Not -Match 'D: '
        @($c.Data).Count | Should -Be 2
    }

    It 'aucun volume lisible : non vérifié' {
        (Get-TKVolumeSpaceCheck -Id 'stockage-espace' -Volumes @()).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Santé des disques' {
    It 'Healthy : OK ; Warning : Attention ; Unhealthy : Critique' {
        (Get-TKStoHealthCheck -Disks @(Get-DisqueFactice)).Status | Should -Be 'OK'
        (Get-TKStoHealthCheck -Disks @(Get-DisqueFactice -Sante 'Warning')).Status | Should -Be 'Attention'
        $c = Get-TKStoHealthCheck -Disks @((Get-DisqueFactice -Sante 'Warning'), (Get-DisqueFactice -Nom 'HDD' -Sante 'Unhealthy'))
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match 'HDD \(Unhealthy\)'
        @($c.Advice)[0] | Should -Match 'sauvegarde'
    }
}

Describe 'Usure et température' {
    It 'sans droits administrateur : non vérifié, avec la raison' {
        $c = Get-TKStoReliabilityCheck -IsAdmin $false
        $c.Status | Should -Be 'NonVerifie'
        $c.Finding | Should -Match 'administrateur'
    }

    It 'OK, Attention (usure), Critique (température)' {
        (Get-TKStoReliabilityCheck -Counters @([pscustomobject]@{ Disk = 'SSD'; Wear = 5; Temperature = 40 })).Status | Should -Be 'OK'
        (Get-TKStoReliabilityCheck -Counters @([pscustomobject]@{ Disk = 'SSD'; Wear = (Get-TKThreshold -Name 'DisqueUsureAttentionPct'); Temperature = 40 })).Status | Should -Be 'Attention'
        (Get-TKStoReliabilityCheck -Counters @([pscustomobject]@{ Disk = 'SSD'; Wear = 5; Temperature = (Get-TKThreshold -Name 'DisqueTemperatureCritiqueC') })).Status | Should -Be 'Critique'
    }

    It 'disque qui ne communique rien : non vérifié' {
        (Get-TKStoReliabilityCheck -Counters @([pscustomobject]@{ Disk = 'HDD'; Wear = $null; Temperature = 0 })).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Dossiers volumineux' {
    It 'OK sous le seuil, Attention au-delà, dossier absent ignoré' {
        $seuil = Get-TKThreshold -Name 'DossierVolumineuxAttentionMo'
        $petits = @([pscustomobject]@{ Label = 'TEMP'; Path = 'X'; SizeMB = 10 }, [pscustomobject]@{ Label = 'Absent'; Path = 'Y'; SizeMB = $null })
        $c = Get-TKStoFolderCheck -Folders $petits
        $c.Status | Should -Be 'OK'
        @($c.Data).Count | Should -Be 1
        $c = Get-TKStoFolderCheck -Folders @([pscustomobject]@{ Label = 'Téléchargements'; Path = 'X'; SizeMB = $seuil })
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'Téléchargements'
        ($c.Advice -join ' ') | Should -Match 'sans son accord'
    }

    It 'rien de mesurable : non vérifié' {
        (Get-TKStoFolderCheck -Folders @([pscustomobject]@{ Label = 'A'; Path = 'X'; SizeMB = $null })).Status | Should -Be 'NonVerifie'
    }

    It 'Get-TKStoFolderSize mesure un dossier et renvoie $null s''il n''existe pas' {
        $dossier = Join-Path $TestDrive 'mesure'
        $null = New-Item -ItemType Directory -Path $dossier
        [System.IO.File]::WriteAllBytes((Join-Path $dossier 'a.bin'), (New-Object -TypeName byte[] -ArgumentList (3MB)))
        Get-TKStoFolderSize -Path $dossier | Should -Be 3
        Get-TKStoFolderSize -Path (Join-Path $TestDrive 'absent') | Should -BeNullOrEmpty
    }
}

Describe 'BitLocker' {
    It 'Info avec l''état de chaque volume' {
        $c = Get-TKStoBitLockerCheck -States @([pscustomobject]@{ Drive = 'C:'; Label = 'activé' }, [pscustomobject]@{ Drive = 'D:'; Label = 'désactivé' })
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Be 'BitLocker : C: activé, D: désactivé.'
    }

    It 'aucun état lisible : non vérifié' {
        (Get-TKStoBitLockerCheck -States @()).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKStoVolume { Get-VolumeFactice }
        Mock Get-TKStoPhysicalDisk { Get-DisqueFactice }
        Mock Get-TKStoFolderSize { 10 }
        Mock Get-TKStoWatchedFolder { @(@{ Label = 'TEMP'; Path = 'T' }, @{ Label = 'Cache Windows Update'; Path = 'W' }, @{ Label = 'Téléchargements'; Path = 'D' }) }
        Mock Get-TKBitLockerState { [pscustomobject]@{ Drive = 'C:'; Code = 1; Label = 'activé' } }
        Mock Get-TKStoReliability { [pscustomobject]@{ Disk = 'SSD'; Wear = 3; Temperature = 35 } }
    }

    It 'sans droits administrateur : cinq vérifications, seule l''usure est « non vérifiée »' {
        Mock Test-TKAdmin { $false }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKStorageChecks))
        $r.Count | Should -Be 5
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Id | Should -Be 'stockage-usure-temperature'
        Should -Invoke Get-TKStoReliability -Times 0 -Exactly
    }

    It 'avec droits administrateur : les compteurs sont lus' {
        Mock Test-TKAdmin { $true }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKStorageChecks))
        ($r | Where-Object { $_.Id -eq 'stockage-usure-temperature' }).Status | Should -Be 'OK'
    }

    It 'mesure TEMP, le cache Windows Update et les Téléchargements' {
        Mock Test-TKAdmin { $false }
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKStorageChecks))
        Should -Invoke Get-TKStoFolderSize -Times 3 -Exactly
        Should -Invoke Get-TKStoFolderSize -Times 1 -Exactly -ParameterFilter { $Path -eq 'W' }
    }
}

Describe 'Get-TKStoWatchedFolder' {
    It 'la liste surveillée contient le cache Windows Update' {
        Mock Get-TKStoDownloadsPath { 'D' }
        $ancien = $env:SystemRoot
        $env:SystemRoot = 'C:\Windows'
        try {
            @(Get-TKStoWatchedFolder | Where-Object { $_.Path -like '*SoftwareDistribution*Download' }).Count | Should -Be 1
        }
        finally {
            $env:SystemRoot = $ancien
        }
    }
}

Describe 'Invoke-TKStorageDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKStorageDiagnostic -Report None | Should -Be 2
    }
}
