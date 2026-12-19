## Ce que change cette demande de fusion

<!-- Une ou deux phrases. Lien vers le ticket : « Corrige #12 ». -->

## Type de changement

- [ ] Correction de bug
- [ ] Nouveau module (diagnostic, correction, inventaire)
- [ ] Documentation
- [ ] Outillage, tests, CI

## Liste de contrôle

- [ ] `bash tools/check.sh` est vert en local.
- [ ] **Compatibilité Windows PowerShell 5.1** : testé avec `bash tools/test-windows.sh`, ou relu
      (pas de `??`, `?.`, ternaire, `&&`/`||`, `-Parallel`, `Join-Path` à 3 arguments…).
- [ ] Les fichiers `.ps1`/`.psm1`/`.psd1` sont en UTF-8 avec BOM et CRLF ; les `.sh`/`.bats` en LF sans BOM.
- [ ] Des tests couvrent le changement ; les commandes système sont simulées (`Mock`, témoins).
- [ ] **Vocabulaire défensif** : diagnostic, vérification, correction, rapport. Aucun terme offensif.
- [ ] **Aucune donnée réelle** : ni nom de machine, d'utilisateur ou de client, ni adresse IP réelle
      (seulement `192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`, `127.0.0.1`, `example.com`).
- [ ] Une correction passe par la simulation puis la confirmation, et le test de contrat est vert.
- [ ] Le catalogue est régénéré si une vérification a changé (`tools/New-TKCatalog.ps1`).
- [ ] La documentation et le `CHANGELOG.md` (section « Non publié ») sont à jour.
- [ ] Le code repris d'ailleurs (licence MIT, Apache 2.0 ou BSD) est noté dans `THIRD_PARTY.md`.
