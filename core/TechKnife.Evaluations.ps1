# Évaluations partagées par plusieurs modules de diagnostic (fichier chargé par
# TechKnife.Core.psm1). Chaque fonction reçoit des données déjà lues et renvoie une
# vérification (New-TKCheck) : aucun accès au système ici, tout est testable.
# L'identifiant (-Id) est fourni par le module, pour que chaque rapport garde ses noms.

function Get-TKUptimeCheck {
    <#
    .SYNOPSIS
        Temps depuis le dernier démarrage complet (modules Performance et Serveur).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [Parameter(Mandatory = $true)]
        [datetime] $LastBoot,

        $FastStartup
    )
    $jours = [int] [math]::Floor(((Get-Date) - $LastBoot).TotalDays)
    $seuil = Get-TKThreshold -Name 'UptimeAttentionJours'
    $date = $LastBoot.ToString('dd/MM/yyyy HH:mm')
    if ($jours -le $seuil) {
        return New-TKCheck -Id $Id -Category 'Démarrage' -Name 'Temps depuis le démarrage' -Status OK `
            -Finding "Dernier démarrage complet il y a $jours jour(s) (le $date)."
    }
    $conseils = @('Enregistrer le travail en cours, puis choisir « Redémarrer » (et non « Arrêter »).',
        'Après le redémarrage, relancer ce diagnostic pour vérifier que le temps est remis à zéro.')
    $explication = 'Un poste qui ne redémarre jamais accumule des mises à jour en attente et de la mémoire mal libérée : il ralentit et reste exposé à des failles déjà corrigées.'
    if ($FastStartup) {
        $explication += ' Le démarrage rapide est activé : « Arrêter » ne remet pas Windows à zéro, seul « Redémarrer » le fait.'
    }
    return New-TKCheck -Id $Id -Category 'Démarrage' -Name 'Temps depuis le démarrage' -Status Attention `
        -Finding "Pas de démarrage complet depuis $jours jours (le $date)." -Explanation $explication -Advice $conseils
}


function Get-TKAutoServiceCheck {
    <#
    .SYNOPSIS
        Services automatiques arrêtés. Souvent normal : arrêt de lui-même (code 0), jamais
        lancé depuis le démarrage (code 1077) ou démarrage différé. Un service non différé
        arrêté sur un autre code est considéré comme en échec.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [AllowEmptyCollection()]
        [object[]] $Services = @()
    )
    if ($Services.Count -eq 0) {
        return New-TKCheck -Id $Id -Category 'Services' -Name 'Services automatiques arrêtés' -Status OK `
            -Finding 'Tous les services en démarrage automatique tournent.'
    }
    $donnees = @($Services | ForEach-Object {
            [pscustomobject]@{ 'Service' = [string] $_.Name; 'Nom affiché' = [string] $_.DisplayName; 'État' = [string] $_.State; 'Code de sortie' = [string] $_.ExitCode; 'Différé' = [string] [bool] $_.DelayedAutoStart }
        })
    $echecs = @($Services | Where-Object { @(0, 1077) -notcontains [int] $_.ExitCode -and -not $_.DelayedAutoStart })
    if ($echecs.Count -eq 0) {
        return New-TKCheck -Id $Id -Category 'Services' -Name 'Services automatiques arrêtés' -Status Info `
            -Finding "$($Services.Count) service(s) automatique(s) arrêté(s), sans signe d'échec." `
            -Explanation 'Beaucoup de services se lancent au démarrage puis s''arrêtent d''eux-mêmes une fois leur travail fini (mises à jour, licences), ou démarrent en différé : c''est normal.' `
            -Advice @('Aucune action nécessaire sauf si l''utilisateur signale un problème lié à l''un de ces services.') -Data $donnees
    }
    $noms = ($echecs | Select-Object -First 3 | ForEach-Object { [string] $_.DisplayName }) -join ', '
    return New-TKCheck -Id $Id -Category 'Services' -Name 'Services automatiques arrêtés' -Status Attention `
        -Finding "$($echecs.Count) service(s) automatique(s) arrêté(s) sur une erreur : $noms." `
        -Explanation 'Un service censé démarrer seul s''est arrêté en signalant une erreur : la fonction qu''il assure (impression, sauvegarde, logiciel métier...) peut ne plus marcher.' `
        -Advice @('Noter le nom du service et son code de sortie.',
            'Chercher dans le journal Système l''erreur du « Service Control Manager » à la même heure.',
            'Escalader en N2 si le service concerne un logiciel métier ou la sécurité (la relance d''un service sera proposée par un module de correction).') -Data $donnees
}


function Get-TKVolumeSpaceCheck {
    <#
    .SYNOPSIS
        Espace libre de chaque volume local (Win32_LogicalDisk : DeviceID, VolumeName, Size, FreeSpace).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Id,

        [AllowEmptyCollection()]
        [object[]] $Volumes = @()
    )
    $attention = Get-TKThreshold -Name 'DisqueLibreAttentionPct'
    $critique = Get-TKThreshold -Name 'DisqueLibreCritiquePct'
    $lignes = @()
    foreach ($v in @($Volumes | Where-Object { [double] $_.Size -gt 0 })) {
        $pct = [int] [math]::Floor(100 * [double] $v.FreeSpace / [double] $v.Size)
        $niveau = 'OK'
        if ($pct -lt $critique) { $niveau = 'Critique' } elseif ($pct -lt $attention) { $niveau = 'Attention' }
        $lignes += [pscustomobject]@{
            'Volume'     = [string] $v.DeviceID
            'Nom'        = [string] $v.VolumeName
            'Taille (Go)' = [string] [math]::Round([double] $v.Size / 1GB, 1)
            'Libre (Go)' = [string] [math]::Round([double] $v.FreeSpace / 1GB, 1)
            'Libre (%)'  = [string] $pct
            'État'       = $niveau
        }
    }
    if ($lignes.Count -eq 0) {
        return New-TKCheck -Id $Id -Category 'Espace disque' -Name 'Espace libre des volumes' -Status NonVerifie `
            -Finding 'Aucun volume local lisible.'
    }
    $resume = ($lignes | ForEach-Object { "$($_.Volume) $($_.'Libre (Go)') Go libres ($($_.'Libre (%)') %)" }) -join ', '
    $statut = 'OK'
    if (@($lignes | Where-Object { $_.'État' -eq 'Critique' }).Count -gt 0) { $statut = 'Critique' }
    elseif (@($lignes | Where-Object { $_.'État' -eq 'Attention' }).Count -gt 0) { $statut = 'Attention' }
    if ($statut -eq 'OK') {
        return New-TKCheck -Id $Id -Category 'Espace disque' -Name 'Espace libre des volumes' -Status OK -Finding "$resume." -Data $lignes
    }
    return New-TKCheck -Id $Id -Category 'Espace disque' -Name 'Espace libre des volumes' -Status $statut `
        -Finding "Espace libre faible : $((@($lignes | Where-Object { $_.'État' -ne 'OK' }) | ForEach-Object { "$($_.Volume) $($_.'Libre (Go)') Go libres ($($_.'Libre (%)') %)" }) -join ', ')." `
        -Explanation "Un volume presque plein ralentit Windows, empêche les mises à jour de s'installer et peut faire échouer l'enregistrement de documents. Seuils : à surveiller sous $attention %, critique sous $critique % d'espace libre." `
        -Advice @('Regarder la vérification « Dossiers volumineux » ci-dessous pour trouver ce qui prend de la place.',
            'Avec l''utilisateur, vider la corbeille et trier le dossier Téléchargements.',
            'Le nettoyage des fichiers temporaires sera proposé par un module de correction ; escalader en N2 si l''espace reste insuffisant (disque à agrandir).') -Data $lignes
}
