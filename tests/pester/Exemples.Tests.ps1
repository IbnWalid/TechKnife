# Exemples de rapports anonymisés (docs/exemples) : à jour et sans donnée réelle.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Exemples = [System.IO.Path]::Combine($script:Racine, 'docs', 'exemples')
    $script:Moteur = (Get-Process -Id $PID).Path
    $script:Fichiers = @(Get-ChildItem -LiteralPath $script:Exemples -File |
            Where-Object { @('.html', '.txt', '.jsonl') -contains $_.Extension })

    function Read-TKTexteNormalise {
        param([string] $Chemin)
        return ([System.IO.File]::ReadAllText($Chemin)).Replace("`r`n", "`n")
    }
}

Describe 'Exemples de rapports' {
    It 'contient le rapport du bilan rapide (HTML et texte) et le journal d''intervention (JSONL, HTML, texte)' {
        $noms = @($script:Fichiers | ForEach-Object { $_.Name })
        @($noms | Where-Object { $_ -like 'rapport-bilan-rapide-*' }).Count | Should -Be 2
        @($noms | Where-Object { $_ -like 'intervention-*' }).Count | Should -Be 3
    }

    It 'sont à jour : une nouvelle génération donne les mêmes fichiers (sinon : tools/New-TKSampleReports.ps1)' {
        $sortie = Join-Path $TestDrive 'exemples'
        $outil = Join-Path (Join-Path $script:Racine 'tools') 'New-TKSampleReports.ps1'
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $outil -OutputDirectory $sortie 2>&1
        $LASTEXITCODE | Should -Be 0
        $nouveaux = @(Get-ChildItem -LiteralPath $sortie -File | ForEach-Object { $_.Name })
        [Array]::Sort($nouveaux, [StringComparer]::Ordinal)
        $actuels = @($script:Fichiers | ForEach-Object { $_.Name })
        [Array]::Sort($actuels, [StringComparer]::Ordinal)
        ($nouveaux -join ',') | Should -Be ($actuels -join ',')
        foreach ($nom in $actuels) {
            $attendu = Read-TKTexteNormalise -Chemin (Join-Path $sortie $nom)
            $present = Read-TKTexteNormalise -Chemin (Join-Path $script:Exemples $nom)
            $present | Should -Be $attendu -Because "$nom doit être régénéré"
        }
    }

    It 'utilisent les données fictives : PC-DEMO-01, technicien, exemple.local' {
        $tout = ($script:Fichiers | ForEach-Object { Read-TKTexteNormalise -Chemin $_.FullName }) -join "`n"
        $tout | Should -Match 'PC-DEMO-01'
        $tout | Should -Match 'technicien'
        $tout | Should -Match 'exemple\.local'
        ([regex]::Matches($tout, '"type":"(Consultation|Simulation|Modification)"') | ForEach-Object { $_.Groups[1].Value } |
            Select-Object -Unique | Measure-Object).Count | Should -Be 3
    }

    It 'ne contiennent ni le nom de la machine actuelle ni celui de l''utilisateur actuel' {
        $interdits = @([System.Environment]::MachineName, [System.Environment]::UserName) |
            Where-Object { $_ -and $_.Length -ge 3 -and @('technicien', 'PC-DEMO-01') -notcontains $_ }
        foreach ($f in $script:Fichiers) {
            $texte = Read-TKTexteNormalise -Chemin $f.FullName
            foreach ($nom in $interdits) {
                $texte | Should -Not -Match ('(?i)\b' + [regex]::Escape($nom) + '\b') -Because "$($f.Name) ne doit pas citer « $nom »"
            }
        }
    }

    It 'ne contiennent que des adresses IP de documentation (RFC 5737) ou 127.0.0.1' {
        $autorisees = '^(192\.0\.2|198\.51\.100|203\.0\.113)\.\d{1,3}$|^127\.0\.0\.1$'
        foreach ($f in $script:Fichiers) {
            $texte = Read-TKTexteNormalise -Chemin $f.FullName
            foreach ($m in [regex]::Matches($texte, '(?<![\d.])\d{1,3}(\.\d{1,3}){3}(?![\d.])')) {
                $m.Value | Should -Match $autorisees -Because "$($f.Name) contient l'adresse $($m.Value)"
            }
        }
    }
}
