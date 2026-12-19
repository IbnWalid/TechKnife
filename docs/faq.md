# Questions fréquentes

- [Mon antivirus ou SmartScreen bloque TechKnife](#mon-antivirus-ou-smartscreen-bloque-techknife)
- [Pourquoi `Launch.cmd` contient-il `-ExecutionPolicy Bypass` ?](#pourquoi-launchcmd-contient-il--executionpolicy-bypass-)
- [J'ai téléchargé le zip : Windows refuse de lancer les scripts](#jai-téléchargé-le-zip--windows-refuse-de-lancer-les-scripts)
- [Ma clé USB est en lecture seule](#ma-clé-usb-est-en-lecture-seule)
- [Où sont écrits les journaux et les rapports ?](#où-sont-écrits-les-journaux-et-les-rapports-)
- [Est-ce un outil de piratage ?](#est-ce-un-outil-de-piratage-)

## Mon antivirus ou SmartScreen bloque TechKnife

**Pourquoi.** TechKnife est fait de scripts PowerShell lancés depuis une clé USB. Pour un antivirus,
ce comportement ressemble à celui de beaucoup d'outils malveillants, même si le contenu est
inoffensif. SmartScreen, de son côté, se méfie des fichiers téléchargés depuis Internet qui sont peu
répandus : c'est le cas d'un petit projet open source.

**Ce qu'il ne faut jamais faire : désactiver la protection**, même un instant, pour faire
fonctionner TechKnife. Une protection désactivée sur la machine d'un client est une faute, quel que
soit l'outil.

**Ce qu'il faut faire :**

1. **Vérifiez l'origine.** Téléchargez TechKnife uniquement depuis la page des versions du dépôt
   officiel, puis vérifiez la somme SHA-256 du zip (voir [installation sur clé USB](installation-cle-usb.md)).
   Si la somme ne correspond pas, n'utilisez pas le fichier.
2. **Relisez le fichier signalé.** Ouvrez-le dans un éditeur de texte. Tout le code est lisible et
   commenté en français, sans code obfusqué, sans `-EncodedCommand` et sans téléchargement.
3. **SmartScreen** (« Windows a protégé votre ordinateur ») : si l'origine est vérifiée, débloquez
   le zip **avant** de l'extraire (question suivante). Ne cliquez pas sur « Exécuter quand même »
   pour un fichier dont vous n'avez pas vérifié l'origine.
4. **Sur un parc géré** : demandez au responsable informatique d'autoriser explicitement le dossier
   ou les fichiers de TechKnife, selon la procédure de l'entreprise. C'est sa décision, pas celle
   du technicien.
5. **Faux positif** : signalez-le à l'éditeur de l'antivirus (tous ont un formulaire pour cela),
   et ouvrez un ticket sur le dépôt pour prévenir les autres utilisateurs.

## Pourquoi `Launch.cmd` contient-il `-ExecutionPolicy Bypass` ?

`Bypass` est le nom officiel d'une valeur du paramètre `-ExecutionPolicy` de `powershell.exe`
(documentation Microsoft : *about_Execution_Policies*). Passé sur la ligne de commande, il ne
vaut **que pour le processus PowerShell lancé par TechKnife** : la stratégie d'exécution de la
machine et celle de l'utilisateur ne sont pas modifiées. À la fermeture de TechKnife, il n'en
reste aucune trace.

Sans ce paramètre, Windows refuse souvent d'exécuter des scripts copiés depuis une clé USB
(stratégie `Restricted` ou `RemoteSigned` avec des fichiers marqués comme venant d'ailleurs).
La stratégie d'exécution n'est pas une barrière de sécurité, mais un garde-fou contre le
lancement involontaire de scripts : TechKnife se lance par une action volontaire du technicien,
et chaque module peut être relu avant d'être lancé.

Une stratégie imposée par l'entreprise (stratégie de groupe `AllSigned`, AppLocker, WDAC) n'est pas
contournée par ce paramètre. Si TechKnife ne se lance pas sur un poste géré, voyez avec le
responsable informatique.

## J'ai téléchargé le zip : Windows refuse de lancer les scripts

Windows marque tout fichier téléchargé comme « provenant d'Internet ». Une fois extraits, les
scripts gardent cette marque : PowerShell peut refuser de les lancer, ou afficher un avertissement
à chaque module.

C'est à **vous** de retirer cette marque, après avoir vérifié la somme SHA-256 du zip. TechKnife
ne le fait jamais à votre place. Faites-le **sur le zip, avant l'extraction** :

- **Par l'explorateur** : clic droit sur le zip, puis *Propriétés*, cocher *Débloquer* et valider.
- **En PowerShell** :

  ```powershell
  Unblock-File -LiteralPath "$env:USERPROFILE\Downloads\TechKnife-0.1.0.zip"
  ```

Puis extrayez le zip sur la clé. Si vous avez déjà extrait sans débloquer, supprimez le dossier et
recommencez : c'est plus sûr que de débloquer chaque fichier.

## Ma clé USB est en lecture seule

TechKnife fonctionne quand même. Au démarrage, il détecte qu'il ne peut pas écrire dans ses dossiers
`logs/` et `reports/`, et se replie dans le dossier temporaire de l'utilisateur :

- Windows : `%TEMP%\TechKnife` ;
- Linux : `${TMPDIR:-/tmp}/TechKnife-<uid>`, privé à l'utilisateur.

Le chemin utilisé est affiché dans la bannière. En quittant (`Q`), TechKnife propose d'ouvrir ce
dossier pour copier les rapports sur un autre support, puis de le **supprimer** : rien ne reste
sur la machine du client. Une clé verrouillée en écriture est d'ailleurs une bonne pratique chez
un client dont la machine est peut-être infectée.

## Où sont écrits les journaux et les rapports ?

Dans les dossiers `logs/` et `reports/` de TechKnife, sur la clé. Si la clé est en lecture seule,
dans le dossier de repli décrit ci-dessus. Ces fichiers contiennent le nom de la machine et de
l'utilisateur : voir la [charte d'usage responsable](usage-responsable.md#3-protéger-les-données-personnelles-du-client)
pour leur durée de conservation et leur suppression.

## Est-ce un outil de piratage ?

**Non.** TechKnife est une boîte à outils de **maintenance** pour techniciens N1/N2 : diagnostic,
explication, correction de pannes courantes, rapport pour le client. Il est conçu pour pouvoir être
sorti devant un client ou un responsable informatique.

Ce qui le distingue d'un outil offensif :

- **Il ne contourne aucune protection.** Il ne désactive ni l'antivirus ni le pare-feu, ne
  contourne pas l'AMSI et ne collecte aucun mot de passe. Il n'efface aucun journal Windows, et ne
  laisse ni service, ni tâche planifiée, ni clé de démarrage.
- **Il est transparent.** Chaque action est écrite dans un journal d'intervention lisible par le
  client, et le code est en clair, commenté en français.
- **Il demande avant d'agir.** Toute modification passe par une simulation, puis par une
  confirmation explicite. Rien n'est modifié en arrière-plan.
- **Il reste sur la machine locale.** Les tests réseau se limitent à la passerelle, aux serveurs
  DNS configurés et à `example.com`. La future vérification des ports ciblera la machine locale par
  défaut, avec un bandeau d'autorisation.
- **Il est vérifiable.** C'est un projet open source sous licence MIT : son code, ses tests et
  l'historique de ses modifications sont publics.

Les règles d'utilisation sont dans la [charte d'usage responsable](usage-responsable.md).
