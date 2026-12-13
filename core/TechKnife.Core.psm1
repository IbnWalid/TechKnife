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

function Test-TKAdmin {
    <#
    .SYNOPSIS
        Indique si la session PowerShell a les droits administrateur Windows.
    .DESCRIPTION
        Lecture seule : ne demande jamais d'élévation. Hors Windows, ou si le rôle
        ne peut pas être lu, renvoie $false sans erreur.
    .OUTPUTS
        System.Boolean
    .EXAMPLE
        if (-not (Test-TKAdmin)) { Write-Warning 'Droits administrateur requis.' }
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if (-not (Test-TKIsWindows)) {
        return $false
    }
    $estAdmin = $false
    try {
        $identite = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object -TypeName System.Security.Principal.WindowsPrincipal -ArgumentList $identite
        $estAdmin = $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        Write-Verbose -Message "Rôle administrateur illisible : $($_.Exception.Message)"
    }
    return [bool] $estAdmin
}

Export-ModuleMember -Function @(
    'Test-TKIsWindows',
    'Test-TKAdmin'
)
