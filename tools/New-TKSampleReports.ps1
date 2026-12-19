<#
.SYNOPSIS
    Génère les exemples de rapports anonymisés de docs/exemples/ à partir de données fictives.
.DESCRIPTION
    Produit, avec les vraies fonctions du core (New-TKReport, Export-TKIntervention) :
      - le rapport du bilan rapide, en HTML et en texte ;
      - un journal d'intervention (JSON Lines) avec une consultation, une simulation et une
        modification, et son résumé pour le client, en HTML et en texte.

    Toutes les données sont fictives : machine PC-DEMO-01, domaine exemple.local, utilisateur
    technicien, adresses des plages de documentation (RFC 5737). Le nom de la machine et la
    date réels, que le core écrit dans l'en-tête des rapports, sont remplacés par des valeurs
    fixes : deux générations successives donnent les mêmes fichiers. Un test le vérifie
    (tests/pester/Exemples.Tests.ps1).
.PARAMETER OutputDirectory
    Dossier de sortie. Par défaut : docs/exemples du dépôt.
.EXAMPLE
    pwsh -NoProfile -File tools/New-TKSampleReports.ps1
#>
[CmdletBinding()]
param(
    [string] $OutputDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$racineDepot = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) {
    $OutputDirectory = [System.IO.Path]::Combine($racineDepot, 'docs', 'exemples')
}
Import-Module (Join-Path (Join-Path $racineDepot 'core') 'TechKnife.Core.psm1') -Force

# Valeurs fictives communes à tous les exemples.
$session = '20261201-093000-a1b2c3'
$machine = 'PC-DEMO-01'
$utilisateur = 'technicien'
$dateAffichee = '01/12/2026 09:30'
$dateDemarrage = '28/11/2026 07:30'

# Session de travail dans un dossier temporaire : rien n'est écrit dans logs/ ou reports/ du dépôt.
$travail = Join-Path ([System.IO.Path]::GetTempPath()) ('TechKnife-exemples-' + [guid]::NewGuid().ToString('N'))
$ancienModule = $env:TK_MODULE
try {
    $env:TK_MODULE = $null
    $environnement = Initialize-TKEnvironment -Root $travail -SessionId $session

    # --- Bilan rapide : vérifications fictives, évaluées par les vraies fonctions partagées ---
    $Go = [double] 1GB
    $checks = @(
        Get-TKVolumeSpaceCheck -Id 'performance-disques' -Remediation 'Clear-TKTempFiles' -Volumes @(
            [pscustomobject]@{ DeviceID = 'C:'; VolumeName = 'Système'; Size = 237 * $Go; FreeSpace = 38 * $Go },
            [pscustomobject]@{ DeviceID = 'D:'; VolumeName = 'Données'; Size = 931 * $Go; FreeSpace = 512 * $Go }
        )
        Get-TKUptimeCheck -Id 'performance-uptime' -LastBoot ((Get-Date).AddDays(-3).AddHours(-2)) -FastStartup $false
        New-TKCheck -Id 'performance-memoire' -Category 'Mémoire' -Name 'Mémoire vive' -Status OK `
            -Finding '16 Go installés, 58 % utilisés.' `
            -Explanation 'La mémoire vive disponible suffit au travail courant.'
        New-TKCheck -Id 'reseau-passerelle' -Category 'Passerelle' -Name 'Passerelle par défaut' -Status OK `
            -Finding 'La passerelle 192.0.2.1 répond (2 ms).' `
            -Explanation 'La passerelle relie le poste au reste du réseau et à Internet.' `
            -Data ([ordered]@{ 'Carte' = 'Ethernet'; 'Adresse IP' = '192.0.2.25/24'; 'Passerelle' = '192.0.2.1'; 'DNS' = '192.0.2.10, 192.0.2.11' })
        New-TKCheck -Id 'reseau-resolution-internet' -Category 'DNS' -Name 'Résolution de noms Internet' -Status Attention `
            -Finding 'example.com est résolu, mais en 1 850 ms (seuil : 1 000 ms).' `
            -Explanation 'Une résolution de noms lente donne l''impression qu''Internet « rame » à chaque nouvelle page.' `
            -Advice @('Vider le cache DNS (correction proposée).', 'Si la lenteur persiste, vérifier les serveurs DNS 192.0.2.10 et 192.0.2.11.', 'Escalader en N2 si plusieurs postes sont touchés.') `
            -Remediation 'Clear-TKDnsCache'
        New-TKCheck -Id 'domaine-canal-securise' -Category 'Domaine' -Name 'Domaine et canal sécurisé' -Status OK `
            -Finding 'Le poste est membre du domaine exemple.local et le canal sécurisé est valide.' `
            -Explanation 'Sans canal sécurisé, les ouvertures de session sur le domaine échouent.'
        New-TKCheck -Id 'domaine-heure' -Category 'Heure' -Name 'Décalage d''heure' -Status OK `
            -Finding 'Écart de 0,4 s avec le contrôleur de domaine.' `
            -Explanation 'Au-delà de 5 minutes d''écart, l''authentification Kerberos est refusée.'
        New-TKCheck -Id 'maj-dernier-correctif' -Category 'Mises à jour' -Name 'Dernier correctif installé' -Status Critique `
            -Finding 'Dernier correctif installé il y a 74 jours.' `
            -Explanation 'Un poste qui ne reçoit plus de correctifs reste exposé aux failles corrigées depuis.' `
            -Advice @('Lancer Windows Update et noter l''erreur éventuelle.', 'Proposer la correction « Réparer Windows Update ».', 'Escalader en N2 si l''échec persiste.') `
            -Remediation 'Repair-TKWindowsUpdate'
        New-TKCheck -Id 'impression-spouleur' -Category 'Spouleur' -Name 'Spouleur d''impression' -Status OK `
            -Finding 'Le service est démarré, aucun travail bloqué.' `
            -Explanation 'Le spouleur gère les files d''attente de toutes les imprimantes.'
        New-TKCheck -Id 'materiel-peripheriques' -Category 'Périphériques' -Name 'Périphériques en erreur' -Status OK `
            -Finding 'Aucun périphérique en erreur dans le Gestionnaire de périphériques.' `
            -Explanation 'Un pilote manquant ou en erreur peut rendre un périphérique inutilisable.'
        New-TKCheck -Id 'securite-antivirus' -Category 'Protection' -Name 'Antivirus' -Status OK `
            -Finding 'Microsoft Defender Antivirus est actif et à jour (signatures de moins de 24 h).' `
            -Explanation 'Un antivirus actif et à jour protège le poste contre les menaces connues.'
        New-TKCheck -Id 'evenements-arrets-inattendus' -Category 'Événements' -Name 'Arrêts inattendus' -Status NonVerifie `
            -Finding 'Journal Système illisible sans droits administrateur.' `
            -Explanation 'Relancer TechKnife en administrateur pour vérifier ce point.'
    )
    $rapports = @(foreach ($format in @('Html', 'Txt')) {
            New-TKReport -Title 'Bilan rapide' -Checks $checks -Format $format -OutputDirectory $environnement.ReportDir
        })

    # --- Journal d'intervention fictif : une consultation, une simulation, une modification ---
    $entrees = @(
        [ordered]@{ horodatage = '2026-12-01T09:31:12.000+01:00'; module = 'Bilan rapide'; action = 'Bilan rapide : 12 vérifications (1 critique, 2 à surveiller)'; cible = $machine; type = 'Consultation'; resultat = 'OK' }
        [ordered]@{ horodatage = '2026-12-01T09:33:40.000+01:00'; module = 'Clear-TKDnsCache'; action = 'Vider le cache DNS du poste'; cible = 'Cache DNS'; type = 'Simulation'; resultat = 'Simulé : rien n''a été modifié' }
        [ordered]@{ horodatage = '2026-12-01T09:34:05.000+01:00'; module = 'Clear-TKDnsCache'; action = 'Vider le cache DNS du poste'; cible = 'Cache DNS'; type = 'Modification'; resultat = 'Réussi : cache DNS vidé (184 entrées)' }
        [ordered]@{ horodatage = '2026-12-01T09:34:09.000+01:00'; module = 'Clear-TKDnsCache'; action = 'État après correction : Résolution de noms Internet'; cible = 'example.com'; type = 'Consultation'; resultat = 'OK : résolu en 38 ms' }
    )
    $lignes = foreach ($e in $entrees) {
        $complet = [ordered]@{ horodatage = $e.horodatage; machine = $machine; utilisateur = $utilisateur }
        foreach ($cle in @('module', 'action', 'cible', 'type', 'resultat')) {
            $complet[$cle] = $e[$cle]
        }
        # Windows PowerShell 5.1 écrit l'apostrophe « \u0027 », PowerShell 7 la laisse telle quelle :
        # même JSON, mais un fichier identique quel que soit le moteur qui génère les exemples.
        ([pscustomobject] $complet | ConvertTo-Json -Depth 3 -Compress).Replace('\u0027', "'")
    }
    $journal = Join-Path $environnement.LogDir ('intervention-' + $session + '.jsonl')
    [System.IO.File]::WriteAllText($journal, (($lignes -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
    $resumes = @(foreach ($format in @('Html', 'Txt')) {
            Export-TKIntervention -SessionId $session -Format $format -LogDir $environnement.LogDir -OutputDirectory $environnement.ReportDir
        })

    # --- Copie anonymisée vers le dossier de sortie ---
    if (-not (Test-Path -LiteralPath $OutputDirectory -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $OutputDirectory -Force
    }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $fichiers = @($rapports) + @($resumes) + @(Get-Item -LiteralPath $journal)
    foreach ($f in $fichiers) {
        $chemin = [string] $f
        if ($f -is [System.IO.FileInfo]) {
            $chemin = $f.FullName
        }
        $texte = [System.IO.File]::ReadAllText($chemin)
        # En-têtes écrits par le core avec la machine et l'heure réelles : valeurs fixes.
        $texte = [regex]::Replace($texte, 'Machine : [^\s<]+', 'Machine : ' + $machine)
        $texte = [regex]::Replace($texte, '\(le \d{2}/\d{2}/\d{4} \d{2}:\d{2}\)', '(le ' + $dateDemarrage + ')')
        $texte = [regex]::Replace($texte, '(Date : |établi le )\d{2}/\d{2}/\d{4} \d{2}:\d{2}', ('${1}' + $dateAffichee))
        $texte = $texte.Replace("`r`n", "`n")
        $cible = Join-Path $OutputDirectory ([System.IO.Path]::GetFileName($chemin))
        [System.IO.File]::WriteAllText($cible, $texte, $utf8)
        Write-Verbose "Exemple écrit : $cible"
    }
    Write-Output ("Exemples générés dans " + $OutputDirectory + " : " + $fichiers.Count + " fichier(s).")
}
finally {
    $env:TK_MODULE = $ancienModule
    if (Test-Path -LiteralPath $travail) {
        Remove-Item -LiteralPath $travail -Recurse -Force
    }
}
