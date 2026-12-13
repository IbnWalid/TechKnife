# .TOOLKIT
# Name: Fiche système
# Category: Inventaire
# Level: N1
# Platform: Windows
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Résumé du système, du processeur, de la mémoire, des disques et des cartes réseau.
# .ENDTOOLKIT

<#
.SYNOPSIS
    Fiche système : OS, processeur, mémoire, temps de fonctionnement, disques et réseau.
.DESCRIPTION
    Module en lecture seule : il consulte les classes CIM de Windows (Get-CimInstance),
    note chaque lecture dans le journal d'intervention (type « Consultation ») et produit
    un rapport lisible par le client. Aucune modification de la machine.
.PARAMETER DryRun
    Simulation. Le module ne modifie rien : la lecture a lieu normalement.
.PARAMETER Force
    Sans effet (aucune confirmation nécessaire) ; présent pour respecter le contrat des modules.
.PARAMETER Report
    Html (par défaut), Txt, Both ou None.
.EXAMPLE
    .\Get-TKSystemInfo.ps1 -Report Both
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Force',
    Justification = 'Paramètre imposé par le contrat des modules ; module en lecture seule, sans confirmation.')]
[CmdletBinding()]
param(
    [switch] $DryRun,

    [switch] $Force,

    [ValidateSet('Html', 'Txt', 'Both', 'None')]
    [string] $Report = 'Html'
)

Import-Module -Name (Join-Path (Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'core') 'TechKnife.Core.psm1')
$script:TKNomModule = 'Fiche système'
$script:TKDossierModule = $PSScriptRoot

function Get-TKCimLecture {
    <#
    .SYNOPSIS
        Lit une classe CIM et note la lecture dans le journal d'intervention.
    .OUTPUTS
        Table de hachage : Ok, Donnees, Erreur.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $ClassName,

        [string] $Filter,

        [Parameter(Mandatory = $true)]
        [string] $Libelle
    )

    $parametres = @{ ClassName = $ClassName; ErrorAction = 'Stop' }
    if ($Filter) {
        $parametres.Filter = $Filter
    }
    try {
        $donnees = @(Get-CimInstance @parametres)
        Write-TKIntervention -Action "Lecture : $Libelle" -Cible $ClassName -Type Consultation -Resultat 'OK' -Module $script:TKNomModule
        return @{ Ok = $true; Donnees = $donnees; Erreur = $null }
    }
    catch {
        $message = $_.Exception.Message
        Write-TKLog -Level Warning -Message "$Libelle illisible : $message"
        Write-TKIntervention -Action "Lecture : $Libelle" -Cible $ClassName -Type Consultation -Resultat "Échec : $message" -Module $script:TKNomModule
        return @{ Ok = $false; Donnees = @(); Erreur = $message }
    }
}

function Format-TKTaille {
    <#
    .SYNOPSIS
        Met en forme une taille en octets (Go, ou Mo en dessous de 1 Go).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [double] $Octets
    )

    if ($Octets -ge 1GB) {
        return ('{0:0.#} Go' -f ($Octets / 1GB))
    }
    return ('{0:0} Mo' -f ($Octets / 1MB))
}

function New-TKSectionIllisible {
    <#
    .SYNOPSIS
        Section « Attention » pour une information qui n'a pas pu être lue.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Construit un objet en mémoire, ne modifie rien.')]
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string] $Titre,
        [string] $Erreur
    )

    return @{
        Title   = $Titre
        Summary = 'Cette information n''a pas pu être lue sur la machine.'
        Data    = $Erreur
        Status  = 'Attention'
    }
}

function Get-TKSystemInfoSection {
    <#
    .SYNOPSIS
        Lit la machine et renvoie les sections du rapport (Système, Processeur, Mémoire,
        Démarrage, Disques, Réseau).
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $os = Get-TKCimLecture -ClassName 'Win32_OperatingSystem' -Libelle 'système d''exploitation'
    $cs = Get-TKCimLecture -ClassName 'Win32_ComputerSystem' -Libelle 'modèle de l''ordinateur'
    $cpu = Get-TKCimLecture -ClassName 'Win32_Processor' -Libelle 'processeur'
    $disques = Get-TKCimLecture -ClassName 'Win32_LogicalDisk' -Filter 'DriveType=3' -Libelle 'disques locaux'
    $reseau = Get-TKCimLecture -ClassName 'Win32_NetworkAdapterConfiguration' -Filter 'IPEnabled=True' -Libelle 'cartes réseau'

    # Système
    if ($os.Ok) {
        $o = $os.Donnees[0]
        $donnees = [ordered]@{}
        if ($cs.Ok) {
            $c = $cs.Donnees[0]
            $donnees['Nom de la machine'] = $c.Name
            $donnees['Fabricant'] = $c.Manufacturer
            $donnees['Modèle'] = $c.Model
        }
        $donnees['Système'] = $o.Caption
        $donnees['Version'] = "$($o.Version) (build $($o.BuildNumber))"
        $donnees['Architecture'] = $o.OSArchitecture
        @{ Title = 'Système'; Summary = "La machine fonctionne sous $($o.Caption)."; Data = $donnees; Status = 'OK' }
    }
    else {
        New-TKSectionIllisible -Titre 'Système' -Erreur $os.Erreur
    }

    # Processeur
    if ($cpu.Ok) {
        $p = $cpu.Donnees[0]
        @{
            Title   = 'Processeur'
            Summary = "Processeur $($p.Name)."
            Data    = [ordered]@{ 'Modèle' = $p.Name; 'Cœurs' = $p.NumberOfCores; 'Processeurs logiques' = $p.NumberOfLogicalProcessors }
            Status  = 'OK'
        }
    }
    else {
        New-TKSectionIllisible -Titre 'Processeur' -Erreur $cpu.Erreur
    }

    # Mémoire et démarrage (lus dans Win32_OperatingSystem)
    if ($os.Ok) {
        $o = $os.Donnees[0]
        $total = [double] $o.TotalVisibleMemorySize * 1KB
        $libre = [double] $o.FreePhysicalMemory * 1KB
        $pourcent = 0
        if ($total -gt 0) {
            $pourcent = [math]::Round(100 * $libre / $total)
        }
        $statut = 'OK'
        $resume = "La mémoire est suffisante : $pourcent % est libre."
        if ((100 - $pourcent) -ge (Get-TKThreshold -Name 'MemoireUtiliseeAttentionPct')) {
            $statut = 'Attention'
            $resume = "La mémoire est presque saturée ($pourcent % libre) : la machine peut ralentir."
        }
        @{
            Title   = 'Mémoire'
            Summary = $resume
            Data    = [ordered]@{ 'Mémoire totale' = (Format-TKTaille $total); 'Mémoire libre' = ((Format-TKTaille $libre) + " ($pourcent %)") }
            Status  = $statut
        }

        $demarrage = [datetime] $o.LastBootUpTime
        $duree = (Get-Date) - $demarrage
        $statut = 'OK'
        $resume = "La machine a redémarré il y a $([int] $duree.TotalDays) jour(s)."
        if ($duree.TotalDays -gt (Get-TKThreshold -Name 'UptimeAttentionJours')) {
            $statut = 'Attention'
            $resume = "La machine n'a pas redémarré depuis $([int] $duree.TotalDays) jours : un redémarrage est conseillé pour appliquer les mises à jour."
        }
        @{
            Title   = 'Démarrage'
            Summary = $resume
            Data    = [ordered]@{
                'Dernier démarrage'      = $demarrage.ToString('dd/MM/yyyy HH:mm')
                'Temps de fonctionnement' = ('{0} j {1} h' -f [int] [math]::Floor($duree.TotalDays), $duree.Hours)
            }
            Status  = $statut
        }
    }
    else {
        New-TKSectionIllisible -Titre 'Mémoire' -Erreur $os.Erreur
        New-TKSectionIllisible -Titre 'Démarrage' -Erreur $os.Erreur
    }

    # Disques
    if ($disques.Ok) {
        $lignes = @()
        $statut = 'OK'
        $alertes = @()
        foreach ($d in $disques.Donnees) {
            # Volume sans taille lisible (BitLocker verrouillé, RAW) : listé, sans fausse alerte.
            if (-not $d.Size) {
                $lignes += [pscustomobject]@{
                    'Lecteur' = $d.DeviceID; 'Nom' = $d.VolumeName; 'Taille' = 'illisible'; 'Libre' = 'illisible'; '% libre' = 'illisible'
                }
                continue
            }
            $pourcent = 0
            if ($d.Size -gt 0) {
                $pourcent = [math]::Round(100 * [double] $d.FreeSpace / [double] $d.Size)
            }
            if ($pourcent -lt (Get-TKThreshold -Name 'DisqueLibreCritiquePct')) {
                $statut = 'Critique'
                $alertes += $d.DeviceID
            }
            elseif ($pourcent -lt (Get-TKThreshold -Name 'DisqueLibreAttentionPct') -and $statut -ne 'Critique') {
                $statut = 'Attention'
                $alertes += $d.DeviceID
            }
            $lignes += [pscustomobject]@{
                'Lecteur'  = $d.DeviceID
                'Nom'      = $d.VolumeName
                'Taille'   = Format-TKTaille ([double] $d.Size)
                'Libre'    = Format-TKTaille ([double] $d.FreeSpace)
                '% libre'  = "$pourcent %"
            }
        }
        $resume = 'L''espace disque est suffisant.'
        if ($statut -eq 'Attention') {
            $resume = "Espace disque à surveiller ($($alertes -join ', ')) : prévoir un nettoyage."
        }
        elseif ($statut -eq 'Critique') {
            $resume = "Espace disque presque épuisé ($($alertes -join ', ')) : la machine risque de mal fonctionner."
        }
        @{ Title = 'Disques'; Summary = $resume; Data = $lignes; Status = $statut }
    }
    else {
        New-TKSectionIllisible -Titre 'Disques' -Erreur $disques.Erreur
    }

    # Réseau
    if ($reseau.Ok) {
        $lignes = @()
        foreach ($carte in $reseau.Donnees) {
            $lignes += [pscustomobject]@{
                'Carte'      = $carte.Description
                'Adresse IP' = (@($carte.IPAddress) -join ', ')
                'Passerelle' = (@($carte.DefaultIPGateway) -join ', ')
                'DNS'        = (@($carte.DNSServerSearchOrder) -join ', ')
                'DHCP'       = $(if ($carte.DHCPEnabled) { 'oui' } else { 'non' })
                'MAC'        = $carte.MACAddress
            }
        }
        $statut = 'OK'
        $resume = "$($lignes.Count) carte(s) réseau active(s)."
        if ($lignes.Count -eq 0) {
            $statut = 'Attention'
            $resume = 'Aucune carte réseau active : la machine n''est pas connectée.'
        }
        @{ Title = 'Réseau'; Summary = $resume; Data = $lignes; Status = $statut }
    }
    else {
        New-TKSectionIllisible -Titre 'Réseau' -Erreur $reseau.Erreur
    }
}

function Invoke-TKSystemInfo {
    <#
    .SYNOPSIS
        Point d'entrée du module : lecture, journal d'intervention, rapport.
    .OUTPUTS
        Code retour : 0 OK, 1 erreur, 2 prérequis manquant (hors Windows).
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Root,

        [ValidateSet('Html', 'Txt', 'Both', 'None')]
        [string] $Report = 'Html',

        [switch] $DryRun
    )

    if (-not (Test-TKIsWindows)) {
        Write-TKConsole -Level Error -Message 'La fiche système est réservée à Windows (voir modules/linux sous Linux).'
        return 2
    }
    if (-not $Root) {
        $Root = $env:TK_ROOT
    }
    if (-not $Root) {
        $Root = Split-Path -Parent (Split-Path -Parent $script:TKDossierModule)
    }
    try {
        $null = Initialize-TKEnvironment -Root $Root
        if ($DryRun) {
            Write-TKLog -Level Info -Message 'Simulation : ce module ne fait que lire, la lecture a lieu normalement.'
        }
        Write-TKLog -Level Info -Message 'Lecture des informations système...'
        $sections = @(Get-TKSystemInfoSection)
        foreach ($section in $sections) {
            Write-TKLog -Level Info -Message ("$($section.Title) : $($section.Summary)")
        }
        if ($Report -ne 'None') {
            foreach ($fichier in @(New-TKReport -Title 'Fiche système' -Sections $sections -Format $Report)) {
                Write-TKLog -Level Success -Message "Rapport : $($fichier.FullName)"
            }
        }
        return 0
    }
    catch {
        Write-TKLog -Level Error -Message "Fiche système interrompue : $($_.Exception.Message)"
        return 1
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKSystemInfo -Report $Report -DryRun:$DryRun)
}
