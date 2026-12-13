# TechKnife.Core : fonctions communes du socle TechKnife.
# Compatible Windows PowerShell 5.1 et PowerShell 7.x (Windows et Linux).

$script:TKVersion = '0.1.0'

function Test-TKIsWindows {
    <#
    .SYNOPSIS
        Indique si la session PowerShell tourne sous Windows.
    .DESCRIPTION
        Windows PowerShell 5.1 (édition Desktop) n'existe que sous Windows et ne connaît
        pas la variable automatique $IsWindows ; PowerShell 7 (édition Core) la fournit.
        Cette fonction remplace $IsWindows partout dans TechKnife.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (Test-TKIsWindows) { Get-CimInstance -ClassName Win32_OperatingSystem }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($PSVersionTable.PSEdition -ne 'Core') {
        return $true
    }
    $variable = Get-Variable -Name IsWindows -ValueOnly -ErrorAction SilentlyContinue
    return [bool] $variable
}

Export-ModuleMember -Function @(
    'Test-TKIsWindows'
)
