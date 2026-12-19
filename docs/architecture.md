# Architecture

TechKnife tient dans un seul dossier, copié sur une clé USB. Il n'installe rien. Un **launcher**
découvre les **modules** en lisant leur en-tête, et lance chacun dans un **processus enfant**. Tous
les modules s'appuient sur un **core** commun, qui écrit le **journal d'intervention** et les
**rapports**.

## Vue d'ensemble

```mermaid
flowchart TB
    tech([Technicien]) --> cmd["Launch.cmd<br/>(Windows)"]
    tech --> sh["bash launch.sh<br/>(Linux)"]
    cmd --> ps1["Launch.ps1<br/>menu, simulation (S), bilan rapide (0)"]

    subgraph launcher["Launcher : processus principal"]
        ps1
        sh
        decouverte["Découverte des modules<br/>(en-tête .TOOLKIT)"]
        recap["Récapitulatif<br/>D détail · R rapport · C corriger"]
        liens[("core/liens-corrections.tsv<br/>correction → vérifications")]
    end

    ps1 --> decouverte
    sh --> decouverte
    decouverte -->|"un processus enfant par module"| enfant

    subgraph enfant["Module : processus enfant"]
        diag["Diagnostic<br/>lectures → évaluations"]
        corr["Correction<br/>plan → Invoke-TKRemediation"]
    end

    subgraph core["Core (TechKnife.Core.psm1, techknife-core.sh)"]
        env["Environnement<br/>logs/, reports/, repli TEMP"]
        checks["Vérifications<br/>New-TKCheck · tk_check"]
        action["Actions protégées<br/>Invoke-TKAction · tk_run<br/>simulation, confirmation"]
        surs["Chemins sûrs<br/>Test-TKSafePath · Remove-TKOldFile"]
    end

    diag --> checks
    corr --> action
    corr --> surs
    diag --> env
    corr --> env

    checks --> resultats[("logs/resultats-*.json / .tsv")]
    checks --> journal
    action --> journal[("logs/intervention-*.jsonl<br/>journal d'intervention")]
    checks --> rapports[("reports/rapport-*.html / .txt")]
    action --> rapports

    resultats --> recap
    recap -->|"C : simulation, application,<br/>revérification d'un point"| enfant
    liens --> recap
    journal -->|"Q : résumé pour le client"| resume[("reports/intervention-*.html / .txt")]
```

## Les composants

| Composant | Fichiers | Rôle |
|---|---|---|
| Launcher Windows | `Launch.cmd`, `Launch.ps1` | Menu, simulation, bilan rapide, touche `C`, résumé client à la sortie. `Launch.cmd` lance PowerShell avec `-ExecutionPolicy Bypass` pour ce seul processus ([FAQ](faq.md)) |
| Launcher Linux | `launch.sh` | Mêmes fonctions, en Bash 4+, toujours lancé par `bash launch.sh` |
| Core PowerShell | `core/TechKnife.Core.psm1` et `core/TechKnife.*.ps1` | Environnement, journaux, en-têtes, confirmation et simulation, vérifications, évaluations partagées, corrections, rapports |
| Core Bash | `core/techknife-core.sh` | Les mêmes principes, sans `eval` ni `jq` |
| Modules | `modules/<catégorie>/*.ps1`, `*.sh` | Un fichier par outil, découvert par son en-tête `.TOOLKIT` |
| Configuration | `config/seuils.psd1`, `config/seuils.conf` | Seuils réglables, mêmes noms des deux côtés (un test vérifie la parité) |
| Fichiers générés | `docs/catalogue-des-verifications.md`, `core/liens-corrections.tsv` | Produits par `tools/New-TKCatalog.ps1` ; un test signale un fichier périmé |
| Sorties | `logs/`, `reports/` | Créés à l'exécution, jamais versionnés ; repli dans TEMP si la clé est en lecture seule |

## Le cycle d'un module

1. **Découverte.** Le launcher lit les 30 premières lignes de chaque fichier de `modules/` et
   retient ceux dont l'en-tête est valide pour la plateforme. Un fichier sans en-tête est ignoré,
   avec un avertissement au journal technique.
2. **Lancement.** Chaque module tourne dans un processus enfant (`powershell.exe`/`pwsh` ou
   `bash`). Il reçoit la session par des variables d'environnement : `TK_SESSION_ID`, `TK_ROOT`,
   `TK_MODULE`, `TK_DRY_RUN`, `TK_LAUNCHER`. S'il plante, le launcher affiche son code retour et
   continue (DEC-012).
3. **Diagnostic.** Les lectures sont enveloppées : une erreur donne « Non vérifiée » avec sa
   raison. Les évaluations sont des fonctions pures, testées sans la machine (DEC-015 à DEC-017).
   Les résultats sont enregistrés dans `logs/`, puis relus par le launcher pour le récapitulatif.
4. **Correction.** Le module décrit un plan, et `Invoke-TKRemediation` applique toujours le même
   déroulé (DEC-021) :
   - prérequis ;
   - plan affiché, avec l'impact de chaque étape ;
   - simulation ou confirmation unique ;
   - étapes journalisées ;
   - mesure avant et après ;
   - rapport.
5. **Revérification.** Depuis le récapitulatif (`C`), seul le point corrigé est réexaminé
   (`TK_ONLY_CHECK`). Une correction lancée seule propose de revérifier les points qu'elle traite,
   grâce à `core/liens-corrections.tsv` (DEC-019, DEC-022).
6. **Transparence.** Chaque consultation, simulation et modification est une ligne JSON du journal
   d'intervention (DEC-013). En quittant, le technicien peut remettre au client un résumé lisible
   en trois parties : consulté, modifié, simulé.

## Choix techniques

Chaque décision est détaillée dans le [journal des décisions](decisions.md) :

| Décision | Sujet |
|---|---|
| [DEC-010](decisions.md#dec-010--pester-6) | Pester 6 pour les tests PowerShell |
| [DEC-011](decisions.md#dec-011--scripts-tools-partagés-entre-local-et-ci) | Mêmes scripts de vérification en local et en CI |
| [DEC-012](decisions.md#dec-012--sessionid-et-repli-temp) | Identifiant de session et repli dans TEMP |
| [DEC-013](decisions.md#dec-013--journal-dintervention-en-json-lines) | Journal d'intervention en JSON Lines |
| [DEC-014](decisions.md#dec-014--repli-linux-privé-par-utilisateur) | Repli Linux privé par utilisateur |
| [DEC-015](decisions.md#dec-015--moteur-de-vérifications-commun--constat-explication-conseil) | Moteur de vérifications commun |
| [DEC-016](decisions.md#dec-016--diagnostics--lecture-enveloppée-évaluation-pure) | Lecture enveloppée, évaluation pure |
| [DEC-017](decisions.md#dec-017--diagnostics-sans-droits-administrateur-dégradés-honnêtement) | Diagnostics sans droits administrateur |
| [DEC-018](decisions.md#dec-018--catalogue-des-vérifications-généré) | Catalogue des vérifications généré |
| [DEC-019](decisions.md#dec-019--diagnostic--correction--vérification) | Diagnostic, correction, revérification |
| [DEC-020](decisions.md#dec-020--bilan-rapide-adapté-aux-serveurs) | Bilan rapide adapté aux serveurs |
| [DEC-021](decisions.md#dec-021--un-moteur-commun-et-un-contrat-testé-pour-les-corrections) | Moteur commun et contrat des corrections |
| [DEC-022](decisions.md#dec-022--réussite-partielle-et-revérification-dune-correction-lancée-seule) | Réussite partielle, revérification d'une correction seule |
| [DEC-023](decisions.md#dec-023--paquet-usb--liste-blanche-et-octets-copiés-tels-quels) | Paquet USB : liste blanche, octets préservés |
| [DEC-024](decisions.md#dec-024--publication-en-brouillon-et-scan-des-secrets-par-le-binaire-gitleaks) | Publication en brouillon, scan des secrets |

## Ce que TechKnife ne fait jamais

- Installer un logiciel, créer un service, une tâche planifiée ou une clé de démarrage.
- Modifier la stratégie d'exécution de la machine : `Bypass` ne vaut que pour son propre processus.
- Télécharger puis exécuter du code, exécuter du texte (`Invoke-Expression`, `eval`) ou du code obfusqué.
- Désactiver l'antivirus ou le pare-feu, ou effacer un journal Windows.
- Redémarrer la machine ou fermer la session : quand c'est nécessaire, il le dit.
