# TechKnife

[![CI](https://github.com/IbnWalid/TechKnife/actions/workflows/ci.yml/badge.svg)](https://github.com/IbnWalid/TechKnife/actions/workflows/ci.yml)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
![Windows PowerShell 5.1 et PowerShell 7](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE.svg)
![Bash 4+](https://img.shields.io/badge/Bash-4%2B-4EAA25.svg)

**Boîte à outils de diagnostic et de dépannage pour techniciens et techniciennes N1/N2, qui tient sur
une clé USB.** TechKnife explique en français clair ce qui ne va pas sur un poste Windows ou un serveur
Linux, propose une correction, la simule, l'applique seulement après confirmation, puis remet au client
le détail de ce qui a été consulté et modifié.

| | |
|---|---|
| **Ce qu'il fait** | 12 diagnostics (88 vérifications), 11 corrections, un bilan rapide en un seul rapport HTML imprimable |
| **Pour qui** | Techniciens de proximité, support N1/N2, admins de PME qui interviennent chez des clients |
| **Comment le lancer** | Double-clic sur `Launch.cmd` (Windows) ou `bash launch.sh` (Linux), depuis la clé : rien à installer |
| **Pourquoi c'est sûr** | Lecture seule par défaut ; toute modification est simulée puis confirmée ; tout est noté dans un journal remis au client ; code lisible, testé, sans téléchargement |

## Démarrage en 3 étapes

1. **Téléchargez** le zip de la dernière version (page *Releases*), **vérifiez** sa somme SHA-256 et
   extrayez-le sur une clé USB exFAT ou FAT32 : [installation sur clé USB](docs/installation-cle-usb.md).
2. **Lancez** TechKnife sur la machine à dépanner :
   - Windows 10/11 ou Server 2016+ : double-clic sur `Launch.cmd` (Windows PowerShell 5.1, déjà présent) ;
   - Debian/Ubuntu : `bash launch.sh` (toujours avec `bash` : la FAT ne garde pas le droit d'exécution).
3. **Choisissez** `0` pour le bilan rapide, ou un module par son numéro. `S` active la simulation,
   `?` affiche l'aide, `Q` quitte en proposant le résumé pour le client.

Sans menu : `.\Launch.ps1 -List`, `.\Launch.ps1 -QuickScan`, `.\Launch.ps1 -Module Clear-TKDnsCache -DryRun` ;
sous Linux `bash launch.sh --list`, `bash launch.sh --module tk-system-info`.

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
  `logs/intervention-<session>.jsonl`. En quittant, TechKnife propose un résumé lisible par le client
  (HTML ou texte) : ce qui a été consulté, modifié, seulement simulé, et ce qui n'a réussi qu'en partie.
- **Rien n'est laissé chez le client** à part ce que le technicien choisit d'y écrire. Si la clé est en
  lecture seule, journaux et rapports vont dans le dossier temporaire (chemin affiché), puis TechKnife
  propose de le supprimer.
- **Un module qui plante ne fait jamais tomber le launcher** : chaque module tourne dans un processus séparé.
- **Défensif, jamais offensif** : aucun téléchargement, aucun code obfusqué, aucune désactivation d'antivirus
  ou de pare-feu, aucune collecte d'identifiants. Voir la FAQ [« Est-ce un outil de piratage ? »](docs/faq.md#est-ce-un-outil-de-piratage-).
- **Vérifié** : plus de 650 tests (Pester et bats) sous Windows PowerShell 5.1, PowerShell 7 et Bash ;
  scan des secrets sur tout l'historique ; versions publiées avec somme SHA-256 et attestation de provenance.

**Usage responsable** : n'utilisez TechKnife qu'avec l'accord du propriétaire du système, et remettez-lui
le journal d'intervention. Les journaux contiennent le nom de la machine et de l'utilisateur : la
[charte d'usage responsable](docs/usage-responsable.md) dit où ils sont, combien de temps les garder et
comment les supprimer. Les diagnostics réseau ne contactent que la passerelle, les serveurs DNS configurés
et `example.com`. La future vérification des ports ne devra viser que des réseaux dont vous êtes
responsable ou avec une autorisation écrite : par défaut la machine locale, avec un bandeau d'autorisation
et une confirmation.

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
Mode d'emploi complet : [guide utilisateur](docs/guide-utilisateur.md). Exemple de déroulé : [sortie console](docs/exemples/sortie-console.md).

## Documentation

| Pour | Document |
|---|---|
| Utiliser TechKnife | [Guide utilisateur](docs/guide-utilisateur.md) · [Installation sur clé USB](docs/installation-cle-usb.md) · [FAQ](docs/faq.md) |
| Savoir ce qui est vérifié ou corrigé | [Catalogue des vérifications](docs/catalogue-des-verifications.md) · [Corrections](docs/corrections.md) |
| Intervenir en confiance | [Charte d'usage responsable](docs/usage-responsable.md) · [Politique de sécurité](SECURITY.md) |
| Contribuer | [Contribuer](CONTRIBUTING.md) · [Créer un module](docs/creer-un-module.md) · [Architecture](docs/architecture.md) · [Décisions techniques](docs/decisions.md) · [Développement](docs/developpement.md) |
| Suivre le projet | [Journal des modifications](CHANGELOG.md) · [Feuille de route](ROADMAP.md) · [Code de conduite](CODE_OF_CONDUCT.md) |

## Créer un module

Ajouter un outil, c'est déposer **un fichier** dans `modules/<catégorie>/`, avec un en-tête `.TOOLKIT` :
le launcher le découvre tout seul, sans modification. Le guide [Créer un module](docs/creer-un-module.md)
propose deux tutoriels pas à pas (un diagnostic, une correction), dont le code est testé.

## Structure

```
Launch.cmd, Launch.ps1   launcher Windows
launch.sh                launcher Linux
VERSION                  numéro de version (source unique)
core/                    socle PowerShell (TechKnife.Core.psm1) et Bash (techknife-core.sh)
modules/<catégorie>/     modules découverts automatiquement
config/                  seuils réglables (seuils.psd1 Windows, seuils.conf Linux)
templates/               modèles de module
docs/                    documentation, exemples de rapports
tests/, tools/           tests Pester et bats, vérification, paquet, génération du catalogue
logs/, reports/          créés à l'exécution (non versionnés)
```

## Vérifier le code

```
bash tools/check.sh           # shellcheck, bats, PSScriptAnalyzer, Pester (PowerShell 7), secrets
bash tools/test-windows.sh    # Pester sous Windows PowerShell 5.1 et pwsh.exe, depuis WSL
pwsh -NoProfile -File tools/New-TKPackage.ps1   # paquet dist/TechKnife-<version>.zip et SHA256SUMS
```

Les mêmes scripts tournent en intégration continue (Windows PowerShell 5.1, PowerShell 7 sous Windows et Linux).

## Licence

MIT, voir [LICENSE](LICENSE). Outils et textes tiers : [THIRD_PARTY.md](THIRD_PARTY.md).
