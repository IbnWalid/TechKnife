# Remplaçants de cmdlets Windows pour les tests Pester.
# Pester ne peut simuler (Mock) qu'une commande qui existe. Sous Linux, ou sur un poste
# sans le module concerné (ex. DhcpServer), ces commandes n'existent pas : on crée alors
# une fonction vide portant leur nom et leurs paramètres utiles. Si la vraie commande
# existe, elle est conservée (et simulée par Mock dans les tests).
# Les paramètres des remplaçants ne servent qu'à Mock (ParameterFilter) : ils ne sont pas utilisés.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '',
    Justification = 'Remplaçants vides : leurs paramètres servent seulement aux filtres de Mock.')]
param()

function Add-TKTestStub {
    <#
    .SYNOPSIS
        Crée une fonction globale vide si la commande n'existe pas.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [scriptblock] $Definition
    )

    if (-not (Get-Command -Name $Name -ErrorAction SilentlyContinue)) {
        $null = New-Item -Path ('Function:\global:' + $Name) -Value $Definition -Force
    }
}

Add-TKTestStub -Name 'Get-WinEvent' -Definition { param($FilterHashtable, $MaxEvents) }
Add-TKTestStub -Name 'Get-CimInstance' -Definition { param($ClassName, $Namespace, $Filter) }
Add-TKTestStub -Name 'Invoke-CimMethod' -Definition { param($Namespace, $ClassName, $MethodName) }
Add-TKTestStub -Name 'Clear-DnsClientCache' -Definition { [CmdletBinding()] param() }
Add-TKTestStub -Name 'Delete-DeliveryOptimizationCache' -Definition { [CmdletBinding()] param([switch] $Force) }
Add-TKTestStub -Name 'Clear-RecycleBin' -Definition { [CmdletBinding()] param($DriveLetter, [switch] $Force) }
Add-TKTestStub -Name 'Start-Service' -Definition { [CmdletBinding()] param($Name) }
Add-TKTestStub -Name 'Stop-Service' -Definition { [CmdletBinding()] param($Name, [switch] $Force) }
Add-TKTestStub -Name 'Get-BitLockerVolume' -Definition { param($MountPoint) }
