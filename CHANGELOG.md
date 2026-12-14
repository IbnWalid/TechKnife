# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/). Versions : [SemVer](https://semver.org/lang/fr/).

## [Non publié]

### Ajouté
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
