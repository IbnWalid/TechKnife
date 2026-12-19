# Tests de la documentation : extraits de code synchronisés avec les vrais fichiers.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Moteur = (Get-Process -Id $PID).Path
}

Describe 'Extraits de code de la documentation' {
    It 'chaque extrait du guide est identique à la région du fichier testé (sinon : tools/Sync-TKDocExtract.ps1)' {
        $outil = Join-Path (Join-Path $script:Racine 'tools') 'Sync-TKDocExtract.ps1'
        $sortie = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $outil -Check 2>&1
        ($sortie -join ' ') | Should -Match 'Extraits à jour'
        $LASTEXITCODE | Should -Be 0
    }

    It 'le guide « Créer un module » montre bien les deux tutoriels (au moins 10 extraits)' {
        $guide = [System.IO.File]::ReadAllText([System.IO.Path]::Combine($script:Racine, 'docs', 'creer-un-module.md'))
        ([regex]::Matches($guide, '<!-- extrait : ')).Count | Should -BeGreaterOrEqual 10
        $guide | Should -Match 'New-TKCheck -Id ''tutoriel-dossier'''
        $guide | Should -Match 'Remove-TKOldFile -Path \$Dossier -AllowedRoot \$Dossier'
    }
}
