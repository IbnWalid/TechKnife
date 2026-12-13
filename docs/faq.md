# Questions fréquentes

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

## Mon antivirus ou SmartScreen bloque TechKnife

C'est possible : des scripts PowerShell lancés depuis une clé USB ressemblent, pour un antivirus,
à beaucoup d'outils malveillants. **Ne désactivez jamais la protection** pour faire fonctionner
TechKnife. À la place :

1. Vérifiez que la copie de TechKnife vient d'une source de confiance (dépôt officiel, version publiée).
2. Ouvrez le fichier signalé dans un éditeur de texte : tout le code est lisible et commenté en
   français, sans code obfusqué ni téléchargement.
3. Si le blocage persiste sur un parc géré, demandez au responsable informatique d'autoriser
   explicitement le dossier ou les fichiers de TechKnife, selon la procédure de l'entreprise.
4. Si vous pensez à un faux positif, signalez-le à l'éditeur de l'antivirus.

## Où sont écrits les journaux et les rapports ?

Dans les dossiers `logs/` et `reports/` de TechKnife. Si la clé est en lecture seule, TechKnife
se replie dans le dossier temporaire de l'utilisateur (`%TEMP%\TechKnife` sous Windows,
`${TMPDIR:-/tmp}/TechKnife-<uid>` sous Linux) et affiche le chemin. En quittant, il propose
d'ouvrir ce dossier pour copier les rapports, puis de le supprimer.
