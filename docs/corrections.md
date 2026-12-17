# Les corrections

Les modules de la catégorie « Correction » **modifient le système**. Ils suivent tous le même déroulé
(DEC-021) :

1. **Prérequis** : système, service présent, droits. S'il en manque un, le module s'arrête avec le
   code 2 et dit pourquoi. Il ne modifie rien.
2. **Plan** : ce qui va être fait, étape par étape, avec l'impact en clair et le moyen de revenir en arrière.
3. **Simulation** (`-DryRun`, `--dry-run`, touche `S` du menu) ou **confirmation** unique du plan.
   Les étapes plus lourdes (corbeille, réparation DISM) posent en plus leur propre question.
   `-Force` ne remplace jamais cette deuxième question.
4. **Chaque action** est inscrite au journal d'intervention (`Simulation` ou `Modification`).
5. **Mesure avant et après** quand c'est possible (« 4,2 Go libérés »), puis rapport.

Rien n'est jamais supprimé hors des dossiers prévus. Un chemin vide, une racine de disque, un lien
symbolique ou une jonction sont refusés (`Test-TKSafePath`). TechKnife ne redémarre jamais la
machine et ne ferme jamais la session : quand un redémarrage est nécessaire, il le dit.

Le plus simple est de passer par un diagnostic : touche `C` du récapitulatif (voir le
[guide utilisateur](guide-utilisateur.md#corriger-un-problème)).

| Correction | Plateforme | Niveau | Droits | Risque |
|---|---|---|---|---|
| [Nettoyage des fichiers temporaires](#nettoyage-des-fichiers-temporaires) | Windows | N1 | utilisateur (admin pour TEMP de Windows et cache) | faible |
| [Vider le cache DNS](#vider-le-cache-dns) | Windows | N1 | utilisateur | très faible |
| [Débloquer l'impression](#débloquer-limpression) | Windows | N1 | administrateur | faible : documents en attente perdus |
| [Synchroniser l'heure](#synchroniser-lheure) | Windows | N1 | administrateur | très faible |
| [Réappliquer les stratégies de groupe](#réappliquer-les-stratégies-de-groupe) | Windows | N1 | utilisateur | faible |
| [Redémarrer l'Explorateur Windows](#redémarrer-lexplorateur-windows) | Windows | N1 | utilisateur | faible : fenêtres de dossiers fermées |
| [Réinitialiser la pile réseau](#réinitialiser-la-pile-réseau) | Windows | N1 | administrateur | **moyen** : coupure réseau, redémarrage |
| [Réparer Windows Update](#réparer-windows-update) | Windows | N2 | administrateur | moyen |
| [Vérifier l'intégrité de Windows](#vérifier-lintégrité-de-windows) | Windows | N2 | administrateur | faible, mais long |
| [Nettoyage Linux](#nettoyage-linux) | Linux | N1 | root | faible |
| [Redémarrer un service en échec](#redémarrer-un-service-en-échec) | Linux | N1 | root | faible à moyen selon le service |

## Nettoyage des fichiers temporaires

`modules/correction/Clear-TKTempFiles.ps1`. Proposé par : `stockage-espace` et `serveur-espace`
(disque système seulement), `stockage-dossiers-volumineux` (dossier TEMP).

- **Ce qu'il fait** : supprime les fichiers de plus de `NettoyageAncienneteJours` jours (7 par défaut,
  `config/seuils.psd1`) du dossier temporaire de l'utilisateur, puis, avec les droits
  administrateur, de `C:\Windows\Temp` ; vide le cache d'optimisation de la distribution ; vide la
  corbeille du disque système après une **question à part** (avec `-Force`, seulement si
  `-IncludeRecycleBin` est donné). Affiche l'espace libéré.
- **Ce qu'il ne fait jamais** : toucher aux dossiers Téléchargements, Documents, Bureau, Images,
  Musique et Vidéos ; suivre un lien ou une jonction ; nettoyer un dossier dont le nom n'est pas
  `Temp` ou `Tmp` (une variable TEMP mal réglée est ignorée) ; supprimer les dossiers de TechKnife.
  Les fichiers utilisés par un programme sont laissés en place, sans message d'erreur.
- **Risque** : faible. Un programme qui gardait un fichier de travail ancien le recrée.
- **Retour en arrière** : impossible pour les fichiers supprimés, ni pour la corbeille vidée :
  demandez à l'utilisateur avant d'accepter la corbeille.

## Vider le cache DNS

`modules/correction/Clear-TKDnsCache.ps1`. Proposé par : `reseau-resolution-internet`,
`reseau-resolution-domaine`, `evenements-delais-dns`.

- **Ce qu'il fait** : `Clear-DnsClientCache`, puis compare le nombre d'entrées du cache et une
  résolution de `example.com` avant et après. Si la résolution échoue toujours, il oriente vers le
  diagnostic réseau.
- **Risque** : très faible, aucune coupure.
- **Retour en arrière** : inutile, le cache se remplit à nouveau tout seul.

## Débloquer l'impression

`modules/correction/Repair-TKPrintSpooler.ps1`. Proposé par : `impression-spouleur` (sauf service
désactivé ou absent), `impression-travaux-bloques`.

- **Ce qu'il fait** : arrête le service Spouleur d'impression, supprime les documents en attente
  **uniquement** dans `C:\Windows\System32\spool\PRINTERS`, relance le service (même si la purge a
  échoué) et vérifie qu'il reste en marche quelques secondes après.
- **Risque** : faible. Tous les documents en attente, pour toutes les imprimantes, sont perdus et
  doivent être réimprimés. Un service qui retombe aussitôt signale en général un pilote défectueux (N2).
- **Retour en arrière** : impossible pour les documents en attente. Les imprimantes et leurs pilotes
  ne sont pas touchés.

## Synchroniser l'heure

`modules/correction/Sync-TKTime.ps1`. Proposé par : `domaine-heure`.

- **Ce qu'il fait** : démarre le service Temps Windows s'il est arrêté, puis lance `w32tm /resync`.
  Mesure l'écart avec la source de temps avant et après. La source configurée n'est pas changée.
- **Prérequis** : service présent et non désactivé, source de temps configurée.
- **Risque** : très faible. L'heure peut changer d'un coup, ce qu'un logiciel de caisse ou de pointage
  ouvert peut signaler.
- **Retour en arrière** : inutile en général ; l'heure se règle à la main dans les paramètres.

## Réappliquer les stratégies de groupe

`modules/correction/Update-TKGroupPolicy.ps1`. Proposé par : `domaine-strategies`, `evenements-strategies`.

- **Ce qu'il fait** : `gpupdate /force /wait:300`. Si gpupdate demande de fermer la session, la
  réponse envoyée est toujours « N » : **jamais** de `/logoff` ni de `/boot`.
- **Prérequis** : poste membre d'un domaine (sinon code 2).
- **Risque** : faible. Les lecteurs réseau ou le fond d'écran peuvent se rafraîchir.
- **Retour en arrière** : inutile. Ces réglages sont décidés par l'entreprise et se modifient sur le domaine (N2).

## Redémarrer l'Explorateur Windows

`modules/correction/Restart-TKExplorer.ps1`. Proposé par : `evenements-plantages-applications` quand
l'application qui plante le plus est `explorer.exe`.

- **Ce qu'il fait** : affiche le nombre de fenêtres de dossiers ouvertes, ferme l'Explorateur **de la
  session en cours** et attend que Windows le relance. S'il ne revient pas, il le relance. Depuis une
  session administrateur, il explique plutôt comment le relancer, pour ne pas lui donner ces droits.
- **Risque** : faible. Les fenêtres de dossiers se ferment et une copie de fichiers en cours est
  interrompue. Les autres programmes restent ouverts.
- **Retour en arrière** : rien à annuler.

## Réinitialiser la pile réseau

`modules/correction/Reset-TKNetworkStack.ps1`. Proposé par : `reseau-apipa`. **À tester pour de vrai
uniquement dans une machine virtuelle jetable.**

- **Ce qu'il fait** : enregistre la configuration actuelle dans `reports/`
  (`configuration-reseau-<session>.txt`, lisible, et `.netsh.txt`). Il lance ensuite, dans cet ordre,
  `netsh winsock reset`, `netsh int ip reset`, `ipconfig /release` puis `/renew`, et vide le cache DNS.
- **Garde-fous** :
  - depuis une session à distance (Bureau à distance, SSH, PowerShell distant), refus sans `-Force`,
    avec l'avertissement « vous allez perdre la main sur la machine » ;
  - si une adresse IP fixe est configurée, la réinitialisation IP et le renouvellement sont ignorés
    (sauf `-IncludeStaticIp`), car ils l'effaceraient ;
  - si la configuration ne peut pas être enregistrée, rien n'est réinitialisé.
- **Risque** : moyen. Coupure d'environ 30 secondes (fichiers réseau, VPN, appels). Certains VPN ou
  antivirus doivent être réparés après la réinitialisation de Winsock.
- **Après** : un redémarrage est nécessaire. TechKnife le dit et ne le lance pas.
- **Retour en arrière** : la configuration d'origine se trouve dans le fichier lisible. En N2 :
  `netsh -f configuration-reseau-<session>.netsh.txt`.

## Réparer Windows Update

`modules/correction/Repair-TKWindowsUpdate.ps1` (N2). Proposé par : `maj-dernier-correctif`,
`evenements-mises-a-jour`. **À tester pour de vrai uniquement dans une machine virtuelle jetable.**

- **Ce qu'il fait** : arrête `wuauserv`, `BITS`, `cryptsvc` et `msiserver`. Il **renomme**
  `C:\Windows\SoftwareDistribution` et `C:\Windows\System32\catroot2` en `<nom>.old-<date>` (rien
  n'est supprimé), puis relance les services, même si une étape a échoué. Il signale un
  redémarrage en attente : redémarrer d'abord règle souvent le problème.
- **Prérequis** : service Windows Update présent et non désactivé (une désactivation peut être voulue
  sur un parc géré).
- **Risque** : moyen. L'historique affiché des mises à jour repart de zéro (les mises à jour
  installées le restent) et les téléchargements sont refaits.
- **Retour en arrière** (N2, en administrateur) :
  1. `net stop wuauserv`, `net stop bits`, `net stop cryptsvc` ;
  2. supprimer les nouveaux dossiers `SoftwareDistribution` et `catroot2` ;
  3. redonner leur nom d'origine aux dossiers `.old-<date>` ;
  4. `net start cryptsvc`, `net start bits`, `net start wuauserv`.
  Si tout va bien après quelques jours, les dossiers `.old-<date>` peuvent être supprimés pour récupérer leur place.

## Vérifier l'intégrité de Windows

`modules/correction/Repair-TKSystemFiles.ps1` (N2, long). Proposé par : `evenements-ecrans-bleus`,
`evenements-plantages-applications` (plusieurs applications différentes). **À tester pour de vrai
uniquement dans une machine virtuelle jetable.**

- **Ce qu'il fait**, dans l'ordre :
  1. `DISM /Online /Cleanup-Image /CheckHealth` (lecture, moins d'une minute) ;
  2. `DISM ... /ScanHealth` (lecture, 5 à 15 minutes) ;
  3. `DISM ... /RestoreHealth`, seulement si le contrôle trouve un défaut réparable, avec une
     **question à part** (10 à 30 minutes, Internet nécessaire ; avec `-Force`, seulement si
     `-IncludeRestoreHealth` est donné) ;
  4. `sfc /scannow` (10 à 20 minutes).
  La progression s'affiche. DISM est lancé avec `/English` pour que ses messages soient interprétés
  de la même façon sur tous les postes ; les codes d'erreur courants (`0x800F081F`, `0x800F0906`,
  `0x800F0907`…) sont expliqués en clair. Les messages de SFC sont reconnus en français et en anglais.
- **Risque** : faible (seuls des fichiers de Windows abîmés sont remplacés), mais le poste est
  ralenti pendant longtemps. Ne pas l'éteindre.
- **Retour en arrière** : aucun n'est nécessaire. Les documents et logiciels ne sont pas touchés.
  Journaux : `C:\Windows\Logs\DISM\dism.log` et `C:\Windows\Logs\CBS\CBS.log`.

## Nettoyage Linux

`modules/linux/tk-cleanup.sh`. Proposé par : `linux-disques` quand `/` ou `/var` manque de place.

- **Ce qu'il fait** : `apt-get clean` (paquets déjà installés, retéléchargeables), puis
  `journalctl --vacuum-time=<N>d` (`JournauxConservationJours`, 30 par défaut, `config/seuils.conf`).
  Il **liste** ensuite les noyaux plus anciens que celui en cours, sans jamais les supprimer, et
  affiche l'espace libéré sur `/var`.
- **Risque** : faible. L'historique du journal plus ancien que la durée choisie n'est plus consultable.
- **Retour en arrière** : inutile pour le cache ; impossible pour les journaux supprimés. Retirer
  d'anciens noyaux est une décision N2 (`sudo apt autoremove --purge`, après avoir vérifié que le
  noyau actuel démarre bien).

## Redémarrer un service en échec

`modules/linux/tk-restart-service.sh`. Proposé par : `linux-services-echec`.

- **Ce qu'il fait** : le service est choisi **uniquement** dans la liste de `systemctl --failed`.
  S'il n'y en a qu'un, il est retenu d'office ; sinon, on choisit son numéro ou on le donne avec
  `--service`. Le module affiche les 20 dernières lignes de son journal **avant** le redémarrage,
  lance `systemctl restart`, puis contrôle son état quelques secondes après.
- **Risque** : faible à moyen selon le service. Relancer un service sans comprendre son erreur peut
  la reproduire ; lisez le journal affiché avant de confirmer.
- **Retour en arrière** : `sudo systemctl stop <service>` si le service pose problème une fois relancé.
