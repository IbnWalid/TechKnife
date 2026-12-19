# Checklist avant de rendre le dépôt public

À suivre une fois, avant de passer le dépôt GitHub en **public** et de publier la v0.1.0. Les réglages
GitHub ne sont pas dans le code : ils se font à la main, dans *Settings*.

## 1. Réglages GitHub

### Sécurité (*Settings → Code security*)

- [ ] **Private vulnerability reporting** : activé. C'est le canal décrit dans
      [SECURITY.md](../SECURITY.md) (bouton « Report a vulnerability »).
- [ ] **Dependabot alerts** : activé.
- [ ] **Dependabot security updates** : activé. Les mises à jour de version des actions sont déjà
      configurées dans `.github/dependabot.yml`.
- [ ] **Secret scanning** : activé.
- [ ] **Push protection** : activé. Un push qui contient un secret reconnu est refusé.

### Protection de `main` (*Settings → Branches* ou *Rules → Rulesets*)

- [ ] Règle sur `main` :
  - demande de fusion (PR) obligatoire avant de fusionner ;
  - vérifications obligatoires : les jobs de la CI (Secrets, Lint Bash, Tests Bash, Lint PowerShell,
    Tests Pester ×3), et la branche doit être à jour ;
  - **force-push interdit** et **suppression interdite**.
- [ ] Optionnel : protéger aussi les tags `v*` (seuls les mainteneurs peuvent les créer, personne
      ne peut les déplacer).

### Actions (*Settings → Actions → General*)

- [ ] *Workflow permissions* : **Read repository contents** (lecture seule par défaut). Les
      workflows demandent eux-mêmes les droits nécessaires.
- [ ] *Allow GitHub Actions to create and approve pull requests* : décoché.

### Présentation du dépôt (*page d'accueil → roue dentée « About »*)

- [ ] Description : « Boîte à outils portable et transparente pour techniciens N1/N2 : diagnostic,
      correction simulée puis confirmée, rapport pour le client. PowerShell et Bash, en français. »
- [ ] Sujets (*topics*) : `powershell`, `bash`, `sysadmin`, `helpdesk`, `diagnostic`, `glpi`,
      `wazuh`, `french`.
- [ ] Cocher *Releases* ; décocher *Packages* et *Deployments* s'ils sont vides.

## 2. Vérifications

- [ ] **CI verte** sur le dernier commit de `main`.
- [ ] **Aucun secret sur tout l'historique** : le job « Secrets » est vert, et en local :

  ```bash
  bash tools/secrets.sh --install   # une fois
  bash tools/check.sh secrets
  ```

- [ ] **Exemples anonymisés** : le test `tests/pester/Exemples.Tests.ps1` est vert (exemples à jour,
      ni le nom de la machine ni celui de l'utilisateur, seulement des adresses de documentation).
      Ouvrez aussi un rapport de `docs/exemples/` pour le relire.
- [ ] **Aucune trace d'outils ou de notes internes** dans les fichiers versionnés :

  ```bash
  git ls-files | grep -iE '(^|/)\.notes/|CLAUDE\.md' || echo "rien"
  git grep -n -i -E 'claude|anthropic|chatgpt|copilot|mission [0-9]' -- ':!docs/checklist-publication.md' || echo "rien"
  ```

  Les dossiers de notes de travail et les fichiers d'instructions locaux doivent rester hors du
  dépôt (`.gitignore` ou `.git/info/exclude`).
- [ ] **Adresse électronique des commits** : celle que vous voulez rendre publique.

  ```bash
  git log --all --format='%an <%ae>' | sort | uniq -c
  git log --all --format='%cn <%ce>' | sort | uniq -c
  ```

  Une seule identité doit apparaître. Pour ne pas exposer votre adresse personnelle, GitHub propose
  une adresse `…@users.noreply.github.com` (*Settings → Emails*). Changer l'adresse des commits
  **déjà poussés** réécrirait l'historique : à décider avant de rendre le dépôt public, jamais après.
- [ ] **Liens de la documentation** : le test des liens internes est vert
      (`tests/pester/Liens.Tests.ps1`).
- [ ] **Paquet** : `pwsh -NoProfile -File tools/New-TKPackage.ps1` réussit, puis le zip extrait sur une
      vraie clé se lance sous Windows (`Launch.cmd`).
- [ ] **README relu** sur la page GitHub : badges, liens vers les exemples, le guide et la charte.

## 3. Rendre public, puis publier v0.1.0

1. *Settings → General → Danger Zone → Change repository visibility* → **Public**.
2. Revérifiez que la *Private vulnerability reporting* et la *Push protection* sont toujours actives :
   certains réglages dépendent de la visibilité.
3. Publiez la v0.1.0 en suivant [publier-une-version.md](publier-une-version.md) : tag `v0.1.0`,
   brouillon créé par le workflow, relecture, puis *Publish release*.
4. Vérifiez l'attestation du zip publié :

   ```bash
   gh attestation verify TechKnife-0.1.0.zip --repo IbnWalid/TechKnife
   ```
