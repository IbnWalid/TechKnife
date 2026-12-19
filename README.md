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

## À quoi ça ressemble

- [Sortie console](docs/exemples/sortie-console.md) : bannière, menu, bilan rapide, correction et résumé.
- [Rapport du bilan rapide](docs/exemples/rapport-bilan-rapide-20261201-093000-a1b2c3.html) (HTML autonome, imprimable)
  et sa [version texte](docs/exemples/rapport-bilan-rapide-20261201-093000-a1b2c3.txt).
- [Résumé de l'intervention remis au client](docs/exemples/intervention-20261201-093000-a1b2c3.txt) : ce qui a été
  consulté, modifié et simulé.

Les exemples sont produits par les vraies fonctions de TechKnife, à partir de données fictives
(`tools/New-TKSampleReports.ps1`). Un test vérifie qu'ils sont à jour et ne contiennent aucune donnée réelle.

## Ce qui rend TechKnife digne de confiance

- **Simulation d'abord** : toute action qui modifie le système passe par le mode simulation
  (`-DryRun` / `--dry-run`, ou `S` dans le menu) puis par une confirmation explicite.
  Les corrections n'effacent rien hors des dossiers prévus, ne suivent aucun lien ni jonction,
  et ne redémarrent jamais la machine.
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

12 diagnostics en lecture seule (88 vérifications, détaillées dans le
[catalogue des vérifications](docs/catalogue-des-verifications.md)), deux fiches d'inventaire et
11 corrections.
Chaque vérification donne un statut (OK, Info, À surveiller, Critique, Non vérifiée), un constat,
une explication en français clair et des conseils numérotés.

| Module | Plateforme | Niveau | Ce qu'il vérifie |
|---|---|---|---|
| Événements critiques expliqués | Windows | N1 | Écrans bleus, arrêts inattendus, erreurs disque et matérielles, échecs de mises à jour et de stratégies, profils temporaires, applications qui plantent |
| Performance et démarrage lent | Windows | N1 | Durée depuis le démarrage, démarrage rapide, processus gourmands, mémoire, programmes au démarrage, services, mode d'alimentation |
| Réseau approfondi | Windows | N1 | Cartes, APIPA, passerelle, DNS, domaine, HTTPS sortant, proxy, fichier hosts, VPN, Wi-Fi |
| Stockage et santé des disques | Windows | N1 | Espace libre, gros dossiers temporaires, santé et usure des disques, BitLocker |
| Mises à jour Windows | Windows | N1 | Dernière mise à jour, redémarrage en attente, services Windows Update |
| Sécurité du poste | Windows | N1 | Antivirus, pare-feu, UAC, administrateurs locaux, SMBv1, Bureau à distance, BitLocker |
| Domaine, heure et session | Windows | N1 | Canal sécurisé, stratégies de groupe, décalage d'heure, lecteurs réseau, profil temporaire |
| Matériel et pilotes | Windows | N1 | Périphériques en erreur (codes expliqués), usure de la batterie, BIOS |
| Impression | Windows | N1 | Spouleur, travaux bloqués, imprimante par défaut, ports |
| Santé d'un serveur Windows | Windows | N2 | Rôles, services, espace, certificats, tâches planifiées, partages, DHCP, DNS, AD DS |
| Santé d'un serveur Linux | Linux | N1 | Services systemd, charge, mémoire, disques et inodes, journal, OOM, heure, mises à jour, ports en écoute, SSH |
| Réseau approfondi Linux | Linux | N1 | Adresses, route par défaut, passerelle, DNS, résolution, HTTPS sortant |
| Fiche système | Windows | N1 | Inventaire : OS, processeur, mémoire, démarrage, disques, réseau |
| Fiche système Linux | Linux | N1 | Inventaire, même périmètre |

**Corrections** : après un diagnostic, la touche `C` propose la correction d'un point. Elle se lance
d'abord en simulation, s'applique après confirmation, puis la vérification concernée est refaite pour
montrer l'état avant et après. Chaque correction est décrite (risque, retour en arrière, droits) dans
[corrections.md](docs/corrections.md).

| Correction | Plateforme | Niveau | Ce qu'elle fait |
|---|---|---|---|
| Nettoyage des fichiers temporaires | Windows | N1 | Fichiers temporaires anciens, cache de distribution, corbeille (question à part) ; jamais Téléchargements ni Documents |
| Vider le cache DNS | Windows | N1 | Vide le cache, teste la résolution avant et après |
| Débloquer l'impression | Windows | N1 | Arrête le spouleur, purge la file, le relance et contrôle |
| Synchroniser l'heure | Windows | N1 | `w32tm /resync`, écart avant et après |
| Réappliquer les stratégies de groupe | Windows | N1 | `gpupdate /force`, sans déconnexion ni redémarrage |
| Redémarrer l'Explorateur Windows | Windows | N1 | Barre des tâches figée ; prévient avant de fermer les fenêtres |
| Réinitialiser la pile réseau | Windows | N1 | Winsock, IP, bail DHCP, cache DNS ; configuration sauvegardée, refus à distance |
| Réparer Windows Update | Windows | N2 | Services arrêtés, dossiers de travail renommés (rien n'est supprimé), services relancés |
| Vérifier l'intégrité de Windows | Windows | N2 | DISM CheckHealth, ScanHealth, RestoreHealth (question à part), puis SFC |
| Nettoyage Linux | Linux | N1 | `apt-get clean`, anciens journaux ; anciens noyaux seulement listés |
| Redémarrer un service en échec | Linux | N1 | Journal du service avant, redémarrage, état après |

**Bilan rapide** (touche `0`, `-QuickScan` ou `--quick-scan`) : tous les diagnostics N1 à la suite, puis
un seul rapport (résumé pour le dirigeant, points critiques, points à surveiller, détail).

Marqueurs du menu : `[N1]`/`[N2]` niveau, `[ADMIN]` droits administrateur requis, `[MODIFIE]` peut modifier le système.
Mode d'emploi complet : [guide utilisateur](docs/guide-utilisateur.md).

## Usage responsable

Les diagnostics réseau ne contactent que la passerelle, les serveurs DNS configurés et `example.com` (résolution, port 443). Les
fonctions de vérification des ports et de découverte réseau (à venir) ne devront être utilisées que
sur des réseaux dont vous êtes responsable ou avec une autorisation écrite. Elles cibleront par défaut la
machine locale, afficheront un bandeau d'autorisation et demanderont une confirmation.

## Créer un module

Copiez `templates/Module-Template.ps1` ou `templates/module-template.sh` dans `modules/<catégorie>/` et
adaptez l'en-tête `.TOOLKIT` : le launcher le découvre tout seul, sans modification.
Une correction décrit son plan (étapes, impact, mesure, retour en arrière) et le confie à
`Invoke-TKRemediation` (ou aux fonctions `tk_plan`, `tk_plan_confirm`, `tk_run` en Bash). Un test de
contrat contrôle automatiquement chaque nouvelle correction (voir `modules/correction/` et DEC-021).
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
tests/, tools/           tests Pester et bats, vérification, génération du catalogue
config/                  seuils réglables (seuils.psd1 Windows, seuils.conf Linux)
docs/                    guide utilisateur, catalogue (généré), corrections, FAQ, décisions
```

## Vérifier le code

```
bash tools/check.sh           # shellcheck, bats, PSScriptAnalyzer, Pester (PowerShell 7)
bash tools/test-windows.sh    # Pester sous Windows PowerShell 5.1 depuis WSL
```

Les mêmes scripts tournent en intégration continue (Windows PowerShell 5.1, PowerShell 7 sous Windows et Linux).

## Licence

MIT, voir [LICENSE](LICENSE).
