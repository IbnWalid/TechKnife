# Tests du socle TechKnife : rapports HTML et texte.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
}

AfterAll {
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'New-TKReport' {
    BeforeEach {
        $script:Env = Initialize-TKEnvironment -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
        $script:Sections = @(
            @{
                Title   = 'Système'
                Summary = 'La machine fonctionne normalement.'
                Data    = [ordered]@{ 'Système' = 'Windows 11'; 'Mémoire' = '16 Go' }
                Status  = 'OK'
            },
            @{
                Title   = 'Disques'
                Summary = 'Le disque C: est presque plein : prévoir un nettoyage.'
                Data    = @(
                    [pscustomobject]@{ Lecteur = 'C:'; Libre = '5 %' },
                    [pscustomobject]@{ Lecteur = 'D:'; Libre = '60 %' }
                )
                Status  = 'Attention'
            },
            @{
                Title   = 'Sauvegarde'
                Summary = 'Aucune sauvegarde récente.'
                Data    = '<script>alert("x")</script>'
                Status  = 'Critique'
            }
        )
    }

    It 'crée un HTML autonome, sans JavaScript ni ressource externe' {
        $fichier = New-TKReport -Title 'Fiche système' -Sections $script:Sections -Format Html
        $fichier.Extension | Should -Be '.html'
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Match '<style>'
        $html | Should -Not -Match '<script'
        $html | Should -Not -Match '(src|href)\s*=\s*"(https?:)?//'
        $html | Should -Not -Match '@import'
        $html | Should -Not -Match 'javascript:'
    }

    It 'échappe toutes les valeurs (balise script dans une donnée et dans un titre)' {
        $sections = @(@{ Title = '<b>Titre</b>'; Summary = 'a & b'; Data = '<script>alert(1)</script>'; Status = 'OK' })
        $fichier = New-TKReport -Title '<i>Rapport</i>' -Sections $sections -Format Html
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Match '&lt;script&gt;'
        $html | Should -Match '&lt;b&gt;Titre&lt;/b&gt;'
        $html | Should -Match '&lt;i&gt;Rapport&lt;/i&gt;'
        $html | Should -Match 'a &amp; b'
        $html | Should -Not -Match '<b>Titre'
    }

    It 'affiche chaque statut avec son libellé' {
        $fichier = New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Html
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Match 'class="statut ok"'
        $html | Should -Match 'class="statut attention"'
        $html | Should -Match 'class="statut critique"'
    }

    It 'présente les données en tableau (dictionnaire et liste d''objets)' {
        $fichier = New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Html
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Match '<td>Windows 11</td>'
        $html | Should -Match '<th>Lecteur</th>'
        $html | Should -Match '<td>D:</td>'
    }

    It 'indique machine, date, version, session et renvoie vers le journal d''intervention' {
        $fichier = New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Html
        $html = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $html | Should -Match ([regex]::Escape([System.Environment]::MachineName))
        $html | Should -Match '0\.1\.0'
        $html | Should -Match $script:Env.SessionId
        $html | Should -Match (Get-Date -Format 'dd/MM/yyyy')
        $html | Should -Match ('href="intervention-' + $script:Env.SessionId + '\.html"')
    }

    It 'refuse un statut inconnu' {
        $sections = @(@{ Title = 'x'; Summary = 'y'; Data = 'z'; Status = 'Super' })
        { New-TKReport -Title 'Fiche' -Sections $sections -Format Html } | Should -Throw '*Status*'
    }

    It 'produit un texte lisible avec -Format Txt' {
        $fichier = New-TKReport -Title 'Fiche système' -Sections $script:Sections -Format Txt
        $fichier.Extension | Should -Be '.txt'
        $texte = Get-Content -LiteralPath $fichier.FullName -Raw -Encoding UTF8
        $texte | Should -Match '\[ATTENTION\] Disques'
        $texte | Should -Match 'Le disque C: est presque plein'
        $texte | Should -Match 'Mémoire\s*:\s*16 Go'
        $texte | Should -Match $script:Env.SessionId
    }

    It 'crée les deux fichiers avec -Format Both' {
        $fichiers = @(New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Both)
        $fichiers.Count | Should -Be 2
        ($fichiers | ForEach-Object { $_.Extension } | Sort-Object) -join ',' | Should -Be '.html,.txt'
        $fichiers | ForEach-Object { $_.FullName | Should -Exist }
    }

    It 'écrit dans le dossier des rapports par défaut, ou dans -OutputDirectory' {
        (New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Txt).DirectoryName | Should -Be $script:Env.ReportDir
        $autre = Join-Path $TestDrive 'autre dossier'
        (New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Txt -OutputDirectory $autre).DirectoryName | Should -Be $autre
    }

    It 'donne un nom de fichier compatible FAT32 même avec un titre exotique' {
        $fichier = New-TKReport -Title 'Réseau : état/DNS? <test> "Wi-Fi" |*' -Sections $script:Sections -Format Html
        $fichier.Name | Should -Match '^[A-Za-z0-9._-]+$'
        $fichier.Name | Should -BeLike 'rapport-reseau-etat-dns-test-wi-fi-*.html'
        $fichier.Name.Length | Should -BeLessThan 100
    }

    It 'n''écrit rien avec -WhatIf' {
        $vide = Join-Path $TestDrive 'whatif'
        New-TKReport -Title 'Fiche' -Sections $script:Sections -Format Both -OutputDirectory $vide -WhatIf | Should -BeNullOrEmpty
        $vide | Should -Not -Exist
    }
}
