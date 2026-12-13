# Tests du module « Impression » (modules/diagnostic/Get-TKPrinterDiagnostic.ps1).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKPrinterDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin

    function Get-ImprimanteFactice {
        param([string] $Name = 'Imprimante Accueil', [bool] $Default = $false, [bool] $Offline = $false, [string] $Port = 'IP_192.0.2.50')
        [pscustomobject]@{ Name = $Name; Default = $Default; WorkOffline = $Offline; PortName = $Port; Network = $false }
    }
    function Get-TravailFactice {
        param([int] $MinutesAvant = 2, [string] $Etat = '')
        [pscustomobject]@{ Name = 'Imprimante Accueil, 12'; Document = 'Facture.pdf'; TimeSubmitted = (Get-Date).AddMinutes(-$MinutesAvant); JobStatus = $Etat }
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

Describe 'Spouleur' {
    It 'en marche OK ; arrêté ou introuvable Critique' {
        (Get-TKImpSpoolerCheck -Service ([pscustomobject]@{ State = 'Running'; StartMode = 'Auto'; ExitCode = 0 })).Status | Should -Be 'OK'
        $c = Get-TKImpSpoolerCheck -Service ([pscustomobject]@{ State = 'Stopped'; StartMode = 'Auto'; ExitCode = 1067 })
        $c.Status | Should -Be 'Critique'
        $c.Finding | Should -Match '1067'
        (Get-TKImpSpoolerCheck -Service $null).Status | Should -Be 'Critique'
    }

    It 'désactivé : conseil adapté (désactivation parfois volontaire)' {
        $c = Get-TKImpSpoolerCheck -Service ([pscustomobject]@{ State = 'Stopped'; StartMode = 'Disabled'; ExitCode = 0 })
        ($c.Advice -join ' ') | Should -Match 'volontairement'
    }
}

Describe 'Travaux bloqués' {
    It 'file vide OK ; travail récent Info ; ancien ou en erreur Attention' {
        (Get-TKImpJobCheck -Jobs @()).Status | Should -Be 'OK'
        (Get-TKImpJobCheck -Jobs @(Get-TravailFactice)).Status | Should -Be 'Info'
        $ancien = Get-TravailFactice -MinutesAvant ((Get-TKThreshold -Name 'ImpressionTravailAncienMinutes') + 5)
        $c = Get-TKImpJobCheck -Jobs @($ancien)
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'Imprimante Accueil'
        (Get-TKImpJobCheck -Jobs @(Get-TravailFactice -Etat 'Error')).Status | Should -Be 'Attention'
    }
}

Describe 'Imprimante par défaut' {
    It 'en ligne OK ; hors connexion Attention ; aucune Info ; logicielle (PDF) Info' {
        (Get-TKImpDefaultCheck -Printers @(Get-ImprimanteFactice -Default $true)).Status | Should -Be 'OK'
        (Get-TKImpDefaultCheck -Printers @(Get-ImprimanteFactice -Default $true -Offline $true)).Status | Should -Be 'Attention'
        (Get-TKImpDefaultCheck -Printers @(Get-ImprimanteFactice)).Status | Should -Be 'Info'
        $c = Get-TKImpDefaultCheck -Printers @(Get-ImprimanteFactice -Name 'Microsoft Print to PDF' -Default $true -Port 'PORTPROMPT:')
        $c.Status | Should -Be 'Info'
        $c.Finding | Should -Match 'logicielle'
    }
}

Describe 'Imprimantes et ports' {
    It 'donne l''adresse des imprimantes TCP/IP et ignore les imprimantes logicielles' {
        $imprimantes = @((Get-ImprimanteFactice), (Get-ImprimanteFactice -Name 'Fax' -Port 'SHRFAX:'), (Get-ImprimanteFactice -Name 'Bureau' -Port 'WSD-0001'))
        $ports = @([pscustomobject]@{ Name = 'IP_192.0.2.50'; HostAddress = '192.0.2.50'; PortNumber = 9100 })
        $c = Get-TKImpListCheck -Printers $imprimantes -TcpPorts $ports
        $c.Status | Should -Be 'Info'
        @($c.Data).Count | Should -Be 2
        @($c.Data)[0].Adresse | Should -Be '192.0.2.50:9100'
        @($c.Data)[1].Type | Should -Match 'WSD'
    }

    It 'seulement des imprimantes logicielles : Info' {
        (Get-TKImpListCheck -Printers @(Get-ImprimanteFactice -Name 'Microsoft Print to PDF' -Port 'PORTPROMPT:')).Finding | Should -Match 'Aucune imprimante physique'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKImpSpooler { [pscustomobject]@{ State = 'Running'; StartMode = 'Auto'; ExitCode = 0 } }
        Mock Get-TKImpPrinter { Get-ImprimanteFactice -Default $true }
        Mock Get-TKImpJob { @() }
        Mock Get-TKImpTcpPort { @() }
    }

    It 'quatre vérifications sans alerte sur un poste sain' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKPrinterChecks))
        $r.Count | Should -Be 4
        @($r | Where-Object { 'Critique', 'Attention', 'NonVerifie' -contains $_.Status }).Count | Should -Be 0
    }

    It 'files illisibles : seule cette vérification est non vérifiée' {
        Mock Get-TKImpJob { throw 'RPC indisponible' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKPrinterChecks))
        @($r | Where-Object { $_.Status -eq 'NonVerifie' }).Id | Should -Be 'impression-travaux-bloques'
    }
}

Describe 'Invoke-TKPrinterDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKPrinterDiagnostic -Report None | Should -Be 2
    }
}
