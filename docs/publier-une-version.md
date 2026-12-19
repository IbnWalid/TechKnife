# Publier une version

Procédure pour la personne qui maintient TechKnife. La publication est **préparée** par le workflow
`.github/workflows/release.yml`, mais elle ne se fait jamais toute seule. Chaque étape visible du
public reste une action humaine : pousser le tag, relire le brouillon, publier.

Ce que fait le workflow quand un tag `v*` est poussé :

1. il refait **toutes** les vérifications de la CI : shellcheck, bats, lint, Pester (Windows
   PowerShell 5.1, PowerShell 7 sous Windows et Linux) et scan des secrets sur tout l'historique ;
2. il vérifie que le tag correspond au fichier `VERSION` ;
3. il construit le paquet (`tools/New-TKPackage.ps1`) et vérifie sa somme ;
4. il crée une **attestation de provenance** du zip, qui prouve qu'il a été construit ici, à partir de ce tag ;
5. il crée un **brouillon** de version avec le zip, `SHA256SUMS` et la section du CHANGELOG.

Seul le dernier job a des droits d'écriture : brouillon de version et attestation.

## 1. Préparer la version

Sur `main`, à jour et avec une CI verte :

1. **Numéro de version** dans le fichier `VERSION`, selon [SemVer](https://semver.org/lang/fr/) :
   - correctif : `0.1.1` ;
   - nouvelles fonctions : `0.2.0` ;
   - changement incompatible : `1.0.0`.
2. **CHANGELOG** : renommez `## [Non publié]` en `## [x.y.z] - AAAA-MM-JJ`, avec la date du jour.
   Ajoutez au-dessus une nouvelle section `## [Non publié]` vide, et mettez à jour les liens en bas du
   fichier (`[Non publié]` compare désormais `vx.y.z...HEAD`).
3. **Vérifiez en local** :

   ```bash
   bash tools/check.sh                       # tout doit être vert, secrets compris
   bash tools/test-windows.sh                # depuis WSL : Windows PowerShell 5.1 et pwsh.exe
   pwsh -NoProfile -File tools/New-TKPackage.ps1
   ```

   Un test vérifie que le CHANGELOG a bien une section datée pour la version de `VERSION`.
4. **Commit** : `git commit -am "version x.y.z"`, puis poussez `main` et attendez une CI verte.

## 2. Créer et pousser le tag

```bash
git tag -a vx.y.z -m "TechKnife x.y.z"
git push origin vx.y.z
```

Le tag doit être **exactement** `v` suivi du contenu de `VERSION`, sinon le workflow s'arrête. Le
workflow démarre tout seul : suivez-le dans l'onglet **Actions**, workflow « Publication ».

Si le tag existe déjà, sans brouillon (par exemple après un échec réseau), relancez le workflow à la
main depuis l'onglet Actions : *Run workflow*, puis choisissez **le tag** dans « Use workflow from ».
Lancé sur une branche, le workflow refuse de publier : le commit vérifié doit être celui du tag.

## 3. Relire le brouillon

Dans **Releases**, ouvrez le brouillon « TechKnife x.y.z » :

- les notes reprennent la section du CHANGELOG : relisez-les comme un utilisateur ;
- deux fichiers sont joints : `TechKnife-x.y.z.zip` et `SHA256SUMS` ;
- téléchargez le zip, puis vérifiez la somme et l'attestation :

  ```bash
  sha256sum -c SHA256SUMS
  gh attestation verify TechKnife-x.y.z.zip --repo IbnWalid/TechKnife
  ```

  La commande `gh attestation verify` doit confirmer que le zip a été construit par le workflow
  `release.yml` du dépôt, à partir du tag `vx.y.z`.
- *Recommandé* : extrayez le zip sur une vraie clé USB, lancez `Launch.cmd` sur un Windows réel,
  regardez la bannière (version) et faites un bilan rapide.

## 4. Publier

Si tout est bon, cliquez sur **Publish release**. La version devient visible de tous, et le lien
« dernière version » du README pointe vers elle.

Si quelque chose ne va pas : supprimez le brouillon, corrigez sur `main`, puis recommencez avec un
**nouveau** numéro de version. Ne déplacez jamais un tag déjà poussé, car quelqu'un l'a peut-être
déjà récupéré.

## 5. Après la publication

- Vérifiez que la page de la version affiche bien les deux fichiers.
- Annoncez la version là où c'est utile : README, réseaux professionnels.
- Les alertes Dependabot et les signalements de sécurité privés arrivent dans l'onglet **Security**
  (voir [SECURITY.md](../SECURITY.md)).
