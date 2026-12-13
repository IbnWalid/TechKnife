# Tests du modèle de module PowerShell (templates/Module-Template.ps1).
# Le modèle est copié dans une arborescence TechKnife factice, comme le ferait un contributeur.

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Modele = Join-Path (Join-Path $script:Racine 'templates') 'Module-Template.ps1'
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
    $script:Moteur = (Get-Process -Id $PID).Path
}

Describe 'Module-Template.ps1' {
    BeforeEach {
        $script:RacineTK = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $dossier = Join-Path (Join-Path $script:RacineTK 'modules') 'exemple'
        $null = New-Item -ItemType Directory -Path $dossier -Force
        Copy-Item -Path (Join-Path $script:Racine 'core'), (Join-Path $script:Racine 'config') -Destination $script:RacineTK -Recurse
        $script:Copie = Join-Path $dossier 'Module-Template.ps1'
        Copy-Item -Path $script:Modele -Destination $script:Copie
    }

    It 'a un en-tête .TOOLKIT valide' {
        $info = Get-TKModuleInfo -Path $script:Modele
        $info | Should -Not -BeNullOrEmpty
        $info.ModifiesSystem | Should -BeTrue
    }

    It 'se charge par dot-sourcing sans rien exécuter' {
        $script:Avant = @(Get-ChildItem -LiteralPath $script:RacineTK -Recurse -File).Count
        . $script:Copie
        Get-Command -Name Invoke-TKExemple -CommandType Function | Should -Not -BeNullOrEmpty
        @(Get-ChildItem -LiteralPath $script:RacineTK -Recurse -File).Count | Should -Be $script:Avant
    }

    It 'en simulation : code 0, rien de modifié, entrées Consultation et Simulation' {
        $ErrorActionPreference = 'Continue'
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Copie -DryRun -Report None 2>&1
        $LASTEXITCODE | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'note-*.txt').Count | Should -Be 0
        $journal = @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'logs') -Filter 'intervention-*.jsonl')
        $types = @(Get-Content -LiteralPath $journal[0].FullName -Encoding UTF8 | ForEach-Object { ($_ | ConvertFrom-Json).type })
        $types | Should -Contain 'Consultation'
        $types | Should -Contain 'Simulation'
        $types | Should -Not -Contain 'Modification'
    }

    It 'avec -Force : exécute l''action d''exemple et produit le rapport' {
        $ErrorActionPreference = 'Continue'
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File $script:Copie -Force -Report Txt 2>&1
        $LASTEXITCODE | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'note-*.txt').Count | Should -Be 1
        @(Get-ChildItem -LiteralPath (Join-Path $script:RacineTK 'reports') -Filter 'rapport-*.txt').Count | Should -Be 1
    }
}
