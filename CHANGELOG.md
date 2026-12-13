# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/). Versions : [SemVer](https://semver.org/lang/fr/).

## [Non publié]

### Ajouté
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
