# Tests du module « Matériel et pilotes » (modules/diagnostic/Get-TKHardwareDiagnostic.ps1).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKHardwareDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-PeripheriqueFactice {
        param([string] $Name = 'Webcam', [int] $Code = 28, [string] $Class = 'Camera')
        [pscustomobject]@{ Name = $Name; ConfigManagerErrorCode = $Code; PNPClass = $Class; DeviceID = 'USB\VID_0000&PID_0000\1' }
    }
}

Describe 'En-tête' {
    It 'déclare un diagnostic Windows N1 en lecture seule' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.RequiresAdmin | Should -BeFalse
        $info.ModifiesSystem | Should -BeFalse
    }
}

Describe 'Périphériques en erreur' {
    It 'aucun : OK' {
        (Get-TKMatDeviceCheck -Devices @()).Status | Should -Be 'OK'
    }

    It 'pilote manquant : Attention, code expliqué en français' {
        $c = Get-TKMatDeviceCheck -Devices @(Get-PeripheriqueFactice)
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'Webcam \(code 28 : pilotes non installés\)'
        @($c.Data)[0].Signification | Should -Be 'pilotes non installés'
    }

    It 'seulement désactivé volontairement (22) : Info, pas une panne' {
        (Get-TKMatDeviceCheck -Devices @(Get-PeripheriqueFactice -Name 'Wi-Fi' -Code 22)).Status | Should -Be 'Info'
    }

    It 'non connecté (45) ou prêt pour le retrait (47) : ignorés' {
        (Get-TKMatDeviceCheck -Devices @((Get-PeripheriqueFactice -Code 45), (Get-PeripheriqueFactice -Code 47))).Status | Should -Be 'OK'
    }

    It 'code inconnu et nom absent : identifiant affiché, sans planter' {
        $c = Get-TKMatDeviceCheck -Devices @(Get-PeripheriqueFactice -Name '' -Code 99)
        $c.Status | Should -Be 'Attention'
        @($c.Data)[0].'Périphérique' | Should -Match '^\(sans nom\) USB'
        @($c.Data)[0].Signification | Should -Match 'non détaillée'
    }
}

Describe 'Batterie' {
    It 'poste fixe : Info' {
        (Get-TKMatBatteryCheck -IsLaptop $false).Status | Should -Be 'Info'
    }

    It 'usure OK, Attention, Critique selon les seuils' {
        (Get-TKMatBatteryCheck -IsLaptop $true -Battery ([pscustomobject]@{ Designed = 50000; Full = 48000 })).Status | Should -Be 'OK'
        $att = Get-TKThreshold -Name 'BatterieUsureAttentionPct'
        $crit = Get-TKThreshold -Name 'BatterieUsureCritiquePct'
        (Get-TKMatBatteryCheck -IsLaptop $true -Battery ([pscustomobject]@{ Designed = 100; Full = 100 - $att })).Status | Should -Be 'Attention'
        $c = Get-TKMatBatteryCheck -IsLaptop $true -Battery ([pscustomobject]@{ Designed = 50000; Full = 50000 * (100 - $crit) / 100 })
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match "usée à $crit %"
        ($c.Advice -join ' ') | Should -Match 'gonfle'
    }

    It 'capacités illisibles : non vérifié, avec powercfg /batteryreport en conseil' {
        $c = Get-TKMatBatteryCheck -IsLaptop $true -Battery $null
        $c.Status | Should -Be 'NonVerifie'
        ($c.Advice -join ' ') | Should -Match 'batteryreport'
    }
}

Describe 'BIOS' {
    It 'Info avec fabricant, version et date' {
        $c = Get-TKMatBiosCheck -Bios ([pscustomobject]@{ Manufacturer = 'Constructeur'; SMBIOSBIOSVersion = '1.20'; ReleaseDate = [datetime] '2021-06-18' })
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Be 'BIOS Constructeur, version 1.20, du 18/06/2021.'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKMatDevice { @() }
        Mock Get-TKMatFirmware { [pscustomobject]@{ Manufacturer = 'C'; SMBIOSBIOSVersion = '1'; ReleaseDate = Get-Date } }
        Mock Get-TKMatBattery { [pscustomobject]@{ Designed = 50000; Full = 49000 } }
    }

    It 'portable : batterie lue' {
        Mock Test-TKLaptop { $true }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKHardwareChecks))
        $r.Count | Should -Be 3
        ($r | Where-Object { $_.Id -eq 'materiel-batterie' }).Status | Should -Be 'OK'
    }

    It 'portable dont la batterie est illisible : non vérifié, sans erreur' {
        Mock Test-TKLaptop { $true }
        Mock Get-TKMatBattery { throw 'Classe non valide' }
        Mock Write-TKLog { }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKHardwareChecks))
        ($r | Where-Object { $_.Id -eq 'materiel-batterie' }).Status | Should -Be 'NonVerifie'
    }

    It 'poste fixe : batterie non interrogée' {
        Mock Test-TKLaptop { $false }
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKHardwareChecks))
        Should -Invoke Get-TKMatBattery -Times 0 -Exactly
    }
}

Describe 'Invoke-TKHardwareDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKHardwareDiagnostic -Report None | Should -Be 2
    }
}
