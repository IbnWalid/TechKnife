# .TOOLKIT
# Name: Réseau approfondi
# Category: Diagnostic
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Cartes actives, adresse APIPA, passerelle, DNS, résolution de noms, HTTPS sortant, proxy, fichier hosts, VPN et Wi-Fi.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Diagnostic réseau d'un poste Windows, de la carte réseau jusqu'à Internet (lecture seule).
.DESCRIPTION
    Vérifications, dans l'ordre où un technicien les ferait : cartes réseau actives (vitesse,
    duplex), adresse automatique 169.254 (APIPA : pas de réponse du serveur DHCP), réponse
    de la passerelle au ping, serveurs DNS configurés, résolution de example.com et du
    domaine Active Directory, connexion HTTPS sortante (port TCP 443, avec délai maximal),
    proxy WinHTTP et utilisateur, entrées du fichier hosts (listées sans jugement), cartes
    VPN et qualité du Wi-Fi (netsh wlan show interfaces).
    Les seules connexions ouvertes sont : un ping vers la passerelle, des requêtes DNS et
    une connexion TCP vers example.com:443, fermée aussitôt. Rien n'est modifié.
.PARAMETER DryRun
    Sans effet : le module ne fait que lire.
.PARAMETER Force
    Sans effet : aucune confirmation n'est nécessaire en lecture seule.
.PARAMETER Report
    Format du rapport : Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Test-TKNetworkDiagnostic.ps1 -Report Txt
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'DryRun',
    Justification = 'Paramètre du contrat des modules ; sans objet en lecture seule.')]
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

$script:TKRacineOutil = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Import-Module -Name (Join-Path (Join-Path $script:TKRacineOutil 'core') 'TechKnife.Core.psm1')

# Nom testé pour la résolution DNS et la connexion HTTPS (domaine réservé aux exemples, RFC 2606).
$script:TKNetCible = 'example.com'
# Cartes VPN courantes, reconnues par leur description.
$script:TKNetMotifVpn = 'VPN|TAP-Windows|WireGuard|Wintun|Fortinet|AnyConnect|PANGP|GlobalProtect|OpenVPN|SonicWall|Check Point'

# --- Lectures (lecture seule, simulées dans les tests) -------------------------

function Get-TKNetAdapterList {
    <# .SYNOPSIS Cartes réseau (Get-NetAdapter). #>
    [CmdletBinding()]
    param()
    @(Get-NetAdapter -ErrorAction Stop)
}

function Get-TKNetIpConfig {
    <#
    .SYNOPSIS
        Configuration IP par carte : alias, connectée ou non, adresses IPv4, passerelles, DNS.
    #>
    [CmdletBinding()]
    param()
    foreach ($c in @(Get-NetIPConfiguration -ErrorAction Stop)) {
        [pscustomobject]@{
            Alias     = [string] $c.InterfaceAlias
            Connected = ([string] $c.NetAdapter.Status -eq 'Up')
            Ipv4      = @($c.IPv4Address | ForEach-Object { [string] $_.IPAddress })
            Gateways  = @($c.IPv4DefaultGateway | ForEach-Object { [string] $_.NextHop })
            Dns       = @($c.DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses })
        }
    }
}

function Get-TKNetPing {
    <#
    .SYNOPSIS
        Ping (ICMP) : temps de réponse en ms, ou $null sans réponse dans le délai.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Address,

        [Parameter(Mandatory = $true)]
        [int] $TimeoutMs
    )
    $ping = New-Object -TypeName System.Net.NetworkInformation.Ping
    try {
        $reponse = $ping.Send($Address, $TimeoutMs)
        if ($reponse.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
            return [int] $reponse.RoundtripTime
        }
        return $null
    }
    catch {
        return $null
    }
    finally {
        $ping.Dispose()
    }
}

function Resolve-TKNetName {
    <#
    .SYNOPSIS
        Résout un nom par DNS (Resolve-DnsName) et renvoie les réponses (adresses ou cibles).
        Lève une erreur si le nom ne se résout pas.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [ValidateSet('A_AAAA', 'SRV')]
        [string] $Type = 'A_AAAA'
    )
    $reponses = @(Resolve-DnsName -Name $Name -Type $Type -DnsOnly -QuickTimeout -ErrorAction Stop)
    @($reponses | ForEach-Object {
            if ($_.IPAddress) { [string] $_.IPAddress } elseif ($_.NameTarget) { [string] $_.NameTarget }
        })
}

function Test-TKNetTcp {
    <#
    .SYNOPSIS
        Ouvre puis ferme aussitôt une connexion TCP. $true si elle s'établit dans le délai.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $HostName,

        [Parameter(Mandatory = $true)]
        [int] $Port,

        [Parameter(Mandatory = $true)]
        [int] $TimeoutMs
    )
    $client = New-Object -TypeName System.Net.Sockets.TcpClient
    try {
        $tentative = $client.BeginConnect($HostName, $Port, $null, $null)
        if ($tentative.AsyncWaitHandle.WaitOne($TimeoutMs) -and $client.Connected) {
            $client.EndConnect($tentative)
            return $true
        }
        return $false
    }
    catch {
        return $false
    }
    finally {
        $client.Close()
    }
}

function Get-TKNetUserProxy {
    <# .SYNOPSIS Proxy de l'utilisateur (Options Internet) : Enabled, Server, AutoConfig. #>
    [CmdletBinding()]
    param()
    $cle = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    [pscustomobject]@{
        Enabled    = ($null -ne $cle -and [int] $cle.ProxyEnable -eq 1)
        Server     = [string] $(if ($cle) { $cle.ProxyServer })
        AutoConfig = [string] $(if ($cle) { $cle.AutoConfigURL })
    }
}

function Get-TKNetWinHttpValue {
    <# .SYNOPSIS Réglage WinHTTP brut (registre), ou $null s'il est absent (connexion directe). #>
    [CmdletBinding()]
    param()
    $cle = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings\Connections'
    $valeur = Get-ItemProperty -LiteralPath $cle -Name 'WinHttpSettings' -ErrorAction SilentlyContinue
    if ($null -eq $valeur) {
        return $null
    }
    return , ([byte[]] $valeur.WinHttpSettings)
}

function Get-TKNetHostsLine {
    <# .SYNOPSIS Lignes du fichier hosts de Windows. #>
    [CmdletBinding()]
    param()
    $chemin = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
    if (-not (Test-Path -LiteralPath $chemin)) {
        return @()
    }
    @(Get-Content -LiteralPath $chemin -ErrorAction Stop)
}

function Get-TKNetDomain {
    <# .SYNOPSIS Appartenance à un domaine (Win32_ComputerSystem) : PartOfDomain, Domain. #>
    [CmdletBinding()]
    param()
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
    [pscustomobject]@{ PartOfDomain = [bool] $cs.PartOfDomain; Domain = [string] $cs.Domain }
}

function Get-TKNetWlanText {
    <# .SYNOPSIS Sortie de « netsh wlan show interfaces » (lecture seule). #>
    [CmdletBinding()]
    param()
    @(& netsh.exe wlan show interfaces 2>&1 | ForEach-Object { [string] $_ })
}

# --- Analyses (sans accès au système) -----------------------------------------

function ConvertFrom-TKWinHttpSetting {
    <#
    .SYNOPSIS
        Décode la valeur binaire WinHttpSettings : Proxy et Exceptions (vides si connexion directe).
    .DESCRIPTION
        Structure : version (4 octets), compteur (4), drapeaux (4 ; 2 = proxy),
        longueur puis texte du proxy, longueur puis texte des exceptions.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [byte[]] $Bytes
    )
    $direct = [pscustomobject]@{ Proxy = ''; Exceptions = '' }
    if ($null -eq $Bytes -or $Bytes.Length -lt 16) {
        return $direct
    }
    $drapeaux = [System.BitConverter]::ToInt32($Bytes, 8)
    $longueur = [System.BitConverter]::ToInt32($Bytes, 12)
    if (($drapeaux -band 2) -eq 0 -or $longueur -le 0 -or (16 + $longueur) -gt $Bytes.Length) {
        return $direct
    }
    $proxy = [System.Text.Encoding]::ASCII.GetString($Bytes, 16, $longueur)
    $exceptions = ''
    $position = 16 + $longueur
    if (($position + 4) -le $Bytes.Length) {
        $longueurExceptions = [System.BitConverter]::ToInt32($Bytes, $position)
        if ($longueurExceptions -gt 0 -and ($position + 4 + $longueurExceptions) -le $Bytes.Length) {
            $exceptions = [System.Text.Encoding]::ASCII.GetString($Bytes, $position + 4, $longueurExceptions)
        }
    }
    return [pscustomobject]@{ Proxy = $proxy; Exceptions = $exceptions }
}

function ConvertFrom-TKWlanText {
    <#
    .SYNOPSIS
        Analyse « netsh wlan show interfaces » en français ou en anglais.
    .DESCRIPTION
        Une entrée par interface : Nom, Etat, Ssid, Signal (entier, %), Bande, Canal, Debit
        (Mbit/s en réception). Les clés sont reconnues dans les deux langues ; les lettres
        accentuées sont remplacées par « . » dans les motifs, car la console peut les abîmer.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    $cles = [ordered]@{
        Nom    = '^(Nom|Name)$'
        Etat   = '^(.tat|State)$'
        Ssid   = '^SSID$'
        Signal = '^Signal$'
        Bande  = '^(Bande|Band)$'
        Canal  = '^(Canal|Channel)$'
        Debit  = '^(Vitesse de r.+ception|Receive rate)'
    }
    $interfaces = @()
    $courante = $null
    foreach ($ligne in $Lines) {
        if ($ligne -notmatch '^\s*(.+?)\s+:\s?(.*)$') {
            continue
        }
        $cle = $Matches[1].Trim()
        $valeur = $Matches[2].Trim()
        foreach ($nom in $cles.Keys) {
            if ($cle -notmatch $cles[$nom]) {
                continue
            }
            if ($nom -eq 'Nom') {
                $courante = [ordered]@{ Nom = $valeur; Etat = ''; Ssid = ''; Signal = $null; Bande = ''; Canal = ''; Debit = '' }
                $interfaces += $courante
            }
            elseif ($null -ne $courante) {
                if ($nom -eq 'Signal') {
                    if ($valeur -match '(\d+)') {
                        $courante.Signal = [int] $Matches[1]
                    }
                }
                else {
                    $courante[$nom] = $valeur
                }
            }
            break
        }
    }
    @($interfaces | ForEach-Object { [pscustomobject] $_ })
}

function Get-TKNetAdapterCheck {
    <# .SYNOPSIS Cartes réseau actives : vitesse et duplex. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Adapters = @()
    )
    $actives = @($Adapters | Where-Object { [string] $_.Status -eq 'Up' })
    if ($actives.Count -eq 0) {
        return New-TKCheck -Id 'reseau-cartes' -Category 'Carte réseau' -Name 'Cartes réseau actives' -Status Critique `
            -Finding 'Aucune carte réseau n''est connectée.' `
            -Explanation 'Sans carte connectée (câble branché ou Wi-Fi associé), le poste n''a aucun accès au réseau.' `
            -Advice @('Vérifier le câble réseau (voyants de la prise) ou la connexion Wi-Fi.',
                'Vérifier que le Wi-Fi n''est pas coupé (mode avion, touche de fonction du portable).',
                'Essayer une autre prise murale ou un autre câble.')
    }
    $donnees = @($actives | ForEach-Object {
            $duplex = 'inconnu'
            if ($_.FullDuplex -eq $true) { $duplex = 'intégral' } elseif ($_.FullDuplex -eq $false) { $duplex = 'semi (half)' }
            [pscustomobject]@{
                'Carte'       = [string] $_.Name
                'Description' = [string] $_.InterfaceDescription
                'Vitesse'     = [string] $_.LinkSpeed
                'Duplex'      = $duplex
            }
        })
    $lentes = @($actives | Where-Object {
            $_.HardwareInterface -and [string] $_.MediaType -eq '802.3' -and [double] $_.Speed -gt 0 -and [double] $_.Speed -le 100000000
        })
    $semi = @($actives | Where-Object { $_.FullDuplex -eq $false })
    $noms = ($actives | ForEach-Object { "$($_.Name) ($($_.LinkSpeed))" }) -join ', '
    if ($lentes.Count -eq 0 -and $semi.Count -eq 0) {
        return New-TKCheck -Id 'reseau-cartes' -Category 'Carte réseau' -Name 'Cartes réseau actives' -Status OK `
            -Finding "$($actives.Count) carte(s) connectée(s) : $noms." -Data $donnees
    }
    return New-TKCheck -Id 'reseau-cartes' -Category 'Carte réseau' -Name 'Cartes réseau actives' -Status Attention `
        -Finding "Liaison filaire limitée (100 Mbit/s ou moins) ou en semi-duplex : $noms." `
        -Explanation 'Une carte filaire moderne se connecte normalement à 1 Gbit/s en duplex intégral. Une vitesse de 100 Mbit/s ou moins, ou un semi-duplex, vient souvent d''un câble abîmé, d''une prise murale ou d''un vieux commutateur, et rend les transferts lents.' `
        -Advice @('Changer le câble réseau et réessayer (un câble abîmé limite souvent la vitesse à 100 Mbit/s).',
            'Essayer une autre prise murale ou un autre port du commutateur.',
            'Si la vitesse reste basse, escalader en N2 (réglage du port côté commutateur).') -Data $donnees
}

function Get-TKNetApipaCheck {
    <# .SYNOPSIS Adresse automatique 169.254.x.x : le serveur DHCP n'a pas répondu. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Configs = @()
    )
    # Seules les cartes connectées comptent : une carte débranchée (ex. Bluetooth) garde son adresse 169.254.
    $touchees = @($Configs | Where-Object { $_.Connected -and @($_.Ipv4 | Where-Object { $_ -like '169.254.*' }).Count -gt 0 })
    if ($touchees.Count -eq 0) {
        return New-TKCheck -Id 'reseau-apipa' -Category 'Adressage' -Name 'Adresse automatique (APIPA)' -Status OK `
            -Finding 'Aucune carte n''a d''adresse automatique 169.254.x.x.'
    }
    $noms = ($touchees | ForEach-Object { "$($_.Alias) ($(@($_.Ipv4)[0]))" }) -join ', '
    return New-TKCheck -Id 'reseau-apipa' -Category 'Adressage' -Name 'Adresse automatique (APIPA)' -Status Critique -Remediation 'Reset-TKNetworkStack' `
        -Finding "Adresse automatique 169.254.x.x sur : $noms." `
        -Explanation 'Windows s''est donné lui-même une adresse 169.254.x.x car aucun serveur DHCP (box, routeur ou serveur) ne lui a attribué d''adresse. Avec cette adresse, le poste ne peut joindre ni Internet ni les serveurs.' `
        -Advice @('Débrancher puis rebrancher le câble, ou se déconnecter puis se reconnecter au Wi-Fi.',
            'Vérifier que la box ou le routeur fonctionne et que d''autres postes obtiennent une adresse.',
            'Si d''autres postes sont touchés, escalader en N2 (serveur DHCP, étendue pleine). Si ce poste est le seul touché, la correction « Réinitialiser la pile réseau » redemande une adresse.')
}

function Get-TKNetGatewayCheck {
    <# .SYNOPSIS Passerelle par défaut et réponse au ping. #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string] $Gateway,

        $LatencyMs
    )
    if (-not $Gateway) {
        return New-TKCheck -Id 'reseau-passerelle' -Category 'Passerelle' -Name 'Passerelle par défaut' -Status Critique `
            -Finding 'Aucune passerelle par défaut n''est configurée.' `
            -Explanation 'La passerelle (souvent la box ou le routeur) est la porte de sortie vers Internet et les autres réseaux. Sans elle, seul le réseau local est joignable.' `
            -Advice @('Vérifier que la carte obtient bien son adresse par DHCP (vérification APIPA ci-dessus).',
                'Si l''adresse est fixe, vérifier la configuration avec la personne qui gère le réseau.')
    }
    if ($null -ne $LatencyMs) {
        return New-TKCheck -Id 'reseau-passerelle' -Category 'Passerelle' -Name 'Passerelle par défaut' -Status OK `
            -Finding "La passerelle $Gateway répond au ping en $LatencyMs ms."
    }
    return New-TKCheck -Id 'reseau-passerelle' -Category 'Passerelle' -Name 'Passerelle par défaut' -Status Attention `
        -Finding "La passerelle $Gateway ne répond pas au ping." `
        -Explanation 'La passerelle ne répond pas : soit elle est injoignable (câble, Wi-Fi, box éteinte), soit elle est réglée pour ignorer les pings, ce qui arrive sur certains pare-feu. Les vérifications DNS et HTTPS ci-dessous permettent de trancher.' `
        -Advice @('Si la résolution DNS et le test HTTPS réussissent, la passerelle filtre seulement le ping : rien à faire.',
            'Sinon, vérifier la box ou le routeur (allumé, voyants) et le câble ou le Wi-Fi du poste.')
}

function Get-TKNetDnsServerCheck {
    <# .SYNOPSIS Serveurs DNS configurés. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Configs = @()
    )
    $serveurs = @($Configs | ForEach-Object { $_.Dns } | Where-Object { $_ } | Select-Object -Unique)
    if ($serveurs.Count -eq 0) {
        return New-TKCheck -Id 'reseau-dns-configures' -Category 'DNS' -Name 'Serveurs DNS configurés' -Status Critique `
            -Finding 'Aucun serveur DNS n''est configuré.' `
            -Explanation 'Le DNS traduit les noms (sites web, serveurs) en adresses. Sans serveur DNS, presque rien ne fonctionne, même si le réseau est connecté.' `
            -Advice @('Vérifier que la carte obtient sa configuration par DHCP.',
                'Si la configuration est manuelle, demander les adresses DNS à la personne qui gère le réseau.')
    }
    return New-TKCheck -Id 'reseau-dns-configures' -Category 'DNS' -Name 'Serveurs DNS configurés' -Status OK `
        -Finding "Serveur(s) DNS configuré(s) : $($serveurs -join ', ')."
}

function Get-TKNetResolveCheck {
    <# .SYNOPSIS Résolution d'un nom public (example.com). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Name,

        [AllowEmptyCollection()]
        [string[]] $Addresses = @(),

        [string] $ErrorText = ''
    )
    if ($Addresses.Count -gt 0) {
        return New-TKCheck -Id 'reseau-resolution-internet' -Category 'DNS' -Name 'Résolution de noms Internet' -Status OK `
            -Finding "$Name se résout en $(@($Addresses)[0])."
    }
    return New-TKCheck -Id 'reseau-resolution-internet' -Category 'DNS' -Name 'Résolution de noms Internet' -Status Critique -Remediation 'Clear-TKDnsCache' `
        -Finding "Le nom $Name ne se résout pas ($ErrorText)." `
        -Explanation 'Les serveurs DNS n''ont pas répondu ou ne connaissent pas le nom : les sites web ne s''ouvrent pas, alors que le réseau peut être connecté.' `
        -Advice @('Vérifier que les serveurs DNS configurés sont joignables (une box redémarrée met parfois une minute à répondre).',
            'Comparer avec un autre poste du même réseau : si lui aussi échoue, le problème vient de la box ou du serveur DNS.',
            'Lancer la correction « Vider le cache DNS » ; escalader en N2 si le problème persiste.')
}

function Get-TKNetDomainResolveCheck {
    <# .SYNOPSIS Résolution des contrôleurs du domaine Active Directory. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $Domain,

        [AllowEmptyCollection()]
        [string[]] $Targets = @(),

        [string] $ErrorText = ''
    )
    if (-not $Domain.PartOfDomain) {
        return New-TKCheck -Id 'reseau-resolution-domaine' -Category 'DNS' -Name 'Résolution du domaine' -Status Info `
            -Finding "Poste hors domaine (groupe de travail $($Domain.Domain)) : vérification sans objet."
    }
    if ($Targets.Count -gt 0) {
        return New-TKCheck -Id 'reseau-resolution-domaine' -Category 'DNS' -Name 'Résolution du domaine' -Status OK `
            -Finding "Les contrôleurs du domaine $($Domain.Domain) sont trouvés par DNS ($($Targets.Count) réponse(s))."
    }
    return New-TKCheck -Id 'reseau-resolution-domaine' -Category 'DNS' -Name 'Résolution du domaine' -Status Critique -Remediation 'Clear-TKDnsCache' `
        -Finding "Les contrôleurs du domaine $($Domain.Domain) ne sont pas trouvés par DNS ($ErrorText)." `
        -Explanation 'Un poste membre d''un domaine trouve ses contrôleurs de domaine grâce au DNS de l''entreprise. S''il n''y arrive pas, l''ouverture de session, les stratégies de groupe et les lecteurs réseau échouent.' `
        -Advice @('Vérifier que le poste est sur le réseau de l''entreprise ou connecté au VPN.',
            'Vérifier que les serveurs DNS configurés sont ceux de l''entreprise, et non ceux de la box ou des DNS publics.',
            'Après un changement de réseau, lancer la correction « Vider le cache DNS ».',
            'Escalader en N2 si le poste est bien sur le réseau de l''entreprise.')
}

function Get-TKNetHttpsCheck {
    <# .SYNOPSIS Connexion HTTPS sortante (TCP 443). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $HostName,

        [Parameter(Mandatory = $true)]
        [bool] $Reachable,

        [Parameter(Mandatory = $true)]
        [int] $TimeoutMs
    )
    if ($Reachable) {
        return New-TKCheck -Id 'reseau-https-sortant' -Category 'Internet' -Name 'Connexion HTTPS sortante' -Status OK `
            -Finding "Connexion TCP vers $HostName port 443 établie."
    }
    return New-TKCheck -Id 'reseau-https-sortant' -Category 'Internet' -Name 'Connexion HTTPS sortante' -Status Critique `
        -Finding "Connexion TCP vers $HostName port 443 impossible en $([math]::Round($TimeoutMs / 1000, 1)) s." `
        -Explanation 'Le poste ne peut pas ouvrir de connexion vers un site web sécurisé : pas d''accès Internet, pare-feu qui bloque la sortie, ou réseau qui impose un proxy.' `
        -Advice @('Si un proxy est configuré (vérification suivante), vérifier qu''il est attendu sur ce réseau.',
            'Comparer avec un autre poste du même réseau.',
            'Sur un réseau d''entreprise, escalader en N2 (pare-feu ou proxy).')
}

function Get-TKNetProxyCheck {
    <# .SYNOPSIS Proxy WinHTTP et proxy de l'utilisateur, pour information. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        $WinHttp,

        [Parameter(Mandatory = $true)]
        $User
    )
    $elements = @()
    if ($WinHttp.Proxy) {
        $elements += "WinHTTP (système) : $($WinHttp.Proxy)"
    }
    if ($User.Enabled -and $User.Server) {
        $elements += "utilisateur : $($User.Server)"
    }
    if ($User.AutoConfig) {
        $elements += "script de configuration : $($User.AutoConfig)"
    }
    if ($elements.Count -eq 0) {
        return New-TKCheck -Id 'reseau-proxy' -Category 'Internet' -Name 'Proxy' -Status OK `
            -Finding 'Aucun proxy configuré : connexion directe.'
    }
    return New-TKCheck -Id 'reseau-proxy' -Category 'Internet' -Name 'Proxy' -Status Info `
        -Finding "Proxy configuré : $($elements -join ' ; ')." `
        -Explanation 'Un proxy fait passer les connexions web par un serveur intermédiaire. C''est normal en entreprise ; un proxy oublié (ancien employeur, logiciel désinstallé) empêche en revanche d''accéder à Internet hors de ce réseau.' `
        -Advice @('Vérifier avec l''utilisateur ou le responsable informatique que ce proxy est attendu.',
            'Si le poste est utilisé hors de l''entreprise et que le web ne marche pas, signaler ce proxy au N2.')
}

function Get-TKNetHostsCheck {
    <# .SYNOPSIS Entrées actives du fichier hosts, listées sans jugement. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    $entrees = @($Lines | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ })
    if ($entrees.Count -eq 0) {
        return New-TKCheck -Id 'reseau-hosts' -Category 'DNS' -Name 'Fichier hosts' -Status OK `
            -Finding 'Le fichier hosts ne contient aucune entrée active (seulement des commentaires).'
    }
    $donnees = @($entrees | ForEach-Object {
            $parties = @($_ -split '\s+')
            [pscustomobject]@{ 'Adresse' = $parties[0]; 'Noms' = (@($parties | Select-Object -Skip 1) -join ' ') }
        })
    return New-TKCheck -Id 'reseau-hosts' -Category 'DNS' -Name 'Fichier hosts' -Status Info `
        -Finding "Le fichier hosts contient $($entrees.Count) entrée(s) active(s)." `
        -Explanation 'Le fichier hosts force l''adresse de certains noms, avant même le DNS. Il est parfois rempli volontairement (logiciel métier, blocage de publicités) ; une entrée oubliée peut envoyer un site vers une mauvaise adresse.' `
        -Advice @('Relire la liste avec l''utilisateur : chaque entrée doit avoir une raison connue.',
            'Ne rien supprimer sans savoir d''où vient l''entrée ; en cas de doute, escalader en N2.') -Data $donnees
}

function Get-TKNetVpnCheck {
    <# .SYNOPSIS Cartes VPN présentes et connectées. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [object[]] $Adapters = @()
    )
    $vpn = @($Adapters | Where-Object { [string] $_.InterfaceDescription -match $script:TKNetMotifVpn -or [string] $_.Name -match $script:TKNetMotifVpn })
    if ($vpn.Count -eq 0) {
        return New-TKCheck -Id 'reseau-vpn' -Category 'VPN' -Name 'Cartes VPN' -Status Info -Finding 'Aucune carte VPN détectée.'
    }
    $donnees = @($vpn | ForEach-Object { [pscustomobject]@{ 'Carte' = [string] $_.Name; 'Description' = [string] $_.InterfaceDescription; 'État' = [string] $_.Status } })
    $connectees = @($vpn | Where-Object { [string] $_.Status -eq 'Up' })
    $resume = "$($vpn.Count) carte(s) VPN, $($connectees.Count) connectée(s)"
    if ($connectees.Count -gt 0) {
        $resume += ' : ' + (($connectees | ForEach-Object { [string] $_.InterfaceDescription }) -join ', ')
    }
    return New-TKCheck -Id 'reseau-vpn' -Category 'VPN' -Name 'Cartes VPN' -Status Info -Finding "$resume." `
        -Explanation 'Un VPN connecté change le chemin du trafic (DNS, passerelle, proxy de l''entreprise). Pour comprendre un problème réseau, il faut savoir s''il était actif.' `
        -Advice @('Si un problème n''apparaît qu''avec le VPN (ou sans), le noter pour l''escalade N2.') -Data $donnees
}

function Get-TKNetWifiCheck {
    <# .SYNOPSIS Qualité de la connexion Wi-Fi d'après netsh wlan show interfaces. #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]] $Lines = @()
    )
    $texte = $Lines -join "`n"
    if ($texte -match 'location permission|localisation') {
        return New-TKCheck -Id 'reseau-wifi' -Category 'Wi-Fi' -Name 'Qualité du Wi-Fi' -Status NonVerifie `
            -Finding 'Informations Wi-Fi refusées par Windows : la localisation est désactivée.' `
            -Explanation 'Depuis Windows 11 24H2, Windows ne donne le nom du réseau Wi-Fi et la force du signal qu''aux programmes autorisés à utiliser la localisation.' `
            -Advice @('Consulter la force du signal dans l''icône Wi-Fi de la barre des tâches.',
                'Avec l''accord de l''utilisateur, autoriser la localisation pour les applications de bureau (Paramètres > Confidentialité > Localisation), puis relancer.')
    }
    $connectees = @(ConvertFrom-TKWlanText -Lines $Lines | Where-Object { $_.Ssid })
    if ($connectees.Count -eq 0) {
        return New-TKCheck -Id 'reseau-wifi' -Category 'Wi-Fi' -Name 'Qualité du Wi-Fi' -Status Info `
            -Finding 'Aucune connexion Wi-Fi active (poste en filaire, ou sans Wi-Fi).'
    }
    $w = $connectees[0]
    $constat = "Wi-Fi « $($w.Ssid) » : signal $($w.Signal) %, bande $($w.Bande), canal $($w.Canal), débit $($w.Debit) Mbit/s."
    $donnees = [ordered]@{ 'Réseau' = $w.Ssid; 'Signal' = "$($w.Signal) %"; 'Bande' = $w.Bande; 'Canal' = $w.Canal; 'Débit (Mbit/s)' = $w.Debit }
    if ($null -eq $w.Signal) {
        return New-TKCheck -Id 'reseau-wifi' -Category 'Wi-Fi' -Name 'Qualité du Wi-Fi' -Status NonVerifie `
            -Finding "Wi-Fi « $($w.Ssid) » : force du signal illisible." -Data $donnees
    }
    if ($w.Signal -ge (Get-TKThreshold -Name 'WifiSignalAttentionPct')) {
        return New-TKCheck -Id 'reseau-wifi' -Category 'Wi-Fi' -Name 'Qualité du Wi-Fi' -Status OK -Finding $constat -Data $donnees
    }
    $statut = 'Attention'
    if ($w.Signal -lt (Get-TKThreshold -Name 'WifiSignalCritiquePct')) {
        $statut = 'Critique'
    }
    return New-TKCheck -Id 'reseau-wifi' -Category 'Wi-Fi' -Name 'Qualité du Wi-Fi' -Status $statut -Finding "Signal faible. $constat" `
        -Explanation 'Avec un signal faible, la connexion devient lente et instable : coupures, visioconférences hachées, fichiers longs à ouvrir.' `
        -Advice @('Rapprocher le poste de la borne Wi-Fi, ou éloigner les obstacles (murs épais, métal, micro-ondes).',
            'Si possible, utiliser un câble réseau pour le travail sur place.',
            'Sur la bande 2,4 GHz, préférer le réseau 5 GHz s''il existe (plus rapide, moins encombré, mais de portée plus courte).',
            'Si tout un bureau est touché, escalader en N2 (couverture Wi-Fi à revoir).') -Data $donnees
}

# --- Définitions et point d'entrée ---------------------------------------------

function Get-TKNetworkChecks {
    <# .SYNOPSIS Définitions des vérifications du module. #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'reseau-cartes'; Category = 'Carte réseau'; Name = 'Cartes réseau actives'; Script = {
                Get-TKNetAdapterCheck -Adapters @(Get-TKNetAdapterList) }
        },
        @{ Id = 'reseau-apipa'; Category = 'Adressage'; Name = 'Adresse automatique (APIPA)'; Remediation = 'Reset-TKNetworkStack'; Script = {
                Get-TKNetApipaCheck -Configs @(Get-TKNetIpConfig) }
        },
        @{ Id = 'reseau-passerelle'; Category = 'Passerelle'; Name = 'Passerelle par défaut'; Script = {
                $passerelle = [string] (@(Get-TKNetIpConfig | ForEach-Object { $_.Gateways } | Where-Object { $_ }) | Select-Object -First 1)
                $delai = $null
                if ($passerelle) {
                    $delai = Get-TKNetPing -Address $passerelle -TimeoutMs (Get-TKThreshold -Name 'PingDelaiMs')
                }
                Get-TKNetGatewayCheck -Gateway $passerelle -LatencyMs $delai }
        },
        @{ Id = 'reseau-dns-configures'; Category = 'DNS'; Name = 'Serveurs DNS configurés'; Script = {
                Get-TKNetDnsServerCheck -Configs @(Get-TKNetIpConfig) }
        },
        @{ Id = 'reseau-resolution-internet'; Category = 'DNS'; Name = 'Résolution de noms Internet'; Remediation = 'Clear-TKDnsCache'; Script = {
                $adresses = @()
                $erreur = ''
                try {
                    $adresses = @(Resolve-TKNetName -Name $script:TKNetCible)
                }
                catch {
                    $erreur = $_.Exception.Message
                }
                Get-TKNetResolveCheck -Name $script:TKNetCible -Addresses $adresses -ErrorText $erreur }
        },
        @{ Id = 'reseau-resolution-domaine'; Category = 'DNS'; Name = 'Résolution du domaine'; Remediation = 'Clear-TKDnsCache'; Script = {
                $domaine = Get-TKNetDomain
                $cibles = @()
                $erreur = ''
                if ($domaine.PartOfDomain) {
                    try {
                        $cibles = @(Resolve-TKNetName -Name ('_ldap._tcp.dc._msdcs.' + $domaine.Domain) -Type SRV)
                    }
                    catch {
                        $erreur = $_.Exception.Message
                    }
                }
                Get-TKNetDomainResolveCheck -Domain $domaine -Targets $cibles -ErrorText $erreur }
        },
        @{ Id = 'reseau-hosts'; Category = 'DNS'; Name = 'Fichier hosts'; Script = {
                Get-TKNetHostsCheck -Lines @(Get-TKNetHostsLine) }
        },
        @{ Id = 'reseau-https-sortant'; Category = 'Internet'; Name = 'Connexion HTTPS sortante'; Script = {
                $delai = Get-TKThreshold -Name 'ConnexionDelaiMs'
                Get-TKNetHttpsCheck -HostName $script:TKNetCible -TimeoutMs $delai `
                    -Reachable (Test-TKNetTcp -HostName $script:TKNetCible -Port 443 -TimeoutMs $delai) }
        },
        @{ Id = 'reseau-proxy'; Category = 'Internet'; Name = 'Proxy'; Script = {
                Get-TKNetProxyCheck -WinHttp (ConvertFrom-TKWinHttpSetting -Bytes (Get-TKNetWinHttpValue)) -User (Get-TKNetUserProxy) }
        },
        @{ Id = 'reseau-vpn'; Category = 'VPN'; Name = 'Cartes VPN'; Script = {
                Get-TKNetVpnCheck -Adapters @(Get-TKNetAdapterList) }
        },
        @{ Id = 'reseau-wifi'; Category = 'Wi-Fi'; Name = 'Qualité du Wi-Fi'; Script = {
                Get-TKNetWifiCheck -Lines @(Get-TKNetWlanText) }
        }
    )
}

function Invoke-TKNetworkDiagnostic {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 hors Windows. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Report = 'Html'
    )
    if (-not (Test-TKIsWindows)) {
        Write-TKLog -Level Warning -Message 'Ce module ne fonctionne que sous Windows.'
        return 2
    }
    return (Invoke-TKDiagnostic -Title 'Réseau approfondi' -ModuleId 'Test-TKNetworkDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKNetworkChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKNetworkDiagnostic -Report $Report)
}
