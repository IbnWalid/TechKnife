# Tests de modules/correction/Update-TKGroupPolicy.ps1 : stratégies de groupe.
# Aucune commande système n'est exécutée : lectures et actions sont simulées (Mock).

BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Stubs.ps1')
    . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Correction.ps1')
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    . ([System.IO.Path]::Combine($script:Racine, 'modules', 'correction', 'Update-TKGroupPolicy.ps1'))
    $script:RacineOrigine = $env:TK_ROOT
    $env:TK_ROOT = Join-Path $TestDrive 'racine'
}

AfterAll {
    $env:TK_ROOT = $script:RacineOrigine
    Remove-Module -Name TechKnife.Core -ErrorAction SilentlyContinue
}

Describe 'Réappliquer les stratégies de groupe' {
    BeforeEach {
        Initialize-TKCorrectionTest
        Mock Get-TKDomainMembership { [pscustomobject]@{ PartOfDomain = $true; Domain = 'corp.example.com' } }
        Mock Get-TKLastPolicyDate { Get-Date }
        Mock Invoke-TKNativeCommand { [pscustomobject]@{ ExitCode = 0; Lines = @() } }
    }
    It 'lance gpupdate /force sans jamais fermer la session ni redémarrer' {
        Invoke-TKGroupPolicy -Force -Report None | Should -Be 0
        Should -Invoke Invoke-TKNativeCommand -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'gpupdate.exe' -and $ArgumentList -contains '/force' -and $InputText -eq 'N' -and
            ($ArgumentList -join ' ') -notmatch '/(logoff|boot)'
        }
    }
    It 'poste hors domaine : code 2, rien n''est lancé' {
        Mock Get-TKDomainMembership { [pscustomobject]@{ PartOfDomain = $false; Domain = 'WORKGROUP' } }
        Invoke-TKGroupPolicy -Force -Report None | Should -Be 2
        Invoke-TKGroupPolicy -DryRun -Report None | Should -Be 2
        Should -Invoke Invoke-TKNativeCommand -Times 0 -Exactly
    }
    It 'gpupdate en échec : code 1 et piste du réseau' {
        Mock Invoke-TKNativeCommand { [pscustomobject]@{ ExitCode = 1; Lines = @('x') } }
        Mock Get-TKLastPolicyDate { $null }
        Invoke-TKGroupPolicy -Force -Report None | Should -Be 1
        ($script:Textes -join "`n") | Should -Match 'VPN'
    }
    It 'simulation : rien n''est lancé' {
        Invoke-TKGroupPolicy -DryRun -Report None | Should -Be 0
        Should -Invoke Invoke-TKNativeCommand -Times 0 -Exactly
    }
}
