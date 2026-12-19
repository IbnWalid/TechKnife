# Développer TechKnife

Ce document s'adresse aux personnes qui modifient le code de TechKnife. Pour utiliser l'outil,
lisez plutôt le [guide utilisateur](guide-utilisateur.md). Pour ajouter un module, suivez
[Créer un module](creer-un-module.md).

## Prérequis

| Outil | Version de référence | Utilisé pour |
|---|---|---|
| PowerShell 7 (`pwsh`) | 7.4 ou plus récent | lint et tests Pester sous Linux ou WSL |
| Windows PowerShell 5.1 | celui de Windows | tests de compatibilité (`tools/test-windows.sh`) |
| Pester | 6.3.0 (`-MinimumVersion 6.0`) | tests PowerShell |
| PSScriptAnalyzer | 1.25.0 | lint PowerShell |
| shellcheck | 0.9.0 | lint Bash |
| bats-core | 1.10.0 | tests Bash |
| gitleaks | 8.30.1 | scan des secrets (`bash tools/secrets.sh --install` sous Linux x64 : téléchargement de la version épinglée, somme SHA-256 vérifiée) |

TechKnife lui-même n'a besoin d'aucun de ces outils pour fonctionner : ils ne servent qu'à le vérifier.

## Les commandes de vérification

Les mêmes commandes tournent en local et dans l'intégration continue :

```
bash tools/check.sh                          # tout : shellcheck, bats, lint, Pester (PowerShell 7), secrets
bash tools/check.sh shellcheck bats          # seulement certaines étapes
pwsh -NoProfile -File tools/Invoke-Lint.ps1  # PSScriptAnalyzer seul
pwsh -NoProfile -File tools/Invoke-Tests.ps1 # Pester seul (PowerShell 7)
bash tools/test-windows.sh                   # depuis WSL : Pester sous Windows PowerShell 5.1, puis pwsh.exe
```

`tools/check.sh` lance toutes les étapes demandées, même si l'une échoue, puis affiche un résumé.
Il renvoie 0 si tout est vert, 1 si une étape échoue, 2 si un prérequis manque.

Pour un seul fichier de tests :

```
pwsh -NoProfile -File tools/Invoke-Tests.ps1 -Path tests/pester/Core.Checks.Tests.ps1
bats tests/bats/core.bats
```

## Tester sous Windows depuis WSL

`tools/test-windows.sh` copie le dépôt (sans `.git`) dans un dossier temporaire de Windows, puis
lance `tools/Invoke-Tests.ps1` avec `powershell.exe` (5.1), et avec `pwsh.exe` s'il est installé. La
copie est ensuite supprimée. Le script ne supprime que des dossiers situés sous le TEMP de Windows
et dont le nom contient « techknife ».

Il renvoie 1 si un moteur échoue, et 2 si un prérequis manque (WSL, `powershell.exe`).

### Pester pour pwsh.exe : la solution de secours `-PesterPath`

Windows PowerShell 5.1 et PowerShell 7 ne lisent pas les modules au même endroit :

- 5.1 cherche dans `Documents\WindowsPowerShell\Modules` ;
- PowerShell 7 cherche dans `Documents\PowerShell\Modules`.

Si Pester 6 n'est installé que pour 5.1, `pwsh.exe` ne le voit pas. La solution normale est
d'installer Pester 6 aussi pour PowerShell 7, depuis une console `pwsh` :

```
Install-Module -Name Pester -MinimumVersion 6.0 -Scope CurrentUser
```

En attendant, `tools/test-windows.sh` applique une **solution de secours**. Quand `pwsh.exe` ne
trouve pas Pester 6, le script cherche celui de 5.1 et le passe à `tools/Invoke-Tests.ps1` par le
paramètre `-PesterPath`. Il affiche alors :

```
pwsh.exe : Pester 6 pris dans C:\Users\<vous>\Documents\WindowsPowerShell\Modules\Pester\6.3.0
```

Rien n'est installé ni copié : le module est seulement chargé depuis ce dossier, en lecture.
Si aucun Pester 6 n'est trouvé, `pwsh.exe` est ignoré avec un message, et seul 5.1 est testé.

Le même paramètre s'utilise à la main, pour n'importe quel moteur :

```
pwsh -NoProfile -File tools/Invoke-Tests.ps1 -PesterPath 'C:\chemin\vers\Pester\6.3.0'
```

`Invoke-Tests.ps1` place ce chemin dans la variable `TK_PESTER_PATH`. Ainsi, les tests qui lancent
un processus PowerShell enfant chargent le même Pester.

## Règles d'écriture

Les règles complètes sont dans [CONTRIBUTING.md](../CONTRIBUTING.md). Les plus importantes :

- **Compatibilité Windows PowerShell 5.1** : pas de `??`, `?.`, ternaire, `&&`/`||`,
  `ForEach-Object -Parallel`, `ConvertFrom-Json -AsHashtable`, ni de `Join-Path` à plus de deux
  arguments (utilisez `[System.IO.Path]::Combine`). `Get-CimInstance` plutôt que `Get-WmiObject`.
- **Encodage** :
  - `.ps1`, `.psm1`, `.psd1` : UTF-8 **avec** BOM et fins de ligne CRLF, sinon les accents cassent en 5.1 ;
  - `.sh`, `.bats` : UTF-8 sans BOM, fins de ligne LF, `#!/usr/bin/env bash`, jamais d'`eval` ;
  - `Launch.cmd` : CRLF.
- **Test d'abord** : un test qui échoue, puis le code, puis le lint. Les cmdlets Windows
  (`Get-CimInstance`, `Get-WinEvent`, `netsh`…) sont toujours simulées (`Mock`) dans les tests.
- **Corrections** : jamais lancées pour de vrai pendant le développement. Seulement en simulation
  (`-DryRun`, `--dry-run`), avec des mocks ou des dossiers créés par le test.

## Fichiers générés

| Fichier | Généré par | Contrôle |
|---|---|---|
| `docs/catalogue-des-verifications.md` | `tools/New-TKCatalog.ps1` | test « Catalogue à jour » |
| `core/liens-corrections.tsv` | `tools/New-TKCatalog.ps1` | même test |

Après avoir ajouté ou modifié une vérification, ou un lien `-Remediation` vers une correction,
relancez `pwsh -NoProfile -File tools/New-TKCatalog.ps1`.

## Décisions d'architecture

Chaque décision notable est expliquée dans [decisions.md](decisions.md) (pourquoi, alternatives,
compromis). Vue d'ensemble : [architecture.md](architecture.md).
