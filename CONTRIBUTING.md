# Contribuer à TechKnife

Merci de votre intérêt ! TechKnife est une boîte à outils de maintenance pour techniciens et
techniciennes N1/N2. Les contributions sont bienvenues : correction de bug, nouveau module,
documentation, traduction d'un message peu clair.

En participant, vous acceptez le [code de conduite](CODE_OF_CONDUCT.md) et la
[charte d'usage responsable](docs/usage-responsable.md).

## Ce que nous acceptons, et ce que nous refusons

**Bienvenu** : un diagnostic qui explique une panne courante, une correction prudente avec
simulation et retour en arrière, une meilleure explication pour le client, un test qui manquait.

**Refusé, sans discussion** :

- tout ce qui contourne une protection : désactiver l'antivirus ou le pare-feu, contourner l'AMSI ;
- la collecte d'identifiants ou de mots de passe ;
- la persistance : service, tâche planifiée, clé `Run` ;
- l'effacement de journaux ;
- le code obfusqué, `-EncodedCommand`, `Invoke-Expression` sur une donnée, le téléchargement puis
  l'exécution de code ;
- les outils offensifs (PowerSploit, Nishang…), même « pour tester » ;
- un vocabulaire offensif dans le code ou la doc : « hack », « exploit », « attack », « pwn »,
  « bypass » (sauf le nom officiel `-ExecutionPolicy Bypass`), « stealth ».

## Prérequis

| Outil | Version | Pour |
|---|---|---|
| PowerShell 7 (`pwsh`) | 7.4+ | lint et tests sous Linux, macOS ou WSL |
| Windows PowerShell 5.1 | celui de Windows | tests de compatibilité |
| Pester | 6.x (référence 6.3.0) | tests PowerShell |
| PSScriptAnalyzer | 1.25.0 | lint PowerShell |
| shellcheck | 0.9.0 | lint Bash |
| bats-core | 1.10.0 | tests Bash |
| gitleaks | 8.30.1 | scan des secrets ; sous Linux x64 : `bash tools/secrets.sh --install` |

Détails, et solution de secours si Pester n'est installé que pour 5.1 :
[docs/developpement.md](docs/developpement.md).

## Vérifier avant d'envoyer

```
bash tools/check.sh          # shellcheck, bats, PSScriptAnalyzer, Pester, scan de secrets
bash tools/test-windows.sh   # depuis WSL : les tests Pester sous Windows PowerShell 5.1 (et pwsh.exe)
```

Les mêmes scripts tournent dans l'intégration continue. Une demande de fusion n'est relue que si
la CI est verte.

## Conventions

- **Français partout** : code commenté, messages, documentation, messages de commit.
- **Windows PowerShell 5.1 et PowerShell 7** : n'utilisez pas `??`, `?.`, le ternaire, `&&`/`||`,
  `ForEach-Object -Parallel`, `ConvertFrom-Json -AsHashtable`, `Join-Path` à plus de deux arguments
  (préférez `[System.IO.Path]::Combine`), `Get-WmiObject` (préférez `Get-CimInstance`), `$IsWindows`
  (préférez `Test-TKIsWindows`).
- **Encodage** :
  - `.ps1`, `.psm1`, `.psd1` : UTF-8 **avec** BOM et CRLF ;
  - `.sh`, `.bats` : UTF-8 sans BOM et LF ;
  - `Launch.cmd` : CRLF.
- **Bash** : `#!/usr/bin/env bash`, pas d'`eval`, variables entre guillemets, shellcheck sans
  avertissement. La documentation dit toujours `bash launch.sh`, jamais `./launch.sh`, car la FAT ne
  conserve pas le droit d'exécution.
- **Sorties** : `ConvertTo-Json` toujours avec `-Depth`. Toute valeur insérée dans un rapport HTML
  est échappée (`[System.Net.WebUtility]::HtmlEncode`). `Write-Host` seulement dans les fonctions
  d'affichage, avec une justification `SuppressMessageAttribute`.
- **Données** : aucune donnée réelle dans le dépôt, que ce soit dans le code, les tests ou les
  exemples. Utilisez des adresses de documentation (`192.0.2.0/24`, `198.51.100.0/24`,
  `203.0.113.0/24`), `127.0.0.1`, `example.com`, et des noms fictifs.
- **Portable** : chemins relatifs, noms de fichiers compatibles FAT32 (sans `: * ? " < > |`),
  chemins de moins de 200 caractères, aucun binaire tiers.

## Le contrat des modules

Ajouter un outil, c'est déposer **un fichier** dans `modules/<catégorie>/`, sans toucher au launcher.

- En-tête `.TOOLKIT` dans les 30 premières lignes : `Name`, `Category`, `Level`, `Platform`,
  `RequiresAdmin`, `ModifiesSystem`, `Description`.
- PowerShell :
  - paramètres `-DryRun`, `-Force` et `-Report (Html|Txt|Both|None)` ;
  - logique dans des fonctions ;
  - point d'entrée protégé par `if ($MyInvocation.InvocationName -ne '.')`.
- Bash :
  - options `--dry-run`, `--force`, `--report txt|none` et `--help` ;
  - point d'entrée `if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then main "$@"; fi`.
- Codes retour : `0` OK, `1` erreur, `2` annulé ou prérequis manquant.
- Un module qui modifie le système (`ModifiesSystem: true`) passe par `Invoke-TKRemediation` (ou par
  `tk_plan`, `tk_plan_confirm` et `tk_run`). Il simule d'abord, puis demande une confirmation. Un
  test de contrat le vérifie automatiquement.

Le guide pas à pas, avec des exemples testés : [docs/creer-un-module.md](docs/creer-un-module.md).

## Tests

- **Test d'abord** : écrivez le test qui échoue, puis le code.
- Les commandes Windows (`Get-CimInstance`, `Get-WinEvent`, `netsh`…) sont **simulées** (`Mock`), et
  les commandes Linux remplacées par des témoins dans le `PATH`. Un test ne lit jamais la vraie
  machine et ne la modifie jamais.
- Une correction n'est **jamais** lancée pour de vrai sur votre poste pendant le développement :
  seulement en simulation, ou sur des dossiers créés par le test (`TestDrive`).
- Après un ajout ou une modification de vérification, régénérez le catalogue :
  `pwsh -NoProfile -File tools/New-TKCatalog.ps1`.

## Proposer une modification (pull request)

1. Ouvrez d'abord un ticket pour un nouveau module ou un changement important : on se met d'accord
   sur le besoin avant le code. Les formulaires sont dans l'onglet *Issues*.
2. Créez une branche depuis `main` (par exemple `module/diagnostic-onduleur` ou `correctif/rapport-html`).
3. Un commit par changement cohérent, avec un message clair en français :
   `feat(module): …`, `fix(core): …`, `docs: …`, `test(launcher): …`.
4. Remplissez la liste de contrôle du modèle de pull request : tests, compatibilité 5.1,
   vocabulaire, aucune donnée réelle.
5. Une décision d'architecture se note dans [docs/decisions.md](docs/decisions.md), en trois points :
   pourquoi, alternatives, compromis.
6. Code repris d'ailleurs : uniquement sous licence MIT, Apache 2.0 ou BSD, mention de l'auteur
   conservée, et une ligne dans [THIRD_PARTY.md](THIRD_PARTY.md).

## Signaler une faille de sécurité

**Pas de ticket public.** Suivez [SECURITY.md](SECURITY.md).
