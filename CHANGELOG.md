# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/). Versions : [SemVer](https://semver.org/lang/fr/).

## [Non publié]

## [0.1.0] - 2026-12-19

Première version publique.

### Ajouté
- Réussite partielle d'une action (statut `Partiel`, `TK_RUN_PARTIEL`) : le journal et le résumé client
  indiquent ce qui n'a pas été fait ; la revérification reste proposée (DEC-022).
- Une correction lancée seule propose de revérifier les points qu'elle traite (`core/liens-corrections.tsv`,
  généré avec le catalogue).
- Documentation open source : `docs/creer-un-module.md` (deux tutoriels testés, extraits synchronisés par
  `tools/Sync-TKDocExtract.ps1`), `docs/architecture.md`, `docs/usage-responsable.md`, FAQ complétée,
  `docs/developpement.md`, `docs/installation-cle-usb.md`, `docs/publier-une-version.md`,
  `docs/checklist-publication.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CODE_OF_CONDUCT.md`,
  formulaires de tickets, modèle de pull request, Dependabot pour les GitHub Actions.
- Exemples de rapports anonymisés dans `docs/exemples/`, générés par `tools/New-TKSampleReports.ps1`
  et vérifiés par un test (à jour, sans donnée réelle).
- Paquet pour clé USB : `tools/New-TKPackage.ps1` produit `dist/TechKnife-<version>.zip` et `SHA256SUMS`,
  avec contrôles de taille, de noms FAT32 et de longueur des chemins.
- Version lue dans le fichier `VERSION` (source unique).
- Vérification des liens internes de la documentation, ancres comprises (`tools/Test-TKDocLinks.ps1`, testée).
- README réorganisé : en 30 secondes, ce que fait l'outil, pour qui, comment le lancer, pourquoi c'est sûr ;
  badges, index de la documentation. Feuille de route : v0.2 « Intégrations GLPI et Wazuh ».
- Publication préparée : workflow `release.yml` (brouillon de version, attestation de provenance),
  scan des secrets par gitleaks sur tout l'historique, en CI et dans `tools/check.sh`.
- Lien diagnostic → correction → vérification (DEC-019) : `New-TKCheck -Remediation`, 7e argument de
  `tk_check`, touche `C` du récapitulatif (simulation, application confirmée, revérification du seul point
  concerné avec l'état avant et après au journal), colonne « Correction disponible » du catalogue.
- Moteur commun des corrections (DEC-021) : `Invoke-TKRemediation` (prérequis, plan avec impact,
  simulation ou confirmation, étapes par `Invoke-TKAction`, mesure avant / après, rapport),
  `Test-TKSafePath`, `Get-TKOldFile`, `Remove-TKOldFile`, `Invoke-TKNativeCommand`, `Test-TKRemoteSession` ;
  côté Bash `tk_require_root`, `tk_plan`, `tk_plan_confirm`, `tk_size`, `tk_remediation_report`.
  Tests de contrat génériques (Pester et bats) appliqués à chaque correction.
- Neuf corrections Windows : nettoyage des fichiers temporaires, cache DNS, spouleur d'impression, heure,
  stratégies de groupe, Explorateur, pile réseau (N1) ; Windows Update, intégrité de Windows (N2).
- Deux corrections Linux : nettoyage (cache des paquets, anciens journaux, noyaux seulement listés),
  redémarrage d'un service en échec.
- Bilan rapide d'un Windows Server : la santé du serveur est incluse (en-tête `QuickScan: Server`, DEC-020).
- `docs/corrections.md` ; section « Corriger un problème » du guide utilisateur.
- Moteur de vérifications commun (`New-TKCheck`, `Invoke-TKChecks`, `tk_check`) : statut, constat,
  explication, conseils ; une vérification qui échoue devient « Non vérifiée » avec sa raison.
  Seuils réglables dans `config/seuils.psd1` et `config/seuils.conf`.
- Interface du launcher : bannière, menu par catégories, pastilles de statut, récapitulatif après chaque
  module (`D` détail, `R` rapport), barre de progression, `NO_COLOR`.
- Bilan rapide (`0`, `-QuickScan`, `--quick-scan`) : diagnostics N1 enchaînés, un seul rapport (résumé pour
  le dirigeant, points critiques, points à surveiller, détail avec colonne Module).
- Neuf diagnostics de poste Windows : événements critiques expliqués, performance, réseau approfondi,
  stockage, mises à jour, sécurité, domaine et heure, matériel et pilotes, impression.
- Diagnostic « Santé d'un serveur Windows » (N2) et diagnostics Linux « Santé d'un serveur Linux » et
  « Réseau approfondi Linux ».
- Fonctions partagées du socle : redémarrage en attente, état BitLocker, détection d'un portable,
  évaluations communes (durée depuis le démarrage, services automatiques, espace des volumes).
- Export lisible du journal d'intervention côté Bash ; nettoyage du dossier de repli en quittant.
- Documentation : `docs/guide-utilisateur.md`, `docs/catalogue-des-verifications.md` généré par
  `tools/New-TKCatalog.ps1` (un test vérifie qu'il est à jour), FAQ `-ExecutionPolicy Bypass`.

### Modifié
- Barème WHEA prudent : 18 critique ; 17, 19 et 47 à surveiller seulement s'ils se répètent.
- `Invoke-TKAction` accepte `-ArgumentList` et journalise la phrase de bilan d'une action (« 312 fichiers supprimés… »).
- Les corrections sont listées après les diagnostics dans les deux menus.
- `tools/test-windows.sh` fait aussi tourner Pester sous `pwsh.exe` avec le Pester déjà installé pour 5.1.
- Les fiches système passent dans la catégorie « Inventaire ».
- `Test-TKAdmin` reconnaît root sous Linux ; repli Linux privé par utilisateur (DEC-014).
- Intégration continue : shellcheck et bats épinglés, tests Windows aussi sous `pwsh.exe` s'il est présent.
- Socle PowerShell `core/TechKnife.Core.psm1` (compatible 5.1 et 7) : détection de l'environnement
  (`Test-TKIsWindows`, `Test-TKAdmin`, `Initialize-TKEnvironment` avec repli dans TEMP et SessionId FAT32),
  journal technique (`Write-TKLog`), journal d'intervention en JSON Lines (`Write-TKIntervention`,
  `Export-TKIntervention`), lecture de l'en-tête `.TOOLKIT` (`Get-TKModuleInfo`, `Get-TKModules`),
  confirmation et simulation (`Confirm-TKAction`, `Invoke-TKAction`), rapports HTML/texte (`New-TKReport`).
- Socle Bash `core/techknife-core.sh` : mêmes principes (`tk_init_env`, `tk_log`, `tk_intervention`,
  `tk_is_root`, `tk_confirm`, `tk_run`, `tk_parse_header`), sans jq ni eval.
- Launchers `Launch.ps1` / `Launch.cmd` (Windows) et `launch.sh` (Linux) : menu, simulation, `-List`/`--list`,
  `-Module`/`--module`, modules en processus enfant.
- Modules « Fiche système » Windows et Linux (lecture seule) et modèles de module commentés.
- Outillage qualité : PSScriptAnalyzer, shellcheck, Pester 6, bats, CI GitHub Actions (5.1 et 7).

[Non publié]: https://github.com/IbnWalid/TechKnife/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/IbnWalid/TechKnife/releases/tag/v0.1.0
