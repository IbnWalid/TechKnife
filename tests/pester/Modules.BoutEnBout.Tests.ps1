# Bout en bout, sous Windows uniquement : chaque module de diagnostic Windows en lecture
# seule (ModifiesSystem: false) est lancé pour de vrai par Launch.ps1 -Module, dans une
# copie de TechKnife. On vérifie le code retour, les résultats enregistrés et qu'aucune
# vérification n'a échoué pour une raison interne (bogue) : « non vérifiée » pour un
# droit manquant ou un élément absent reste normal.

BeforeDiscovery {
    $script:SurWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $racine 'core') 'TechKnife.Core.psm1') -Force
    $script:ModulesWindows = @(Get-TKModules -Root $racine -Platform Windows |
            Where-Object { $_.Category -eq 'Diagnostic' -and -not $_.ModifiesSystem } |
            ForEach-Object { @{ Id = $_.Id; Nom = $_.Name } })
}

BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    Import-Module -Name (Join-Path (Join-Path $script:Racine 'core') 'TechKnife.Core.psm1') -Force
    $script:Copie = Join-Path $TestDrive 'TechKnife bout en bout'
    $null = New-Item -ItemType Directory -Path $script:Copie -Force
    foreach ($element in 'Launch.ps1', 'core', 'config', 'modules') {
        Copy-Item -Path (Join-Path $script:Racine $element) -Destination $script:Copie -Recurse
    }
    $script:Moteur = (Get-Process -Id $PID).Path
}

Describe 'Diagnostics Windows lancés pour de vrai (lecture seule)' -Skip:(-not $script:SurWindows) {
    It '<Nom> : code 0, résultats enregistrés, aucune erreur interne' -ForEach $script:ModulesWindows {
        $ErrorActionPreference = 'Continue'
        $env:NO_COLOR = '1'
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:Copie 'Launch.ps1') -Module $Id 2>&1
        $LASTEXITCODE | Should -Be 0
        $fichier = @(Get-ChildItem -LiteralPath (Join-Path $script:Copie 'logs') -Filter ('resultats-' + $Id + '-*.json'))
        $fichier.Count | Should -Be 1
        $resultats = Read-TKCheckResults -Path $fichier[0].FullName
        @($resultats.Checks).Count | Should -BeGreaterThan 0
        $internes = @($resultats.Checks | Where-Object { $_.Finding -match 'résultat inattendu|définition invalide|aucun résultat produit' })
        ($internes | ForEach-Object { $_.Id + ' : ' + $_.Finding }) -join ' ; ' | Should -BeNullOrEmpty
    }
}

Describe 'Bilan rapide Windows lancé pour de vrai (lecture seule)' -Skip:(-not $script:SurWindows) {
    It 'code 0, un seul rapport « Bilan rapide », vérifications de tous les diagnostics attendus' {
        $ErrorActionPreference = 'Continue'
        $env:NO_COLOR = '1'
        $null = & $script:Moteur -NoProfile -ExecutionPolicy Bypass -File (Join-Path $script:Copie 'Launch.ps1') -QuickScan 2>&1
        $LASTEXITCODE | Should -Be 0
        @(Get-ChildItem -LiteralPath (Join-Path $script:Copie 'reports') -Filter 'rapport-bilan-rapide-*.html').Count | Should -Be 1
        $fichier = @(Get-ChildItem -LiteralPath (Join-Path $script:Copie 'logs') -Filter 'resultats-bilan-rapide-*.json')
        $fichier.Count | Should -Be 1
        $resultats = Read-TKCheckResults -Path $fichier[0].FullName
        $modules = @($resultats.Checks | ForEach-Object { $_.Module } | Select-Object -Unique)
        # Les machines de la CI sont des serveurs : le bilan rapide y ajoute la santé du serveur.
        $serveur = [bool] (Get-TKHostInfo).IsServer
        $attendus = @(Get-TKModules -Root $script:Racine -Platform Windows | Where-Object { Test-TKQuickScanModule -Info $_ -Server:$serveur })
        $modules.Count | Should -Be $attendus.Count
        @($resultats.Checks | Where-Object { $_.Finding -match 'n''a pas produit de résultat' }).Count | Should -Be 0
    }
}
