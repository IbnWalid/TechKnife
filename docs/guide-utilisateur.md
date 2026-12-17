# Guide utilisateur

Ce guide s'adresse au technicien ou à la technicienne qui utilise TechKnife chez un client.
Il explique comment lancer l'outil, lire un diagnostic et remettre un rapport.
La liste complète des vérifications est dans le [catalogue des vérifications](catalogue-des-verifications.md).

## Avant d'intervenir

- **Autorisation** : intervenez seulement sur une machine que le client vous a confiée. Les
  vérifications réseau (ping de la passerelle, résolution de `example.com`, connexion au port 443)
  restent sur la machine et vers Internet. Elles ne visitent aucune autre machine du réseau.
- **Clé USB** : copiez le dossier `TechKnife` entier, en FAT32, exFAT ou NTFS. Le nom du dossier et la
  lettre du lecteur n'ont pas d'importance.
- **Droits** : lancez TechKnife avec un compte normal. Les diagnostics fonctionnent sans droits
  administrateur. Quelques vérifications sont alors partielles et le signalent par le statut
  « Non vérifiée ». Avec les droits administrateur (« Exécuter en tant qu'administrateur », ou
  `sudo bash launch.sh` sous Linux), ces vérifications deviennent complètes. Le catalogue indique
  lesquelles en ont besoin.

## Lancer TechKnife

### Windows

1. Double-cliquez sur `Launch.cmd`.
2. Le menu affiche les modules par catégorie, avec leur niveau (`[N1]`, `[N2]`).
3. Tapez un numéro, ou `0` pour le bilan rapide.

Sans menu, depuis PowerShell, dans le dossier de TechKnife :

```
.\Launch.ps1 -List                                   # liste des modules
.\Launch.ps1 -QuickScan                              # bilan rapide, un seul rapport
.\Launch.ps1 -Module Get-TKStorageDiagnostic         # un module précis
```

Si Windows affiche un avertissement SmartScreen ou si l'antivirus bloque le lancement, voir la
[FAQ](faq.md). Elle explique la cause sans jamais proposer de désactiver la protection.

### Linux (Debian, Ubuntu)

Toujours `bash launch.sh`, jamais `./launch.sh` : la FAT ne conserve pas le droit d'exécution.

```
bash launch.sh                       # menu
bash launch.sh --quick-scan          # bilan rapide
bash launch.sh --module tk-server-health
```

## Le menu

| Touche | Action |
|---|---|
| `0` | Bilan rapide : tous les diagnostics N1 en lecture seule, puis un seul rapport |
| numéro | Lance le module correspondant |
| `S` | Active ou désactive la simulation (les modules qui modifient le système ne font que décrire) |
| `?` | Aide |
| `Q` | Quitte. Sous Windows, propose le résumé de l'intervention pour le client |

Marqueurs : `[ADMIN]` droits administrateur requis, `[MODIFIE]` peut modifier le système (toujours
après simulation et confirmation). Les corrections sont regroupées à la fin du menu, après les diagnostics. Les modules `[ADMIN]` apparaissent en gris quand la session n'a pas
ces droits.

Après un diagnostic, un récapitulatif s'affiche :

| Touche | Action |
|---|---|
| `D` | Détail de chaque point : constat, explication, conseils numérotés |
| `R` | Ouvre le rapport (HTML sous Windows, texte sous Linux) |
| `C` | Corrige un point (affiché seulement si une correction existe : voir « Corriger un problème ») |
| Entrée | Retour au menu |

## Lire un diagnostic

Chaque vérification donne un **statut**, un **constat** (ce qui a été vu), une **explication**
(pourquoi c'est important) et des **conseils** (quoi faire, dans l'ordre).

| Statut | Signification |
|---|---|
| OK | Rien à signaler |
| Info | Constat utile, sans action nécessaire (par exemple un VPN détecté) |
| À surveiller | Pas bloquant aujourd'hui, mais à traiter ou à signaler au client |
| Critique | Cause probable d'une panne ou d'un risque : à traiter en priorité |
| Non vérifiée | Lecture impossible (droits, composant absent, service arrêté). La raison est donnée |

Un statut « Non vérifiée » n'est pas une erreur de TechKnife. Il dit honnêtement ce qui n'a pas pu
être lu. Une vérification qui échoue ne fait jamais planter le module, et un module qui plante ne
fait jamais tomber le menu.

Sous Linux, si PowerShell 7 est installé, le menu peut aussi proposer des modules PowerShell
compatibles. Ils affichent eux-mêmes leurs vérifications et écrivent leur rapport, mais le
récapitulatif avec `D` et `R` n'est proposé que pour les modules Bash.

Les seuils (espace disque, ancienneté des mises à jour, nombre d'erreurs…) sont réglables dans
`config/seuils.psd1` (Windows) et `config/seuils.conf` (Linux). Les deux fichiers portent les mêmes noms.

## Le bilan rapide

Le bilan rapide (`0`) enchaîne les diagnostics N1 en lecture seule :

- **Windows** : événements, performance, réseau, stockage, mises à jour, sécurité, domaine,
  matériel, impression ;
- **Linux** : réseau approfondi et santé du serveur.

Il produit **un seul rapport**, dans cet ordre :

1. **Résumé pour le dirigeant** : quelques phrases sans jargon, à lire au client ou à son responsable.
2. **Points critiques**, puis **points à surveiller**, chacun avec son explication et ses conseils.
3. **Détail des vérifications**, avec une colonne « Module » qui indique d'où vient chaque ligne.

Sur un **Windows Server**, la bannière affiche « Serveur » et le bilan rapide ajoute le diagnostic
« Santé d'un serveur Windows » (niveau N2). Sur un poste de travail, il n'en fait pas partie.

## Où sont les fichiers

| Dossier | Contenu |
|---|---|
| `reports/` | Rapports à remettre au client (`rapport-<module>-<session>.html` ou `.txt`) |
| `logs/` | Journal technique, journal d'intervention (`intervention-<session>.jsonl`), résultats bruts |

Si la clé USB est en lecture seule, TechKnife écrit dans un sous-dossier `TechKnife` du dossier
temporaire et affiche le chemin utilisé. En quittant avec `Q`, il propose de supprimer ce dossier.

## Remettre le rapport au client

- Le rapport HTML s'ouvre dans n'importe quel navigateur, sans connexion. Il s'imprime tel quel.
- Le **résumé de l'intervention** (proposé à la sortie sous Windows) liste en trois parties ce qui
  a été **consulté**, ce qui a été **modifié** et ce qui a été seulement **simulé**. Pour un
  diagnostic, la partie « modifié » est vide.
- Les rapports peuvent contenir des noms de machines, d'utilisateurs ou d'imprimantes. Remettez-les
  au client et ne les conservez pas au-delà de ce qui est convenu avec lui.

## Corriger un problème

Les diagnostics ne modifient rien : ils expliquent et conseillent. Pour certains constats, une
**correction** existe. Elle est indiquée dans la colonne « Correction disponible » du
[catalogue](catalogue-des-verifications.md) et décrite dans [corrections.md](corrections.md)
(ce qu'elle fait, son risque, comment revenir en arrière, les droits nécessaires).

L'enchaînement est toujours le même : **diagnostic, correction, revérification**.

### Exemple : disque système presque plein

1. Lancez « Stockage et santé des disques ». Le récapitulatif propose `C` parce qu'un point a une correction :

   ```
   Stockage et santé des disques : 1 critique, 4 OK
   Voir le détail (D) · Ouvrir le rapport (R) · Corriger (C) · Retour (Entrée)
   ```

2. Tapez `C`. TechKnife liste les points corrigeables et la correction de chacun :

   ```
   Corrections disponibles
       1. [ X ]  Espace libre faible : C: 3,1 Go libres (3 %).
                 Correction : [N1] Nettoyage des fichiers temporaires [MODIFIE]
   Numéro du point à corriger (Entrée = aucun) : 1
   ```

3. **Étape 1 sur 3, simulation** : la correction décrit ce qu'elle ferait, avec l'impact et un
   aperçu (« 1 248 fichier(s) de plus de 7 jours, 4,3 Go »). Rien n'est modifié.
4. **Étape 2 sur 3, application** : la correction affiche à nouveau son plan et demande
   « Appliquer « Nettoyage des fichiers temporaires » ? (o/N) ». La corbeille, elle, fait l'objet
   d'une question à part : demandez à l'utilisateur. À la fin : « 4,2 Go libérés sur C: ».
5. **Étape 3 sur 3, revérification** : TechKnife propose de refaire **seulement** la vérification
   concernée et affiche le résultat :

   ```
   Avant : [ X ]  Espace libre faible : C: 3,1 Go libres (3 %).
   Après : [ OK ] C: 7,3 Go libres (7 %).
   ```

L'état avant et l'état après sont inscrits au journal d'intervention, avec chaque action. Le
résumé remis au client les montre dans la partie « Ce qui a été modifié ».

### Bon à savoir

- Si la **simulation est active** (touche `S`), la correction s'arrête après l'étape 1.
- Une correction `[ADMIN]` lancée sans les droits fait sa simulation, puis demande de relancer
  TechKnife en tant qu'administrateur (`sudo bash launch.sh` sous Linux).
- Si un prérequis manque (poste hors domaine, service désactivé…), la simulation le dit et rien
  n'est appliqué.
- TechKnife ne redémarre jamais la machine et ne ferme jamais la session. Quand un redémarrage
  est nécessaire (réinitialisation de la pile réseau), il l'annonce : c'est à vous de choisir le moment.
- La réinitialisation de la pile réseau refuse de s'exécuter depuis une session à distance : vous
  perdriez la main sur la machine.
- Les corrections se lancent aussi seules, par le menu ou en ligne de commande :
  `.\Launch.ps1 -Module Clear-TKTempFiles -DryRun`, `sudo bash launch.sh --module tk-cleanup --dry-run`.

## Que faire ensuite

Quand un conseil dépasse le niveau N1 (contrôleur de domaine, serveur DHCP, pare-feu, matériel),
il dit « Escalader en N2 ». Les corrections N2 (Windows Update, intégrité de Windows) sont
longues ou délicates : lisez leur fiche dans [corrections.md](corrections.md) avant de les lancer.
