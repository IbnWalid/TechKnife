# Installer TechKnife sur une clé USB

TechKnife tient dans un seul dossier de moins de 1 Mo. Il n'installe rien sur les machines où vous
le lancez. Ce guide explique comment préparer une clé, vérifier ce que vous avez téléchargé, et
mettre la clé à jour.

## 1. Préparer la clé

- **Système de fichiers : exFAT** de préférence, **FAT32** accepté. NTFS fonctionne aussi sous Windows,
  mais une clé NTFS est souvent en lecture seule sous Linux.
- Tous les noms de fichiers de TechKnife sont compatibles FAT32 et exFAT, et ses chemins font moins
  de 200 caractères. La lettre du lecteur et le nom du dossier n'ont pas d'importance, même avec des
  espaces.
- Une clé avec un **verrou d'écriture** est un bon choix chez un client dont la machine est peut-être
  infectée. TechKnife fonctionne alors en lecture seule et écrit ses rapports dans le dossier
  temporaire (voir la section 5).
- Si la clé contiendra des rapports de clients, préférez une clé chiffrée (BitLocker To Go, par
  exemple). Voir la [charte d'usage responsable](usage-responsable.md#3-protéger-les-données-personnelles-du-client).

## 2. Télécharger et vérifier

1. Sur la page **Releases** du dépôt GitHub, téléchargez **les deux fichiers** de la dernière version :
   - `TechKnife-<version>.zip` ;
   - `SHA256SUMS`.
2. **Vérifiez la somme SHA-256** : elle prouve que le zip n'a pas été modifié ni abîmé en route.

   Sous Windows (PowerShell) :

   ```powershell
   cd "$env:USERPROFILE\Downloads"
   (Get-FileHash -LiteralPath .\TechKnife-0.1.0.zip -Algorithm SHA256).Hash.ToLower()
   Get-Content .\SHA256SUMS
   ```

   Les deux valeurs doivent être **identiques**.

   Sous Linux :

   ```bash
   cd ~/Téléchargements
   sha256sum -c SHA256SUMS
   ```

   La commande doit répondre `TechKnife-0.1.0.zip: OK`.

   **Si la somme ne correspond pas, n'utilisez pas le fichier** : supprimez-le et téléchargez-le à nouveau.

3. *Facultatif, pour aller plus loin* : chaque version publiée porte une **attestation de
   provenance**. Elle prouve que le zip a été construit par l'intégration continue du dépôt, à partir
   du code publié. Avec l'outil `gh` de GitHub :

   ```
   gh attestation verify TechKnife-0.1.0.zip --repo IbnWalid/TechKnife
   ```

## 3. Débloquer le zip (Windows) et extraire

Windows marque les fichiers téléchargés comme « provenant d'Internet », et PowerShell peut alors
refuser de lancer les scripts. **Après avoir vérifié la somme**, retirez cette marque sur le zip,
**avant** de l'extraire :

- par l'explorateur : clic droit sur le zip, puis *Propriétés*, cocher *Débloquer* et valider ;
- ou en PowerShell :

  ```powershell
  Unblock-File -LiteralPath .\TechKnife-0.1.0.zip
  ```

C'est à vous de faire ce choix : TechKnife ne débloque jamais rien lui-même.

Ensuite, extrayez le zip **à la racine de la clé**, par exemple en `E:\`. Vous obtenez un dossier
`E:\TechKnife`.

Sous Linux : `unzip TechKnife-0.1.0.zip -d /media/<vous>/<clé>/`.

## 4. Lancer TechKnife

- **Windows** : double-cliquez sur `Launch.cmd` dans le dossier `TechKnife`. Il lance Windows
  PowerShell 5.1, présent sur tous les Windows 10, 11 et Server 2016 ou plus récents.
  `-ExecutionPolicy Bypass` ne vaut que pour ce processus ([FAQ](faq.md)).
- **Linux** : `bash launch.sh` depuis le dossier `TechKnife`. Utilisez toujours `bash launch.sh` :
  la FAT ne conserve pas le droit d'exécution, `./launch.sh` ne fonctionnerait pas.

Le mode d'emploi complet est dans le [guide utilisateur](guide-utilisateur.md).

## 5. Ce qui reste sur la machine du client

**Rien**, sauf ce que vous choisissez d'y écrire :

- les journaux et les rapports sont écrits **sur la clé**, dans `TechKnife\logs` et `TechKnife\reports` ;
- **exception** : si la clé est en lecture seule, ils vont dans le dossier temporaire de l'utilisateur
  (`%TEMP%\TechKnife` sous Windows, `${TMPDIR:-/tmp}/TechKnife-<uid>` sous Linux). Le chemin est
  affiché dans la bannière. En quittant, TechKnife propose de l'ouvrir pour copier les rapports,
  puis de le **supprimer**.

Les corrections que vous appliquez modifient bien sûr la machine, toujours après simulation et
confirmation, et sont toutes notées dans le journal d'intervention.

## 6. Mettre la clé à jour

1. Téléchargez et vérifiez la nouvelle version (sections 2 et 3).
2. **Mettez de côté les rapports** que vous voulez garder (`TechKnife\reports`), puis supprimez ceux
   dont vous n'avez plus besoin.
3. Supprimez l'ancien dossier `TechKnife` de la clé, puis extrayez le nouveau zip à sa place. Un
   remplacement complet évite de garder un ancien module supprimé de la nouvelle version.
4. Lancez `Launch.cmd` : la version s'affiche dans la bannière.

Si vous avez réglé des seuils dans `config/seuils.psd1` ou `config/seuils.conf`, notez vos valeurs
avant de remplacer le dossier, puis reportez-les.

Le [CHANGELOG](../CHANGELOG.md) dit ce qui change d'une version à l'autre.
