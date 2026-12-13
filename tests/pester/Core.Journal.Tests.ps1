# Tests du socle TechKnife : journal technique et journal d'intervention.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Write-TKLog' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        $script:FichierLog = Join-Path $script:Env.LogDir ('techknife-' + (Get-Date -Format 'yyyyMMdd') + '.log')
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
    }

    It 'écrit dans logs/techknife-AAAAMMJJ.log avec un horodatage ISO 8601 et le niveau' {
        Write-TKLog -Message 'Démarrage du diagnostic' -Level Info
        $script:FichierLog | Should -Exist
        $ligne = @(Get-Content -LiteralPath $script:FichierLog -Encoding UTF8)[-1]
        $ligne | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(Z|[+-]\d{2}:\d{2}) \[INFO\] Démarrage du diagnostic$'
    }

    It 'accepte les niveaux <Niveau>' -ForEach @(
        @{ Niveau = 'Info' }, @{ Niveau = 'Warning' }, @{ Niveau = 'Error' }, @{ Niveau = 'Success' }, @{ Niveau = 'Debug' }
    ) {
        Write-TKLog -Message "Niveau $Niveau" -Level $Niveau
        (Get-Content -LiteralPath $script:FichierLog -Raw -Encoding UTF8) | Should -Match ('\[' + $Niveau.ToUpperInvariant() + '\]')
    }

    It 'refuse un niveau inconnu' {
        { Write-TKLog -Message 'x' -Level 'Bavard' } | Should -Throw
    }

    It 'affiche via la fonction d''UI dédiée' {
        Write-TKLog -Message 'Visible' -Level Success
        Should -Invoke -ModuleName TechKnife.Core Write-TKConsole -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Visible' -and $Level -eq 'Success'
        }
    }

    It 'n''affiche rien avec -NoConsole' {
        Write-TKLog -Message 'Discret' -NoConsole
        Should -Invoke -ModuleName TechKnife.Core Write-TKConsole -Times 0 -Exactly
    }

    It 'ne plante jamais si le fichier ne peut pas être écrit' {
        # logs/ remplacé par un fichier : l'écriture du journal échoue réellement.
        Remove-Item -LiteralPath $script:Env.LogDir -Recurse -Force
        Set-Content -LiteralPath $script:Env.LogDir -Value 'occupé'
        { Write-TKLog -Message 'Perdu' -Level Error -ErrorAction Stop } | Should -Not -Throw
    }
}

Describe 'Write-TKIntervention' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        $script:Jsonl = Join-Path $script:Env.LogDir ('intervention-' + $script:Env.SessionId + '.jsonl')
    }

    It 'ajoute une ligne JSON par action dans intervention-<SessionId>.jsonl' {
        Write-TKIntervention -Action 'Lecture du système' -Cible 'Win32_OperatingSystem' -Type Consultation -Resultat 'OK' -Module 'Fiche système'
        Write-TKIntervention -Action 'Vidage du cache DNS' -Cible 'Client DNS' -Type Simulation -Resultat 'Non exécuté'
        $lignes = @(Get-Content -LiteralPath $script:Jsonl -Encoding UTF8)
        $lignes.Count | Should -Be 2
        $lignes | ForEach-Object { $_ | Should -Match '^\{.*\}$' }
    }

    It 'contient tous les champs attendus' {
        Write-TKIntervention -Action 'Lecture des disques' -Cible 'C:' -Type Consultation -Resultat '2 disques' -Module 'Fiche système'
        $entree = Get-Content -LiteralPath $script:Jsonl -Encoding UTF8 | Select-Object -First 1 | ConvertFrom-Json
        # Ligne brute : sous PowerShell 7, ConvertFrom-Json convertit l'horodatage en DateTime.
        $brute = Get-Content -LiteralPath $script:Jsonl -Encoding UTF8 | Select-Object -First 1
        $brute | Should -Match '"horodatage":"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(Z|[+-]\d{2}:\d{2})"'
        $entree.machine | Should -Be ([System.Environment]::MachineName)
        $entree.utilisateur | Should -Be ([System.Environment]::UserName)
        $entree.module | Should -Be 'Fiche système'
        $entree.action | Should -Be 'Lecture des disques'
        $entree.cible | Should -Be 'C:'
        $entree.type | Should -Be 'Consultation'
        $entree.resultat | Should -Be '2 disques'
    }

    It 'prend le module de TK_MODULE par défaut' {
        $ancien = $env:TK_MODULE
        $env:TK_MODULE = 'Module lancé'
        try {
            Write-TKIntervention -Action 'a' -Cible 'b' -Type Consultation -Resultat 'c'
        }
        finally {
            $env:TK_MODULE = $ancien
        }
        (Get-Content -LiteralPath $script:Jsonl -Encoding UTF8 | ConvertFrom-Json).module | Should -Be 'Module lancé'
    }

    It 'écrit en UTF-8 sans BOM' {
        Write-TKIntervention -Action 'Vérification' -Cible 'é' -Type Consultation -Resultat 'OK'
        $octets = [System.IO.File]::ReadAllBytes($script:Jsonl)
        ($octets[0] -eq 0xEF -and $octets[1] -eq 0xBB) | Should -BeFalse
    }

    It 'refuse un type inconnu' {
        { Write-TKIntervention -Action 'a' -Cible 'b' -Type 'Attaque' -Resultat 'c' } | Should -Throw
    }

    It 'ne plante pas si le fichier ne peut pas être écrit' {
        Remove-Item -LiteralPath $script:Env.LogDir -Recurse -Force
        Set-Content -LiteralPath $script:Env.LogDir -Value 'occupé'
        { Write-TKIntervention -Action 'a' -Cible 'b' -Type Consultation -Resultat 'c' -WarningAction SilentlyContinue } |
            Should -Not -Throw
    }
}

Describe 'Export-TKIntervention' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Write-TKIntervention -Action 'Lecture du système' -Cible 'OS' -Type Consultation -Resultat 'Windows 11' -Module 'Fiche'
        Write-TKIntervention -Action 'Vidage du cache DNS' -Cible 'Client DNS' -Type Modification -Resultat 'Cache vidé' -Module 'Réseau'
        Write-TKIntervention -Action 'Réinitialisation réseau' -Cible '<script>alert(1)</script>' -Type Simulation -Resultat 'Non exécuté' -Module 'Réseau'
    }

    It 'produit un résumé texte dans l''ordre consulté, modifié, simulé' {
        $fichier = Export-TKIntervention -SessionId $script:Env.SessionId -Format Txt
        $fichier.FullName | Should -Exist
        $fichier.Name | Should -Be ('intervention-' + $script:Env.SessionId + '.txt')
        $texte = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $iConsulte = $texte.IndexOf('Ce qui a été consulté')
        $iModifie = $texte.IndexOf('Ce qui a été modifié')
        $iSimule = $texte.IndexOf('Ce qui a été seulement simulé')
        $iConsulte | Should -BeGreaterThan -1
        $iModifie | Should -BeGreaterThan $iConsulte
        $iSimule | Should -BeGreaterThan $iModifie
        $texte.IndexOf('Lecture du système') | Should -BeGreaterThan $iConsulte
        $texte.IndexOf('Vidage du cache DNS') | Should -BeGreaterThan $iModifie
        $texte.IndexOf('Réinitialisation réseau') | Should -BeGreaterThan $iSimule
    }

    It 'produit un HTML autonome, sans script, avec les valeurs échappées' {
        $fichier = Export-TKIntervention -SessionId $script:Env.SessionId -Format Html
        $fichier.Extension | Should -Be '.html'
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Not -Match '<script'
        $html | Should -Match '&lt;script&gt;'
        $html | Should -Match '<style>'
        $html | Should -Not -Match '(src|href)="(https?:)?//'
        $html.IndexOf('Ce qui a été consulté') | Should -BeLessThan $html.IndexOf('Ce qui a été seulement simulé')
    }

    It 'indique « Rien » pour une catégorie vide' {
        $env2 = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        Write-TKIntervention -Action 'Lecture' -Cible 'OS' -Type Consultation -Resultat 'OK'
        $texte = Get-Content -LiteralPath (Export-TKIntervention -SessionId $env2.SessionId -Format Txt).FullName -Raw -Encoding UTF8
        $texte | Should -Match 'Rien\.'
    }

    It 'refuse un SessionId au format invalide' {
        { Export-TKIntervention -SessionId '..\..\Windows' -Format Txt } | Should -Throw
    }

    It 'renvoie une erreur si la session n''a pas de journal' {
        { Export-TKIntervention -SessionId '20000101-000000-abcdef' -Format Txt -ErrorAction Stop } | Should -Throw '*introuvable*'
    }
}
