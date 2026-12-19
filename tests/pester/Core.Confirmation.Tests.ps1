# Tests du socle TechKnife : confirmation et exécution protégée par la simulation.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force

    # Commande témoin : prouve qu'un script a été (ou n'a pas été) exécuté.
    function Invoke-Sonde {
        param([string] $Valeur)
        return $Valeur
    }

    function Get-EntreesIntervention {
        param($Environnement)
        $fichier = Join-Path $Environnement.LogDir ('intervention-' + $Environnement.SessionId + '.jsonl')
        if (-not (Test-Path -LiteralPath $fichier)) {
            return @()
        }
        return @(Get-Content -LiteralPath $fichier -Encoding UTF8 | ForEach-Object { $_ | ConvertFrom-Json })
    }
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Confirm-TKAction' {
    BeforeEach {
        $null = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Test-TKInteractive { $true }
    }

    It 'accepte « <Reponse> »' -ForEach @(
        @{ Reponse = 'o' }, @{ Reponse = 'O' }, @{ Reponse = 'oui' }, @{ Reponse = 'OUI' },
        @{ Reponse = 'y' }, @{ Reponse = 'Yes' }, @{ Reponse = ' oui ' }
    ) {
        Mock -ModuleName TechKnife.Core Read-TKHost { $Reponse }
        Confirm-TKAction -Message 'Vider le cache DNS ?' | Should -BeTrue
    }

    It 'refuse « <Reponse> »' -ForEach @(
        @{ Reponse = 'n' }, @{ Reponse = 'non' }, @{ Reponse = '' }, @{ Reponse = 'ouais' }, @{ Reponse = 'q' }
    ) {
        Mock -ModuleName TechKnife.Core Read-TKHost { $Reponse }
        Confirm-TKAction -Message 'Vider le cache DNS ?' | Should -BeFalse
    }

    It 'renvoie $true avec -Force sans rien demander' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        Confirm-TKAction -Message 'x' -Force | Should -BeTrue
        Should -Invoke -ModuleName TechKnife.Core Read-TKHost -Times 0 -Exactly
    }

    It 'renvoie $false en session non interactive sans rien demander' {
        Mock -ModuleName TechKnife.Core Test-TKInteractive { $false }
        Mock -ModuleName TechKnife.Core Read-TKHost { 'o' }
        Confirm-TKAction -Message 'x' | Should -BeFalse
        Should -Invoke -ModuleName TechKnife.Core Read-TKHost -Times 0 -Exactly
    }

    It 'renvoie $true avec -Force même en session non interactive' {
        Mock -ModuleName TechKnife.Core Test-TKInteractive { $false }
        Confirm-TKAction -Message 'x' -Force | Should -BeTrue
    }
}

Describe 'Test-TKInteractive' {
    It 'renvoie un booléen' {
        Test-TKInteractive | Should -BeOfType [bool]
    }
}

Describe 'Invoke-TKAction' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Test-TKInteractive { $true }
        Mock Invoke-Sonde { 'exécuté' }
    }

    It 'en simulation, n''exécute jamais le script et journalise « Simulation »' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'o' }
        $resultat = Invoke-TKAction -Description 'Vider le cache DNS' -Cible 'Client DNS' -ScriptBlock { Invoke-Sonde -Valeur 'x' } -DryRun
        Should -Invoke Invoke-Sonde -Times 0 -Exactly
        Should -Invoke -ModuleName TechKnife.Core Read-TKHost -Times 0 -Exactly
        $resultat.Executed | Should -BeFalse
        $resultat.Description | Should -Be 'Vider le cache DNS'
        $entrees = @(Get-EntreesIntervention $script:Env)
        $entrees.Count | Should -Be 1
        $entrees[0].type | Should -Be 'Simulation'
        $entrees[0].action | Should -Be 'Vider le cache DNS'
        $entrees[0].cible | Should -Be 'Client DNS'
    }

    It 'en simulation, n''exécute pas le script même avec -Force' {
        Invoke-TKAction -Description 'd' -ScriptBlock { Invoke-Sonde } -DryRun -Force | Out-Null
        Should -Invoke Invoke-Sonde -Times 0 -Exactly
    }

    It 'n''exécute rien si l''utilisateur refuse' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        $resultat = Invoke-TKAction -Description 'Vider le cache DNS' -ScriptBlock { Invoke-Sonde }
        Should -Invoke Invoke-Sonde -Times 0 -Exactly
        $resultat.Executed | Should -BeFalse
        $resultat.Success | Should -BeFalse
        $resultat.Error | Should -Match 'annulé'
        @(Get-EntreesIntervention $script:Env | Where-Object { $_.type -eq 'Modification' }).Count | Should -Be 0
    }

    It 'exécute après confirmation et journalise « Modification »' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'oui' }
        $resultat = Invoke-TKAction -Description 'Vider le cache DNS' -Cible 'Client DNS' -ScriptBlock { Invoke-Sonde }
        Should -Invoke Invoke-Sonde -Times 1 -Exactly
        $resultat.Executed | Should -BeTrue
        $resultat.Success | Should -BeTrue
        $resultat.Error | Should -BeNullOrEmpty
        $entrees = @(Get-EntreesIntervention $script:Env)
        $entrees[-1].type | Should -Be 'Modification'
        $entrees[-1].resultat | Should -Be 'Réussi'
    }

    It 'exécute sans demander avec -Force' {
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        (Invoke-TKAction -Description 'd' -ScriptBlock { Invoke-Sonde } -Force).Executed | Should -BeTrue
        Should -Invoke Invoke-Sonde -Times 1 -Exactly
    }

    It 'attrape une exception du script et la journalise' {
        $resultat = Invoke-TKAction -Description 'Action qui échoue' -ScriptBlock { throw 'Service introuvable' } -Force
        $resultat.Executed | Should -BeTrue
        $resultat.Success | Should -BeFalse
        $resultat.Error | Should -Be 'Service introuvable'
        $entrees = @(Get-EntreesIntervention $script:Env)
        $entrees[-1].type | Should -Be 'Modification'
        $entrees[-1].resultat | Should -BeLike 'Échec*Service introuvable*'
    }

    It 'attrape aussi une erreur non bloquante du script' {
        $resultat = Invoke-TKAction -Description 'd' -ScriptBlock { Write-Error 'Accès refusé' } -Force
        $resultat.Success | Should -BeFalse
        $resultat.Error | Should -Be 'Accès refusé'
    }

    It 'renvoie un objet Description, Executed, Success, Status, Error, Summary, Detail' {
        $resultat = Invoke-TKAction -Description 'd' -ScriptBlock { } -DryRun
        @($resultat.PSObject.Properties.Name) | Should -Be @('Description', 'Executed', 'Success', 'Status', 'Error', 'Summary', 'Detail')
    }

    It 'statut : Simulé, Annulé, Réussi, Échec' {
        (Invoke-TKAction -Description 'd' -ScriptBlock { } -DryRun).Status | Should -Be 'Simulé'
        Mock -ModuleName TechKnife.Core Read-TKHost { 'n' }
        (Invoke-TKAction -Description 'd' -ScriptBlock { }).Status | Should -Be 'Annulé'
        (Invoke-TKAction -Description 'd' -ScriptBlock { } -Force).Status | Should -Be 'Réussi'
        (Invoke-TKAction -Description 'd' -ScriptBlock { throw 'panne' } -Force).Status | Should -Be 'Échec'
    }

    It 'réussite partielle : statut Partiel avec le détail, la suite reste possible, journal et résumé client le disent' {
        $resultat = Invoke-TKAction -Description 'Réinitialiser IP' -Cible 'Pile IP' -Force -ScriptBlock {
            [pscustomobject]@{ Resume = 'réinitialisé en partie'; Partiel = 'une clé protégée du Registre a été refusée' }
        }
        $resultat.Executed | Should -BeTrue
        $resultat.Success | Should -BeTrue
        $resultat.Status | Should -Be 'Partiel'
        $resultat.Summary | Should -Be 'réinitialisé en partie'
        $resultat.Detail | Should -Be 'une clé protégée du Registre a été refusée'
        $entree = @(Get-EntreesIntervention $script:Env)[-1]
        $entree.type | Should -Be 'Modification'
        $entree.resultat | Should -Be 'Réussite partielle : réinitialisé en partie - non fait : une clé protégée du Registre a été refusée'
        foreach ($format in 'Txt', 'Html') {
            $fichier = Export-TKIntervention -SessionId $script:Env.SessionId -Format $format
            $texte = [System.Net.WebUtility]::HtmlDecode([System.IO.File]::ReadAllText($fichier.FullName))
            $texte | Should -Match 'Réussite partielle.*non fait : une clé protégée'
            $texte | Should -Match 'Attention : 1 action\(s\) n''ont réussi qu''en partie'
        }
    }
}
