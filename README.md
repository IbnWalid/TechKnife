# TechKnife

[![CI](https://github.com/IbnWalid/TechKnife/actions/workflows/ci.yml/badge.svg)](https://github.com/IbnWalid/TechKnife/actions/workflows/ci.yml)

Boîte à outils portable pour techniciens et techniciennes N1/N2, en PowerShell (Windows) et Bash (Linux).
TechKnife se lance depuis une clé USB, n'installe rien, simule avant de modifier et dit au client,
en clair, ce qui a été consulté et ce qui a été modifié sur sa machine.

## Pour qui

- Techniciens de proximité ou en itinérance qui interviennent chez des clients (PME, particuliers).
- Toute personne qui veut un diagnostic rapide et lisible, sans outil à installer.

## Démarrage en 3 étapes

### Windows (10/11, Server 2016+, Windows PowerShell 5.1 inclus)

1. Copiez le dossier `TechKnife` sur une clé USB (FAT32, exFAT ou NTFS).
2. Double-cliquez sur `Launch.cmd` (ou lancez `.\Launch.ps1` dans PowerShell).
3. Choisissez un module par son numéro ; `S` active la simulation, `?` affiche l'aide, `Q` quitte.

Sans menu : `.\Launch.ps1 -List` pour la liste, `.\Launch.ps1 -Module Get-TKSystemInfo -DryRun` pour un module.

### Linux (Debian/Ubuntu, Bash 4+)

1. Copiez le dossier `TechKnife` sur la machine ou montez la clé USB.
2. Lancez `bash launch.sh` (toujours avec `bash` : la FAT ne conserve pas le droit d'exécution).
3. Choisissez un module ; `bash launch.sh --list` et `bash launch.sh --module tk-system-info --dry-run` fonctionnent aussi.

## Ce qui rend TechKnife digne de confiance

- **Simulation d'abord** : toute action qui modifie le système passe par le mode simulation
  (`-DryRun` / `--dry-run`, ou `S` dans le menu) puis par une confirmation explicite.
- **Journal d'intervention** : chaque consultation, modification ou simulation est notée dans
  `logs/intervention-<session>.jsonl` (une ligne JSON par action). En quittant le menu Windows,
  TechKnife propose un résumé lisible par le client (HTML ou texte) en trois parties :
  ce qui a été consulté, ce qui a été modifié, ce qui a été seulement simulé.
- **Un module qui plante ne fait jamais tomber le launcher** : chaque module tourne dans un processus séparé.
- **Rien n'est laissé chez le client** à part ce que le technicien choisit d'y écrire. Si la clé est en
  lecture seule, journaux et rapports vont dans un sous-dossier `TechKnife` du dossier temporaire
  (le chemin est affiché).
- **Rapports autonomes** : HTML sans JavaScript ni ressource externe, imprimable, toutes les valeurs échappées.

## Modules inclus

| Module | Plateforme | Niveau | Effet |
|---|---|---|---|
| Fiche système (`modules/diagnostic/Get-TKSystemInfo.ps1`) | Windows | N1 | Lecture seule : OS, processeur, mémoire, démarrage, disques, réseau |
| Fiche système Linux (`modules/linux/tk-system-info.sh`) | Linux | N1 | Lecture seule, même périmètre ; se dégrade si `free`, `ip` ou `lscpu` manquent |

Marqueurs du menu : `[N1]`/`[N2]` niveau, `[ADMIN]` droits administrateur requis, `[MODIFIE]` peut modifier le système.

## Usage responsable

Les fonctions de vérification des ports et de découverte réseau (à venir) ne doivent être utilisées que
sur des réseaux dont vous êtes responsable ou avec une autorisation écrite. Elles ciblent par défaut la
machine locale, affichent un bandeau d'autorisation et demandent une confirmation.

## Créer un module

Copiez `templates/Module-Template.ps1` ou `templates/module-template.sh` dans `modules/<catégorie>/` et
adaptez l'en-tête `.TOOLKIT` : le launcher le découvre tout seul, sans modification.
Les modèles sont commentés et respectent le contrat (paramètres `-DryRun`, `-Force`, `-Report`, codes retour
0 / 1 / 2, journal d'intervention). Le launcher transmet au module `TK_SESSION_ID`, `TK_ROOT`, `TK_MODULE`
et `TK_DRY_RUN`.

## Structure

```
Launch.cmd, Launch.ps1   launcher Windows
launch.sh                launcher Linux
core/                    socle PowerShell (TechKnife.Core.psm1) et Bash (techknife-core.sh)
modules/<catégorie>/     modules découverts automatiquement
templates/               modèles de module
logs/, reports/          créés à l'exécution (non versionnés)
tests/, tools/           tests Pester et bats, scripts de vérification
docs/decisions.md        journal des décisions techniques
```

## Vérifier le code

```
bash tools/check.sh           # shellcheck, bats, PSScriptAnalyzer, Pester (PowerShell 7)
bash tools/test-windows.sh    # Pester sous Windows PowerShell 5.1 depuis WSL
```

Les mêmes scripts tournent en intégration continue (Windows PowerShell 5.1, PowerShell 7 sous Windows et Linux).

## Licence

MIT, voir [LICENSE](LICENSE).
