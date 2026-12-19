# Usage responsable

TechKnife est un outil de **maintenance**. Il aide à constater, expliquer et corriger des pannes
courantes, de façon transparente pour la personne ou l'entreprise qui possède la machine. Cette
charte dit comment l'utiliser. Elle engage chaque technicien et technicienne qui s'en sert.

## 1. N'intervenir qu'avec l'autorisation du propriétaire

- Lancez TechKnife uniquement sur un système dont vous êtes responsable, ou pour lequel le
  propriétaire (le client, son responsable informatique, votre employeur) vous a donné son accord.
- Pour une intervention chez un client, l'accord fait normalement partie de la demande
  d'intervention ou du contrat de maintenance. En cas de doute, demandez-le, de préférence par écrit.
- Une **correction** modifie le système. Expliquez au client ce qu'elle va faire avant de
  l'appliquer. La simulation (`S` dans le menu, `-DryRun`, `--dry-run`) sert justement à le lui montrer.
- Les corrections marquées `[ADMIN]` demandent des droits administrateur. N'utilisez que des comptes
  que l'on vous a confiés pour cette intervention.

## 2. Être transparent envers le client

TechKnife écrit chaque action dans un **journal d'intervention** (`logs/intervention-<session>.jsonl`) :
ce qui a été **consulté**, ce qui a été **modifié** et ce qui a été seulement **simulé**, avec
l'heure, le résultat et le module.

- En quittant le menu (`Q`), TechKnife propose un **résumé lisible** de ce journal, en HTML et en
  texte. Remettez-le au client avec le rapport de diagnostic.
- Une réussite partielle y est signalée (« Réussite partielle - non fait : … »). Ne la présentez pas
  comme une réussite complète.
- Le client peut relire chaque module avant son lancement : le code est lisible et commenté en
  français, sans code obfusqué ni téléchargement.

## 3. Protéger les données personnelles du client

Les journaux et les rapports contiennent des informations qui permettent d'identifier des personnes
ou des machines :

- le **nom de la machine** et le **nom de l'utilisateur** de la session, dans chaque ligne du
  journal d'intervention et en tête des rapports ;
- selon les modules : noms d'imprimantes, de partages, de lecteurs réseau, de services, adresses IP
  locales, nom du domaine, extraits de journaux d'événements.

### Où sont-elles stockées ?

| Emplacement | Contenu |
|---|---|
| `logs/` dans le dossier de TechKnife (sur la clé USB) | Journal d'intervention, journal technique, résultats bruts des diagnostics |
| `reports/` dans le dossier de TechKnife | Rapports HTML et texte, résumé de l'intervention |
| Dossier temporaire de la machine (`%TEMP%\TechKnife`, `${TMPDIR:-/tmp}/TechKnife-<uid>`) | Les mêmes fichiers, **seulement** si la clé est en lecture seule ; le chemin est affiché |

TechKnife n'envoie **rien** sur Internet. Les seules connexions sont les tests réseau des
diagnostics, vers la passerelle, les serveurs DNS configurés et `example.com`. Ils ne transmettent
aucune donnée.

### Combien de temps les garder ?

Appliquez le principe de **minimisation** du RGPD : ne collecter que ce qui est nécessaire, et ne
le garder que le temps nécessaire.

- Remettez les rapports au client, puis supprimez-les de votre clé une fois l'intervention close,
  sauf si une durée de conservation est convenue avec lui, par exemple dans le contrat de maintenance.
- Ne copiez pas les journaux d'un client sur un autre support, et ne les partagez pas, pas même
  pour demander de l'aide, sans les avoir **anonymisés** (voir plus bas).
- Une clé USB se perd : préférez une clé chiffrée (BitLocker To Go, VeraCrypt…) si elle contient des
  rapports de clients.

Ce rappel n'est pas un conseil juridique. Pour les obligations exactes de votre structure,
rapprochez-vous de son ou sa délégué·e à la protection des données, ou consultez le site de la CNIL.

### Comment les supprimer ?

- **Sur la clé** : supprimez le contenu des dossiers `logs/` et `reports/` de TechKnife. Ils sont
  recréés vides au lancement suivant.
- **Sur la machine du client** : il n'y a rien à supprimer, sauf en cas de repli dans le dossier
  temporaire. TechKnife propose alors, en quittant, d'ouvrir ce dossier pour copier les rapports,
  puis de le supprimer. Si la session a été interrompue, supprimez à la main le dossier indiqué au
  démarrage (`%TEMP%\TechKnife` sous Windows).

### Partager un journal pour signaler un problème

Avant de joindre un extrait de journal ou de rapport à un signalement :

- remplacez le nom de la machine, de l'utilisateur et du domaine par des valeurs fictives
  (`PC-DEMO-01`, `technicien`, `exemple.local`) ;
- remplacez les adresses IP par des adresses de documentation (`192.0.2.10`, `198.51.100.1`) ;
- retirez tout nom de client, de personne, de partage ou d'imprimante.

Des exemples de rapports déjà anonymisés sont dans [docs/exemples/](exemples/).

## 4. Vérification des ports : uniquement sur un périmètre autorisé

La future fonction « Vérification des ports ouverts » et toute découverte réseau ne doivent être
utilisées que sur des réseaux dont vous êtes responsable, ou avec une **autorisation écrite** du
propriétaire.

- Par défaut, elles ciblent la **machine locale** (`127.0.0.1`).
- Elles affichent un bandeau d'autorisation et demandent une confirmation avant de commencer.
- Vérifier les ports d'un réseau sans autorisation peut être illégal, et toujours contraire à cette charte.

## 5. Ce que TechKnife ne fera jamais

TechKnife ne contourne aucune protection :

- il ne désactive ni l'antivirus ni le pare-feu ;
- il ne collecte aucun mot de passe ni identifiant ;
- il n'efface aucun journal Windows ;
- il ne s'installe pas durablement : ni service, ni tâche planifiée, ni clé de démarrage.

Une contribution qui irait dans ce sens sera refusée ([CONTRIBUTING.md](../CONTRIBUTING.md)).

Si vous découvrez une faille de sécurité dans TechKnife, signalez-la en privé : voir
[SECURITY.md](../SECURITY.md).
