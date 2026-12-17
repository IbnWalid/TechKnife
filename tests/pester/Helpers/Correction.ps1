# Préparation commune des tests de modules de correction : affichages captés dans
# $script:Textes, droits administrateur et session locale simulés.

function Initialize-TKCorrectionTest {
    <#
    .SYNOPSIS
        À appeler au début de chaque BeforeEach.
    #>
    [CmdletBinding()]
    param()

    $script:Textes = New-Object -TypeName System.Collections.Generic.List[string]
    Mock Test-TKIsWindows { $true }
    Mock Test-TKAdmin { $true }
    Mock -ModuleName TechKnife.Core Test-TKAdmin { $true }
    Mock -ModuleName TechKnife.Core Test-TKRemoteSession { $false }
    Mock -ModuleName TechKnife.Core Write-TKCheckText { $script:Textes.Add($Text) }
    Mock -ModuleName TechKnife.Core Write-TKConsole { $script:Textes.Add($Message) }
}
