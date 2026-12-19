# .TOOLKIT
# Name: Réinitialiser la pile réseau
# Category: Correction
# Level: N1
# Platform: Windows
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Winsock, IP, bail DHCP et cache DNS. Coupe le réseau.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Remet à neuf les réglages réseau de Windows (Winsock, IP, bail DHCP, cache DNS).
.DESCRIPTION
    En dernier recours, quand le réseau ne marche plus malgré un câble ou un Wi-Fi correct.
    La configuration actuelle est d'abord enregistrée dans le dossier des rapports.
    Garde-fous : refus depuis une session à distance (sauf -Force) ; la réinitialisation IP
    est ignorée si une adresse IP fixe est configurée, car elle serait effacée (sauf
    -IncludeStaticIp). Un redémarrage est nécessaire ensuite ; le module ne le lance pas.
.PARAMETER DryRun
    Simulation : affiche ce qui serait fait, sans rien modifier.
.PARAMETER Force
    Applique sans demander de confirmation.
.PARAMETER IncludeStaticIp
    Réinitialise aussi le protocole IP quand une adresse fixe est configurée : elle sera
    effacée et devra être ressaisie (elle figure dans la configuration enregistrée).
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Reset-TKNetworkStack.ps1 -DryRun
#>
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [switch] $IncludeStaticIp,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

function Get-TKNetAdapter {
    <# .SYNOPSIS Cartes réseau actives (Win32_NetworkAdapterConfiguration). #>
    [CmdletBinding()]
    param()
    @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' -ErrorAction Stop)
}

function Get-TKNetAddressText {
    <# .SYNOPSIS Adresses IPv4 des cartes actives, sous forme de texte. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    $adresses = @(Get-TKNetAdapter | ForEach-Object { $_.IPAddress } | Where-Object { [string] $_ -match '^\d+\.\d+\.\d+\.\d+$' })
    if ($adresses.Count -eq 0) {
        return 'aucune'
    }
    return ($adresses -join ', ')
}

function Save-TKNetConfiguration {
    <# .SYNOPSIS Enregistre la configuration réseau (netsh dump, ipconfig /all) dans le dossier des rapports. #>
    [CmdletBinding()]
    param()
    $environnement = Get-TKEnvironment
    $utf8 = New-Object -TypeName System.Text.UTF8Encoding -ArgumentList $true
    $base = Join-Path $environnement.ReportDir ('configuration-reseau-' + $environnement.SessionId)
    $vidage = Invoke-TKNativeCommand -FilePath 'netsh.exe' -ArgumentList @('interface', 'dump')
    if ($vidage.ExitCode -ne 0 -or @($vidage.Lines).Count -eq 0) {
        throw 'configuration réseau illisible : rien ne sera réinitialisé.'
    }
    [System.IO.File]::WriteAllText("$base.netsh.txt", (($vidage.Lines -join "`r`n") + "`r`n"), [System.Text.Encoding]::ASCII)
    $lisible = Invoke-TKNativeCommand -FilePath 'ipconfig.exe' -ArgumentList @('/all')
    [System.IO.File]::WriteAllText("$base.txt", (($lisible.Lines -join "`r`n") + "`r`n"), $utf8)
    [pscustomobject]@{ Resume = "configuration enregistrée dans $base.txt" }
}

function Invoke-TKNetshReset {
    <#
    .SYNOPSIS
        Lance une réinitialisation netsh et interprète le résultat.
    .DESCRIPTION
        « netsh int ip reset » renvoie souvent 1 parce qu'une clé protégée du Registre lui est
        refusée, alors que le reste a réussi (lignes « OK ! ») : réussite partielle (propriété
        Partiel, avec la dernière ligne d'erreur de netsh), la suite de la correction continue.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]] $Arguments
    )
    $r = Invoke-TKNativeCommand -FilePath 'netsh.exe' -ArgumentList $Arguments
    if ($r.ExitCode -eq 0) {
        return [pscustomobject]@{ Resume = 'réinitialisé, effectif après le redémarrage' }
    }
    if (@($r.Lines | Where-Object { $_ -match '\bOK\s*!' }).Count -gt 0) {
        $refus = @($r.Lines | Where-Object { $_ -and $_ -notmatch '\bOK\s*!' }) | Select-Object -Last 1
        return [pscustomobject]@{
            Resume  = 'réinitialisé en partie, effectif après le redémarrage'
            Partiel = "un élément protégé par Windows a été laissé, en général sans gravité (netsh : $refus)"
        }
    }
    throw "netsh a renvoyé le code $($r.ExitCode) : $(@($r.Lines)[-1])"
}

function Invoke-TKDhcpRenewal {
    <#
    .SYNOPSIS
        Libère puis redemande l'adresse IP. La demande est faite même si la libération échoue.
    .DESCRIPTION
        ipconfig signale une erreur pour chaque carte débranchée : le résultat est jugé sur
        l'adresse obtenue, pas sur le code retour.
    #>
    [CmdletBinding()]
    param()
    $null = Invoke-TKNativeCommand -FilePath 'ipconfig.exe' -ArgumentList @('/release')
    $null = Invoke-TKNativeCommand -FilePath 'ipconfig.exe' -ArgumentList @('/renew')
    $texte = Get-TKNetAddressText
    if (@($texte -split ', ' | Where-Object { $_ -ne 'aucune' -and $_ -notlike '169.254.*' }).Count -eq 0) {
        throw 'aucune adresse IP obtenue : vérifier le câble ou le Wi-Fi, puis la box ou le serveur DHCP.'
    }
    [pscustomobject]@{ Resume = "adresse(s) : $texte" }
}

function Get-TKNetworkStackPlan {
    <# .SYNOPSIS Plan de la correction : sauvegarde, Winsock, IP, bail DHCP, cache DNS. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [switch] $IncludeStaticIp
    )
    return @{
        Title        = 'Réinitialiser la pile réseau'
        RequireAdmin = $true
        RemoteRisk   = $true
        Prerequisite = {
            if (-not (Test-TKIsWindows)) { 'ce module ne fonctionne que sous Windows.' }
        }
        Steps        = @(
            @{
                Description = 'Enregistrer la configuration réseau actuelle'
                Cible       = 'Dossier des rapports de TechKnife'
                Script      = { Save-TKNetConfiguration }
            },
            @{
                Description = 'Réinitialiser Winsock (netsh winsock reset)'
                Cible       = 'Catalogue Winsock'
                Impact      = 'Certains VPN ou antivirus devront peut-être être réparés ou réinstallés.'
                OnError     = 'Continue'
                Script      = { Invoke-TKNetshReset -Arguments @('winsock', 'reset') }
            },
            @{
                Description = 'Réinitialiser le protocole IP (netsh int ip reset)'
                Cible       = 'Protocole TCP/IP'
                Impact      = 'Une adresse IP ou un DNS saisis à la main seraient effacés : l''étape est ignorée si c''est le cas.'
                Arguments   = @([bool] $IncludeStaticIp)
                Skip        = {
                    param($Inclure)
                    $fixes = @(Get-TKNetAdapter | Where-Object { -not $_.DHCPEnabled -and $_.DefaultIPGateway })
                    if ($fixes.Count -gt 0 -and -not $Inclure) {
                        "adresse IP fixe sur « $($fixes[0].Description) », qui serait effacée (option -IncludeStaticIp pour l'accepter)"
                    }
                }
                OnError     = 'Continue'
                Script      = { Invoke-TKNetshReset -Arguments @('int', 'ip', 'reset') }
            },
            @{
                Description = 'Libérer puis redemander l''adresse IP (ipconfig /release et /renew)'
                Cible       = 'Bail DHCP'
                Impact      = 'Vous allez perdre la connexion pendant environ 30 secondes : fichiers réseau, VPN et appels en cours sont coupés.'
                OnError     = 'Continue'
                Skip        = { if (@(Get-TKNetAdapter | Where-Object { $_.DHCPEnabled }).Count -eq 0) { 'aucune carte active en adressage automatique (DHCP)' } }
                Script      = { Invoke-TKDhcpRenewal }
            },
            @{
                Description = 'Vider le cache DNS'
                Cible       = 'Client DNS'
                OnError     = 'Continue'
                Script      = { Clear-DnsClientCache -ErrorAction Stop }
            })
        Measure      = { [ordered]@{ 'Adresses IPv4' = Get-TKNetAddressText } }
        Compare      = {
            param($Avant, $Apres)
            "adresses : $($Avant['Adresses IPv4']) avant, $($Apres['Adresses IPv4']) après."
        }
        Rollback     = 'la configuration d''origine est enregistrée dans le dossier des rapports : configuration-reseau-<session>.txt (lisible) et .netsh.txt (à réappliquer en N2 avec « netsh -f <fichier> »).'
        NextStep     = 'un redémarrage du poste est nécessaire pour terminer. TechKnife ne le lance pas : prévenir l''utilisateur, puis redémarrer.'
    }
}

function Invoke-TKNetworkStack {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [switch] $DryRun,

        [switch] $Force,

        [switch] $IncludeStaticIp,

        [string] $Report = 'Html'
    )
    return (Invoke-TKRemediation -Plan (Get-TKNetworkStackPlan -IncludeStaticIp:$IncludeStaticIp) -Root $script:TKRacineOutil -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKNetworkStack -DryRun:$DryRun -Force:$Force -IncludeStaticIp:$IncludeStaticIp -Report $Report)
}
