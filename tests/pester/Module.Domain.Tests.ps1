# Tests du module « Domaine, heure et session » (modules/diagnostic/Get-TKDomainDiagnostic.ps1).
# Domaine d'exemple uniquement (corp.example.com) ; aucune commande réelle n'est lancée.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Chemin = Join-Path (Join-Path (Join-Path $script:Racine 'modules') 'diagnostic') 'Get-TKDomainDiagnostic.ps1'
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . $script:Chemin
    $script:Domaine = [pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' }
    $script:Groupe = [pscustomobject]@{ PartOfDomain = $false; Domain = 'WORKGROUP' }
}

Describe 'En-tête et sécurité' {
    It 'déclare un diagnostic Windows N1 en lecture seule' {
        $info = Get-TKModuleInfo -Path $script:Chemin
        $info.Category | Should -Be 'Diagnostic'
        $info.Level | Should -Be 'N1'
        $info.RequiresAdmin | Should -BeFalse
        $info.ModifiesSystem | Should -BeFalse
    }

    It 'n''utilise jamais -Repair ni d''option de réparation de nltest' {
        # Analyse du code (et non du texte d'aide) : appels réels de commandes.
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($script:Chemin, [ref] $null, [ref] $null)
        $appels = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true))
        $canal = @($appels | Where-Object { $_.GetCommandName() -eq 'Test-ComputerSecureChannel' })
        $canal.Count | Should -Be 1
        @($canal[0].CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] -and $_.ParameterName -like 'Rep*' }).Count | Should -Be 0
        @($appels | Where-Object { $_.GetCommandName() -eq 'nltest.exe' } | ForEach-Object { $_.Extent.Text }) -join ' ' | Should -Not -Match 'sc_reset|sc_change_pwd'
    }
}

Describe 'ConvertFrom-TKStripchart' {
    It 'lit le décalage (point ou virgule décimale)' {
        ConvertFrom-TKStripchart -Lines @('Suivi de time.example.com.', '23:07:47, -00.0385715s') | Should -Be -0.0385715
        ConvertFrom-TKStripchart -Lines @('08:00:01, +312,5000000s') | Should -Be 312.5
    }

    It 'renvoie $null sans mesure (erreur, source injoignable)' {
        ConvertFrom-TKStripchart -Lines @('23:07:47, error: 0x800705B4') | Should -BeNullOrEmpty
    }
}

Describe 'Domaine et canal sécurisé' {
    It 'hors domaine : Info' {
        (Get-TKDomMembershipCheck -Computer $script:Groupe).Status | Should -Be 'Info'
    }

    It 'canal valide OK, rompu Critique (avec conseil de ne pas sortir du domaine), non testé non vérifié' {
        (Get-TKDomMembershipCheck -Computer $script:Domaine -SecureChannel $true).Status | Should -Be 'OK'
        $c = Get-TKDomMembershipCheck -Computer $script:Domaine -SecureChannel $false
        $c.Status | Should -Be 'Critique'
        ($c.Advice -join ' ') | Should -Match 'Ne pas sortir le poste du domaine'
        (Get-TKDomMembershipCheck -Computer $script:Domaine -SecureChannel $null -ErrorText 'serveur injoignable').Finding | Should -Match 'serveur injoignable'
    }
}

Describe 'Décalage d''heure' {
    It 'hors domaine sans source réseau : Info' {
        (Get-TKDomTimeCheck -Source 'aucune' -OffsetSeconds $null -PartOfDomain $false).Status | Should -Be 'Info'
    }

    It 'OK, Attention puis Critique (Kerberos au-delà de 5 minutes), quel que soit le signe' {
        (Get-TKDomTimeCheck -Source 'time.example.com' -OffsetSeconds 2 -PartOfDomain $false).Status | Should -Be 'OK'
        (Get-TKDomTimeCheck -Source 'domaine' -OffsetSeconds (-1 * (Get-TKThreshold -Name 'DecalageHeureAttentionSec')) -PartOfDomain $true).Status | Should -Be 'Attention'
        $c = Get-TKDomTimeCheck -Source 'domaine' -OffsetSeconds (Get-TKThreshold -Name 'DecalageHeureCritiqueSec') -PartOfDomain $true
        $c.Status | Should -Be 'Critique'
        $c.Explanation | Should -Match 'Kerberos'
    }

    It 'source muette : non vérifié' {
        (Get-TKDomTimeCheck -Source 'domaine' -OffsetSeconds $null -PartOfDomain $true).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Stratégies de groupe' {
    It 'hors domaine Info ; récente OK ; ancienne Attention ; illisible non vérifié' {
        (Get-TKDomPolicyCheck -PartOfDomain $false).Status | Should -Be 'Info'
        (Get-TKDomPolicyCheck -PartOfDomain $true -LastApplied (Get-Date).AddHours(-2)).Status | Should -Be 'OK'
        (Get-TKDomPolicyCheck -PartOfDomain $true -LastApplied (Get-Date).AddDays(-(Get-TKThreshold -Name 'StrategiesAttentionJours'))).Status | Should -Be 'Attention'
        (Get-TKDomPolicyCheck -PartOfDomain $true -LastApplied $null).Status | Should -Be 'NonVerifie'
    }
}

Describe 'Lecteurs réseau et profil' {
    It 'aucun lecteur : Info ; connectés : OK ; indisponible : Attention' {
        (Get-TKDomDriveCheck -Drives @()).Status | Should -Be 'Info'
        $ok = [pscustomobject]@{ LocalName = 'S:'; RemoteName = '\\srv.example.com\commun'; ConnectionState = 'Connected'; Status = 'OK' }
        (Get-TKDomDriveCheck -Drives @($ok)).Status | Should -Be 'OK'
        $ko = [pscustomobject]@{ LocalName = 'P:'; RemoteName = '\\srv.example.com\perso'; ConnectionState = 'Disconnected'; Status = 'Unavailable' }
        $c = Get-TKDomDriveCheck -Drives @($ok, $ko)
        $c.Status | Should -Be 'Attention'
        $c.Finding | Should -Match 'P: '
        $c.Finding | Should -Not -Match 'S: '
    }

    It 'profil normal OK ; temporaire (statut 1 ou dossier TEMP) ou endommagé (8) Critique' {
        (Get-TKDomProfileCheck -UserProfile ([pscustomobject]@{ LocalPath = 'C:\Users\exemple'; Status = 0 })).Status | Should -Be 'OK'
        (Get-TKDomProfileCheck -UserProfile ([pscustomobject]@{ LocalPath = 'C:\Users\exemple'; Status = 1 })).Status | Should -Be 'Critique'
        (Get-TKDomProfileCheck -UserProfile ([pscustomobject]@{ LocalPath = 'C:\Users\TEMP'; Status = 0 })).Status | Should -Be 'Critique'
        (Get-TKDomProfileCheck -UserProfile ([pscustomobject]@{ LocalPath = 'C:\Users\exemple'; Status = 8 })).Status | Should -Be 'Critique'
    }
}

Describe 'Définitions avec Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock Get-TKDomainMembership { $script:Domaine }
        Mock Test-TKDomSecureChannel { $true }
        Mock Get-TKTimeSource { 'domaine' }
        Mock -ModuleName TechKnife.Core Get-TKTimeStripchart { @('10:00:00, +00.5000000s') }
        Mock Get-TKLastPolicyDate { (Get-Date).AddHours(-1) }
        Mock Get-TKDomNetworkDrive { @() }
        Mock Get-TKDomCurrentProfile { [pscustomobject]@{ LocalPath = 'C:\Users\exemple'; Status = 0 } }
    }

    It 'poste au domaine sain : cinq vérifications, aucune alerte' {
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKDomainChecks))
        $r.Count | Should -Be 5
        @($r | Where-Object { 'Critique', 'Attention', 'NonVerifie' -contains $_.Status }).Count | Should -Be 0
    }

    It 'mesure l''heure contre le domaine quand le poste en est membre' {
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKDomainChecks))
        Should -Invoke -ModuleName TechKnife.Core Get-TKTimeStripchart -Times 1 -Exactly -ParameterFilter { $Target -eq 'corp.example.com' }
    }

    It 'hors domaine : pas de test du canal, heure mesurée contre la source NTP' {
        Mock Get-TKDomainMembership { $script:Groupe }
        Mock Get-TKTimeSource { 'time.example.com' }
        $null = @(Invoke-TKChecks -NoProgress -Checks (Get-TKDomainChecks))
        Should -Invoke Test-TKDomSecureChannel -Times 0 -Exactly
        Should -Invoke Get-TKLastPolicyDate -Times 0 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Get-TKTimeStripchart -Times 1 -Exactly -ParameterFilter { $Target -eq 'time.example.com' }
    }

    It 'test du canal en erreur : non vérifié avec la raison' {
        Mock Test-TKDomSecureChannel { throw 'Contrôleur de domaine injoignable' }
        $r = @(Invoke-TKChecks -NoProgress -Checks (Get-TKDomainChecks))
        $c = $r | Where-Object { $_.Id -eq 'domaine-canal-securise' }
        $c.Status | Should -Be 'NonVerifie'
        $c.Finding | Should -Match 'injoignable'
    }
}

Describe 'Invoke-TKDomainDiagnostic' {
    It 'renvoie 2 hors Windows' {
        Mock Test-TKIsWindows { $false }
        Mock Write-TKLog { }
        Invoke-TKDomainDiagnostic -Report None | Should -Be 2
    }
}
