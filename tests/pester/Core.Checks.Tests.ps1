# Tests du moteur de vérifications (core/TechKnife.Checks.ps1, chargé par TechKnife.Core).

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'New-TKCheck' {
    It 'crée une vérification au format commun' {
        $c = New-TKCheck -Id 'disque-c' -Category 'Stockage' -Name 'Espace sur C:' -Status Attention `
            -Finding 'Le disque C: est plein à 85 %.' -Explanation 'Windows ralentit.' -Advice 'Vider la corbeille.', 'Escalader en N2.' `
            -Data @{ Libre = '15 %' } -Reference 'https://learn.microsoft.com/'
        $c.PSObject.TypeNames | Should -Contain 'TechKnife.Check'
        $c.Id | Should -Be 'disque-c'
        $c.Status | Should -Be 'Attention'
        @($c.Advice).Count | Should -Be 2
        $c.Data.Libre | Should -Be '15 %'
    }

    It 'refuse un statut inconnu' {
        { New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status 'Bof' -Finding 'f' } | Should -Throw
    }

    It 'exige un constat' {
        { New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status OK -Finding '' } | Should -Throw
    }

    It 'accepte les cinq statuts' {
        foreach ($s in 'OK', 'Info', 'Attention', 'Critique', 'NonVerifie') {
            (New-TKCheck -Id 'x' -Category 'c' -Name 'n' -Status $s -Finding 'f').Status | Should -Be $s
        }
    }
}

Describe 'Invoke-TKChecks' {
    BeforeEach {
        Mock -ModuleName TechKnife.Core Write-TKIntervention { }
        Mock -ModuleName TechKnife.Core Write-TKLog { }
    }

    It 'exécute chaque vérification et renvoie leurs résultats dans l''ordre' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @(
                { New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status OK -Finding 'a ok' },
                { New-TKCheck -Id 'b' -Category 'c' -Name 'B' -Status Critique -Finding 'b ko' }
            ))
        $r.Count | Should -Be 2
        $r[0].Id | Should -Be 'a'
        $r[1].Status | Should -Be 'Critique'
    }

    It 'isole une vérification qui plante : NonVerifie avec la raison, les autres continuent' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @(
                @{ Id = 'plante'; Category = 'Système'; Name = 'Plante'; Script = { throw 'Classe WMI absente' } },
                { New-TKCheck -Id 'b' -Category 'c' -Name 'B' -Status OK -Finding 'b ok' }
            ))
        $r.Count | Should -Be 2
        $r[0].Id | Should -Be 'plante'
        $r[0].Status | Should -Be 'NonVerifie'
        $r[0].Finding | Should -BeLike '*Classe WMI absente*'
        $r[1].Status | Should -Be 'OK'
    }

    It 'transforme une erreur non bloquante sans résultat en NonVerifie (jamais d''erreur rouge)' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @(
                @{ Id = 'nb'; Category = 'c'; Name = 'NB'; Script = { Write-Error -Message 'Accès refusé' } }
            ) -ErrorAction Stop)
        $r[0].Status | Should -Be 'NonVerifie'
        $r[0].Finding | Should -BeLike '*Accès refusé*'
    }

    It 'garde les résultats d''une vérification malgré une erreur non bloquante' {
        # Préférence par défaut d'un module (Invoke-Tests.ps1 impose Stop au fichier de test).
        $ErrorActionPreference = 'Continue'
        $r = @(Invoke-TKChecks -NoProgress -Checks @(
                { Write-Error -Message 'bruit'; New-TKCheck -Id 'ok' -Category 'c' -Name 'n' -Status OK -Finding 'f' }
            ))
        $r.Count | Should -Be 1
        $r[0].Status | Should -Be 'OK'
    }

    It 'signale un résultat invalide comme NonVerifie' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @(@{ Id = 'inv'; Category = 'c'; Name = 'Inv'; Script = { 'texte' } }))
        $r[0].Status | Should -Be 'NonVerifie'
    }

    It 'transmet Arguments à la vérification (sans fermeture lexicale)' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @(
                @{ Id = 'arg'; Category = 'c'; Name = 'Arg'; Arguments = @('valeur', 3); Script = {
                        param($Texte, $Nombre)
                        New-TKCheck -Id 'arg' -Category 'c' -Name 'Arg' -Status OK -Finding ($Texte + $Nombre)
                    }
                }))
        $r[0].Finding | Should -Be 'valeur3'
    }

    It 'accepte plusieurs vérifications renvoyées par un même bloc' {
        $r = @(Invoke-TKChecks -NoProgress -Checks @({
                    New-TKCheck -Id 'c1' -Category 'c' -Name 'n' -Status OK -Finding 'f'
                    New-TKCheck -Id 'c2' -Category 'c' -Name 'n' -Status Info -Finding 'f'
                }))
        $r.Count | Should -Be 2
    }

    It 'inscrit chaque vérification au journal d''intervention comme Consultation' {
        $null = Invoke-TKChecks -NoProgress -Checks @(
            { New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status OK -Finding 'a ok' },
            @{ Id = 'p'; Category = 'c'; Name = 'P'; Script = { throw 'x' } }
        )
        Should -Invoke -ModuleName TechKnife.Core Write-TKIntervention -Times 2 -Exactly -ParameterFilter { $Type -eq 'Consultation' }
    }
}

Describe 'Rendu console' {
    BeforeAll {
        $script:Exemple = @(
            (New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status OK -Finding 'Tout va bien.'),
            (New-TKCheck -Id 'b' -Category 'c' -Name 'B' -Status Attention -Finding 'À surveiller.'),
            (New-TKCheck -Id 'c' -Category 'c' -Name 'C' -Status Critique -Finding 'Grave.' -Explanation 'Pourquoi.' -Advice 'Étape 1.', 'Étape 2.'),
            (New-TKCheck -Id 'd' -Category 'c' -Name 'D' -Status Info -Finding 'Pour info.'),
            (New-TKCheck -Id 'e' -Category 'c' -Name 'E' -Status NonVerifie -Finding 'Droits administrateur requis.')
        )
    }

    It 'affiche une pastille ASCII par statut' {
        (Format-TKCheckLine -Check $script:Exemple[0]) | Should -Be '[ OK ] Tout va bien.'
        (Format-TKCheckLine -Check $script:Exemple[1]) | Should -Be '[ ! ]  À surveiller.'
        (Format-TKCheckLine -Check $script:Exemple[2]) | Should -Be '[ X ]  Grave.'
        (Format-TKCheckLine -Check $script:Exemple[3]) | Should -Be '[ i ]  Pour info.'
        (Format-TKCheckLine -Check $script:Exemple[4]) | Should -Be '[ ? ]  Droits administrateur requis.'
    }

    It 'résume les statuts sur une ligne' {
        Format-TKCheckSummary -Checks $script:Exemple |
            Should -Be '1 OK · 1 à surveiller · 1 critique · 1 non vérifiée · 1 info'
    }

    It 'détaille explication et conseils numérotés' {
        $lignes = @(Format-TKCheckDetail -Check $script:Exemple[2])
        $lignes | Should -Contain '       Pourquoi : Pourquoi.'
        $lignes | Should -Contain '       1. Étape 1.'
        $lignes | Should -Contain '       2. Étape 2.'
    }

    It 'désactive la couleur avec NO_COLOR' {
        $ancien = $env:NO_COLOR
        $env:NO_COLOR = '1'
        try {
            Test-TKColor | Should -BeFalse
        }
        finally {
            $env:NO_COLOR = $ancien
        }
    }
}

Describe 'Seuils' {
    It 'lit un seuil de config/seuils.psd1' {
        Get-TKThreshold -Name 'DisqueLibreCritiquePct' | Should -BeOfType [int]
    }

    It 'lève une erreur claire pour un seuil inconnu sans valeur par défaut' {
        { Get-TKThreshold -Name 'SeuilInexistant' } | Should -Throw '*SeuilInexistant*'
    }

    It 'renvoie la valeur par défaut d''un seuil inconnu' {
        Get-TKThreshold -Name 'SeuilInexistant' -Default 7 | Should -Be 7
    }

    It 'seuils.psd1 et seuils.conf définissent les mêmes seuils avec les mêmes valeurs' {
        $psd = Import-PowerShellDataFile -Path (Join-Path (Join-Path $script:Racine 'config') 'seuils.psd1')
        $conf = @{}
        foreach ($ligne in Get-Content -LiteralPath (Join-Path (Join-Path $script:Racine 'config') 'seuils.conf') -Encoding UTF8) {
            if ($ligne -match '^\s*([A-Za-z0-9]+)=(\d+)\s*$') {
                $conf[$Matches[1]] = [int] $Matches[2]
            }
        }
        @($psd.Keys | Sort-Object) | Should -Be @($conf.Keys | Sort-Object)
        foreach ($cle in $psd.Keys) {
            $conf[$cle] | Should -Be $psd[$cle] -Because $cle
        }
    }
}

Describe 'New-TKReport -Checks' {
    BeforeAll {
        $script:Sortie = Join-Path $TestDrive 'rapports'
        $script:Checks = @(
            (New-TKCheck -Id 'ok1' -Category 'Système' -Name 'Démarrage' -Status OK -Finding 'Redémarré récemment.'),
            (New-TKCheck -Id 'att1' -Category 'Stockage' -Name 'Disque D:' -Status Attention -Finding 'D: plein à 85 %.' `
                    -Explanation 'Peu de place.' -Advice 'Faire du tri.'),
            (New-TKCheck -Id 'crit1' -Category 'Stockage' -Name 'Disque C:' -Status Critique -Finding 'C: <plein> à 97 %.' `
                    -Explanation 'Windows ne peut plus se mettre à jour.' -Advice 'Vider TEMP.', 'Escalader en N2.'),
            (New-TKCheck -Id 'nv1' -Category 'Sécurité' -Name 'BitLocker' -Status NonVerifie -Finding 'Droits administrateur requis.')
        )
    }

    It 'HTML : résumé pour le dirigeant en tête, puis critiques, puis à surveiller, puis détail ; valeurs échappées' {
        $f = New-TKReport -Title 'Bilan de test' -Checks $script:Checks -Format Html -OutputDirectory $script:Sortie
        $html = [System.IO.File]::ReadAllText($f.FullName)
        $html | Should -Match 'class="dirigeant"'
        $html | Should -Match '1 point critique et 1 point à surveiller'
        $iDir = $html.IndexOf('class="dirigeant"')
        $iCrit = $html.IndexOf('Points critiques')
        $iAtt = $html.IndexOf('Points à surveiller')
        $iDet = $html.IndexOf('Détail des vérifications')
        ($iDir -lt $iCrit -and $iCrit -lt $iAtt -and $iAtt -lt $iDet) | Should -BeTrue
        # HtmlEncode transforme aussi les accents en entités : comparaison sur le texte décodé.
        $html | Should -Match 'C: &lt;plein&gt; '
        $html | Should -Not -Match '<plein>'
        [System.Net.WebUtility]::HtmlDecode($html) | Should -Match 'C: <plein> à 97 %'
        $html | Should -Match 'NON VÉRIFIÉ'
        $html | Should -Match '<ol><li>Vider TEMP.</li><li>Escalader en N2.</li></ol>'
    }

    It 'texte : même ordre et conseils numérotés' {
        $f = New-TKReport -Title 'Bilan de test texte' -Checks $script:Checks -Format Txt -OutputDirectory $script:Sortie
        $txt = [System.IO.File]::ReadAllText($f.FullName)
        $txt | Should -Match 'Résumé : Sur 4 points vérifiés : 1 point critique et 1 point à surveiller'
        $txt.IndexOf('POINTS CRITIQUES') | Should -BeLessThan $txt.IndexOf('POINTS À SURVEILLER')
        $txt | Should -Match '1\. Vider TEMP\.'
    }

    It 'plusieurs modules (bilan rapide) : colonne Module dans le détail ; un seul module : pas de colonne' {
        $a = New-TKCheck -Id 'm1' -Category 'Réseau' -Name 'Passerelle' -Status OK -Finding 'Répond.'
        $a.Module = 'Réseau approfondi'
        $b = New-TKCheck -Id 'm2' -Category 'Stockage' -Name 'Espace' -Status OK -Finding 'Suffisant.'
        $b.Module = 'Stockage et santé des disques'
        $f = New-TKReport -Title 'Bilan multi' -Checks @($a, $b) -Format Both -OutputDirectory $script:Sortie
        $html = [System.IO.File]::ReadAllText(($f | Where-Object { $_.Extension -eq '.html' }).FullName)
        $html | Should -Match '<th>Module</th>'
        [System.Net.WebUtility]::HtmlDecode($html) | Should -Match '<td>Stockage et santé des disques</td>'
        $txt = [System.IO.File]::ReadAllText(($f | Where-Object { $_.Extension -eq '.txt' }).FullName)
        $txt | Should -Match 'Suffisant\. \(Stockage et santé des disques - Stockage\)'
        $f = New-TKReport -Title 'Bilan simple' -Checks @($a) -Format Html -OutputDirectory $script:Sortie
        [System.IO.File]::ReadAllText($f.FullName) | Should -Not -Match '<th>Module</th>'
    }

    It 'résumé rassurant quand tout est OK' {
        $f = New-TKReport -Title 'Tout va bien' -Checks @($script:Checks[0]) -Format Txt -OutputDirectory $script:Sortie
        [System.IO.File]::ReadAllText($f.FullName) | Should -Match 'aucun point critique ni à surveiller'
    }
}

Describe 'Résultats d''un module (fichier JSON)' {
    It 'enregistre puis relit les vérifications d''un module' {
        $dossier = Join-Path $TestDrive 'logs'
        $null = New-Item -ItemType Directory -Path $dossier -Force
        $checks = @((New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status Critique -Finding 'f' -Advice 'x', 'y'))
        $fichier = Save-TKCheckResults -Checks $checks -ModuleId 'Get-TKTest' -Title 'Test' -SessionId '20261213-101500-abc123' -LogDir $dossier -ReportPaths @('C:\r.html')
        Test-Path -LiteralPath $fichier | Should -BeTrue
        $lu = Read-TKCheckResults -Path $fichier
        $lu.ModuleId | Should -Be 'Get-TKTest'
        $lu.Reports | Should -Be @('C:\r.html')
        @($lu.Checks)[0].Status | Should -Be 'Critique'
        @(@($lu.Checks)[0].Advice).Count | Should -Be 2
    }
}

Describe 'Lien vers une correction (Remediation)' {
    It 'New-TKCheck garde le module de correction ; vide par défaut' {
        (New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status Critique -Finding 'f' -Remediation 'Clear-TKTest').Remediation | Should -Be 'Clear-TKTest'
        (New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status OK -Finding 'f').Remediation | Should -Be ''
    }

    It 'la correction survit à l''enregistrement ; un ancien fichier sans ce champ se relit' {
        $dossier = Join-Path $TestDrive 'logs-correction'
        $null = New-Item -ItemType Directory -Path $dossier -Force
        $c = New-TKCheck -Id 'a' -Category 'c' -Name 'A' -Status Critique -Finding 'f' -Remediation 'Clear-TKTest'
        $fichier = Save-TKCheckResults -Checks @($c) -ModuleId 'M' -Title 'T' -SessionId 's1' -LogDir $dossier
        @((Read-TKCheckResults -Path $fichier).Checks)[0].Remediation | Should -Be 'Clear-TKTest'
        $ancien = Join-Path $dossier 'ancien.json'
        [System.IO.File]::WriteAllText($ancien, '{"ModuleId":"M","Title":"T","Reports":[],"Checks":[{"Id":"a","Category":"c","Name":"A","Status":"OK","Finding":"f","Explanation":"","Advice":[],"Module":"M"}]}')
        @((Read-TKCheckResults -Path $ancien).Checks)[0].Remediation | Should -Be ''
    }

    It 'Select-TKCorrectableCheck : seulement les points non OK dont la correction existe ici' {
        $modules = @(
            [pscustomobject]@{ Id = 'Clear-TKTest'; Name = 'Correction'; ModifiesSystem = $true },
            [pscustomobject]@{ Id = 'Get-TKTest'; Name = 'Diagnostic'; ModifiesSystem = $false })
        $checks = @(
            (New-TKCheck -Id 'oui' -Category 'c' -Name 'n' -Status Critique -Finding 'f' -Remediation 'Clear-TKTest'),
            (New-TKCheck -Id 'ok' -Category 'c' -Name 'n' -Status OK -Finding 'f' -Remediation 'Clear-TKTest'),
            (New-TKCheck -Id 'sans' -Category 'c' -Name 'n' -Status Critique -Finding 'f'),
            (New-TKCheck -Id 'absent' -Category 'c' -Name 'n' -Status Critique -Finding 'f' -Remediation 'Inconnu'),
            (New-TKCheck -Id 'lecture' -Category 'c' -Name 'n' -Status Critique -Finding 'f' -Remediation 'Get-TKTest'))
        $r = @(Select-TKCorrectableCheck -Checks $checks -Modules $modules)
        $r.Count | Should -Be 1
        $r[0].Check.Id | Should -Be 'oui'
        $r[0].Module.Id | Should -Be 'Clear-TKTest'
    }

    It 'Get-TKRemediationLink : vérifications que traite une correction (core/liens-corrections.tsv), commentaires ignorés' {
        $racineLiens = Join-Path $TestDrive 'liens'
        $null = New-Item -ItemType Directory -Path (Join-Path $racineLiens 'core') -Force
        $t = "`t"
        [System.IO.File]::WriteAllLines((Join-Path (Join-Path $racineLiens 'core') 'liens-corrections.tsv'), [string[]] @(
                '# commentaire',
                ('Clear-TKTest', 'Get-TKTest', 'test-un', 'Point un' -join $t),
                ('Clear-TKTest', 'Get-TKAutre', 'autre-deux', 'Point deux' -join $t),
                ('Sync-TKTest', 'Get-TKTest', 'test-heure', 'Heure' -join $t),
                'ligne invalide'))
        $r = @(Get-TKRemediationLink -Root $racineLiens -Correction 'Clear-TKTest')
        $r.Count | Should -Be 2
        $r[0].Module | Should -Be 'Get-TKTest'
        $r[0].CheckId | Should -Be 'test-un'
        $r[0].Name | Should -Be 'Point un'
        $r[1].CheckId | Should -Be 'autre-deux'
        @(Get-TKRemediationLink -Root $racineLiens -Correction 'Inconnu').Count | Should -Be 0
        @(Get-TKRemediationLink -Root (Join-Path $TestDrive 'absent') -Correction 'Clear-TKTest').Count | Should -Be 0
    }
}
