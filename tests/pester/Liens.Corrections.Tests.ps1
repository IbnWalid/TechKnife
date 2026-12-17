# Liens diagnostic → correction : quel constat propose quel module (touche C du launcher).
# Le test du catalogue vérifie en plus que chaque lien déclaré mène à un module existant.

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    foreach ($m in @('Get-TKStorageDiagnostic', 'Get-TKPrinterDiagnostic', 'Get-TKDomainDiagnostic', 'Test-TKNetworkDiagnostic', 'Get-TKEventDiagnostic', 'Get-TKUpdateDiagnostic')) {
        . ([System.IO.Path]::Combine($script:Racine, 'modules', 'diagnostic', "$m.ps1"))
    }
    $script:DisqueAvant = $env:SystemDrive
    $env:SystemDrive = 'C:'
    function Get-EvenementTest {
        param([int] $Id, [string] $Application = '')
        $e = [pscustomobject]@{ Id = $Id; TimeCreated = (Get-Date); Message = 'm'; ProviderName = 'p'; Properties = @() }
        if ($Application) { $e.Properties = @([pscustomobject]@{ Value = $Application }) }
        return $e
    }
    function Get-RegleTest {
        param([string] $Id)
        @($script:TKEvtRegles | Where-Object { $_.Id -eq $Id })[0]
    }
}

AfterAll {
    $env:SystemDrive = $script:DisqueAvant
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Liens vers les corrections' {
    It 'espace disque : nettoyage proposé pour le disque système seulement' {
        $c = [pscustomobject]@{ DeviceID = 'C:'; VolumeName = ''; Size = 100GB; FreeSpace = 1GB }
        $d = [pscustomobject]@{ DeviceID = 'D:'; VolumeName = ''; Size = 100GB; FreeSpace = 1GB }
        (Get-TKVolumeSpaceCheck -Id 'x' -Volumes @($c) -Remediation 'Clear-TKTempFiles').Remediation | Should -Be 'Clear-TKTempFiles'
        (Get-TKVolumeSpaceCheck -Id 'x' -Volumes @($d) -Remediation 'Clear-TKTempFiles').Remediation | Should -Be ''
    }
    It 'dossiers volumineux : proposé pour TEMP, jamais pour Téléchargements' {
        $temp = [pscustomobject]@{ Label = 'Fichiers temporaires (TEMP)'; Path = 'x'; SizeMB = 99999 }
        $tele = [pscustomobject]@{ Label = 'Téléchargements'; Path = 'y'; SizeMB = 99999 }
        (Get-TKStoFolderCheck -Folders @($temp)).Remediation | Should -Be 'Clear-TKTempFiles'
        (Get-TKStoFolderCheck -Folders @($tele)).Remediation | Should -Be ''
    }
    It 'impression : spouleur arrêté ou travaux bloqués ; rien si le service est désactivé ou absent' {
        (Get-TKImpSpoolerCheck -Service ([pscustomobject]@{ State = 'Stopped'; StartMode = 'Auto'; ExitCode = 0 })).Remediation | Should -Be 'Repair-TKPrintSpooler'
        (Get-TKImpSpoolerCheck -Service ([pscustomobject]@{ State = 'Stopped'; StartMode = 'Disabled'; ExitCode = 0 })).Remediation | Should -Be ''
        (Get-TKImpSpoolerCheck -Service $null).Remediation | Should -Be ''
        $job = [pscustomobject]@{ Name = 'HP, 1'; Document = 'd'; TimeSubmitted = (Get-Date).AddDays(-1); JobStatus = 'Error' }
        (Get-TKImpJobCheck -Jobs @($job)).Remediation | Should -Be 'Repair-TKPrintSpooler'
    }
    It 'domaine : heure et stratégies' {
        (Get-TKDomTimeCheck -Source 'domaine' -OffsetSeconds 900 -PartOfDomain $true).Remediation | Should -Be 'Sync-TKTime'
        (Get-TKDomPolicyCheck -PartOfDomain $true -LastApplied (Get-Date).AddDays(-60)).Remediation | Should -Be 'Update-TKGroupPolicy'
    }
    It 'réseau : résolution et adresse automatique' {
        (Get-TKNetResolveCheck -Name 'example.com' -ErrorText 'x').Remediation | Should -Be 'Clear-TKDnsCache'
        (Get-TKNetDomainResolveCheck -Domain ([pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' })).Remediation | Should -Be 'Clear-TKDnsCache'
        (Get-TKNetApipaCheck -Configs @([pscustomobject]@{ Alias = 'Ethernet'; Connected = $true; Ipv4 = @('169.254.1.2') })).Remediation | Should -Be 'Reset-TKNetworkStack'
    }
    It 'événements : délais DNS et stratégies' {
        (Get-TKEvtRuleCheck -Rule (Get-RegleTest 'evenements-delais-dns') -Events @(Get-EvenementTest -Id 1014) -Days 7).Remediation | Should -Be 'Clear-TKDnsCache'
        (Get-TKEvtRuleCheck -Rule (Get-RegleTest 'evenements-strategies') -Events @(Get-EvenementTest -Id 1129) -Days 7).Remediation | Should -Be 'Update-TKGroupPolicy'
    }
    It 'événements : l''Explorateur qui plante le plus propose de le redémarrer' {
        (Get-TKEvtAppCrashCheck -Events @(Get-EvenementTest -Id 1000 -Application 'explorer.exe') -Days 7).Remediation | Should -Be 'Restart-TKExplorer'
    }
}
