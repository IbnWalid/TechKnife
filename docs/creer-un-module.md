# Créer un module

Ce guide s'adresse aux contributeurs et contributrices. Il propose deux tutoriels pas à pas :

1. [Un diagnostic en 15 minutes](#tutoriel-1--un-diagnostic-en-15-minutes) : un module qui lit et explique, sans rien modifier.
2. [Une correction](#tutoriel-2--une-correction) : un module qui modifie le système, avec simulation, confirmation et journal.

Les exemples ne sont pas inventés pour l'occasion. Ce sont des **extraits des vrais fichiers**
[`docs/tutoriel/Get-TKTutorialDiagnostic.ps1`](tutoriel/Get-TKTutorialDiagnostic.ps1) et
[`docs/tutoriel/Clear-TKTutorialFolder.ps1`](tutoriel/Clear-TKTutorialFolder.ps1). Ces fichiers
sont testés par [`tests/pester/Tutoriel.Tests.ps1`](../tests/pester/Tutoriel.Tests.ps1), et les
extraits du guide sont recopiés automatiquement par `tools/Sync-TKDocExtract.ps1`. Un test échoue
si un extrait du guide ne correspond plus au fichier.

## Avant de commencer

- Lisez [CONTRIBUTING.md](../CONTRIBUTING.md) : français, compatibilité Windows PowerShell 5.1,
  encodage, vocabulaire défensif.
- Installez les outils de vérification : [docs/developpement.md](developpement.md).
- Retenez la règle d'or : **ajouter un outil, c'est déposer un fichier dans `modules/<catégorie>/`**.
  Le launcher le découvre tout seul grâce à son en-tête, sans aucune modification.
- Un module plante sans faire tomber le launcher, car il tourne dans son propre processus. Ce n'est
  pas une raison pour planter : une lecture impossible donne « Non vérifiée », avec sa raison.

Pour essayer les exemples, copiez-les dans `modules/diagnostic/` et `modules/correction/` d'une
**copie** de TechKnife. Ce sont des exemples : ils ne font pas partie de l'outil livré.

---

## Tutoriel 1 : un diagnostic en 15 minutes

Objectif : un diagnostic inoffensif, avec deux vérifications.
- **Version de PowerShell** : 5.1 au minimum.
- **Dossier d'exemple** : nombre de fichiers du dossier `TechKnife-tutoriel` du dossier temporaire.
  Au-delà de 20 fichiers, le point est « à surveiller ».

### Étape 1 : l'en-tête `.TOOLKIT` (2 minutes)

Partez du modèle `templates/Module-Template.ps1` et enregistrez-le sous
`modules/diagnostic/Get-TK<Nom>Diagnostic.ps1`. Le fichier doit être en **UTF-8 avec BOM**, avec
des fins de ligne **CRLF**. Sinon, les accents s'affichent mal sous Windows PowerShell 5.1.

L'en-tête tient en lignes `#`, dans les 30 premières lignes du fichier :

<!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 entete -->
```powershell
# .TOOLKIT
# Name: Tutoriel : exemple de diagnostic
# Category: Diagnostic
# Level: N1
# Platform: All
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Exemple du guide « Créer un module » : version de PowerShell et dossier d'exemple.
# .ENDTOOLKIT
```

| Champ | Valeurs | Rôle |
|---|---|---|
| `Name` | texte | Nom affiché dans le menu |
| `Category` | `Diagnostic`, `Inventaire`, `Correction`… | Groupe du menu ; les corrections sont listées à la fin |
| `Level` | `N1` ou `N2` | Niveau de technicien visé |
| `Platform` | `Windows`, `Linux` ou `All` | Le launcher ne montre que les modules de la plateforme |
| `RequiresAdmin` | `true` / `false` | `[ADMIN]` dans le menu ; refus sans droits, sauf en simulation |
| `ModifiesSystem` | `true` / `false` | `[MODIFIE]` dans le menu ; impose le contrat des corrections |
| `Description` | texte | Une phrase, dans l'aide et la liste |

Après l'en-tête viennent l'aide (`.SYNOPSIS`, `.DESCRIPTION`, `.EXAMPLE`) et les paramètres
standard `-DryRun`, `-Force` et `-Report`. En lecture seule, `-DryRun` et `-Force` sont sans effet,
mais ils restent présents : le launcher les transmet à tous les modules.

### Étape 2 : les lectures (3 minutes)

Séparez ce qui **lit** le système de ce qui **juge** (décision DEC-016). Chaque lecture est une
petite fonction, facile à remplacer par un `Mock` dans les tests :

<!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 lectures -->
```powershell
# --- Lectures : petites fonctions qui lisent le système, remplacées par des Mock dans les tests.

function Get-TKTutoFolder {
    <# .SYNOPSIS Chemin du dossier d'exemple, dans le dossier temporaire de l'utilisateur. #>
    [CmdletBinding()]
    [OutputType([string])]
    param()
    return [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'TechKnife-tutoriel')
}

function Get-TKTutoFileCount {
    <# .SYNOPSIS Nombre de fichiers du dossier ; -1 s'il n'existe pas. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Path
    )
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return -1
    }
    return @(Get-ChildItem -LiteralPath $Path -File -Force -ErrorAction Stop).Count
}
```

### Étape 3 : les évaluations (4 minutes)

Une évaluation reçoit des valeurs et renvoie une vérification avec `New-TKCheck`. Elle ne lit rien
elle-même, ce qui permet de la tester avec n'importe quelle valeur :

<!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 evaluation -->
```powershell
# --- Évaluations : reçoivent les valeurs lues et renvoient une vérification (New-TKCheck).

function Get-TKTutoPowerShellCheck {
    <# .SYNOPSIS Version de PowerShell : 5.1 au minimum. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [version] $Version
    )
    if ($Version -ge [version] '5.1') {
        return New-TKCheck -Id 'tutoriel-powershell' -Category 'Exemple' -Name 'Version de PowerShell' -Status OK `
            -Finding "PowerShell $Version."
    }
    return New-TKCheck -Id 'tutoriel-powershell' -Category 'Exemple' -Name 'Version de PowerShell' -Status Critique `
        -Finding "PowerShell $Version : trop ancien pour TechKnife." `
        -Explanation 'TechKnife a besoin de Windows PowerShell 5.1 ou de PowerShell 7.' `
        -Advice @('Installer Windows Management Framework 5.1 (Windows 7, Server 2012 R2)', 'Ou installer PowerShell 7')
}

function Get-TKTutoFolderCheck {
    <# .SYNOPSIS Dossier d'exemple : à surveiller au-delà de 20 fichiers, avec la correction d'exemple. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [int] $Count
    )
    if ($Count -lt 0) {
        return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status OK `
            -Finding 'Dossier d''exemple absent : rien à ranger.'
    }
    if ($Count -le 20) {
        return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status OK `
            -Finding "$Count fichier(s) dans le dossier d'exemple."
    }
    return New-TKCheck -Id 'tutoriel-dossier' -Category 'Exemple' -Name 'Dossier d''exemple' -Status Attention `
        -Finding "$Count fichiers dans le dossier d'exemple (plus de 20)." `
        -Explanation 'Exemple de constat « à surveiller » : le dossier grossit sans que personne le vide.' `
        -Advice @('Lancer la correction d''exemple « Vider le dossier d''exemple » (touche C)') `
        -Remediation 'Clear-TKTutorialFolder'
}
```

Paramètres de `New-TKCheck` :

| Paramètre | Obligatoire | Contenu |
|---|---|---|
| `-Id` | oui | Identifiant unique, en minuscules avec tirets, préfixé par le module (`tutoriel-dossier`) |
| `-Category`, `-Name` | oui | Regroupement et nom lisible |
| `-Status` | oui | `OK`, `Info`, `Attention` (à surveiller), `Critique` ou `NonVerifie` |
| `-Finding` | oui | Le constat : ce qui a été vu, avec les chiffres |
| `-Explanation` | non | Pourquoi c'est important, en français clair, sans jargon |
| `-Advice` | non | Conseils numérotés, dans l'ordre où les suivre ; « Escalader en N2 » si besoin |
| `-Remediation` | non | Identifiant du module de correction proposé par la touche `C` (tutoriel 2) |

### Étape 4 : les définitions (2 minutes)

La fonction `Get-TK<Nom>Checks` liste les vérifications. Elle ne lit rien au moment où elle est
appelée : seuls ses blocs `Script` lisent le système. C'est elle que le catalogue lit pour
documenter le module.

<!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 definitions -->
```powershell
function Get-TKTutorialChecks {
    <# .SYNOPSIS Définitions des vérifications du module (lues aussi par le catalogue). #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSingularNouns', '',
        Justification = 'Renvoie la liste des vérifications du module.')]
    [CmdletBinding()]
    param()
    @(
        @{ Id = 'tutoriel-powershell'; Category = 'Exemple'; Name = 'Version de PowerShell'; Script = {
                Get-TKTutoPowerShellCheck -Version $PSVersionTable.PSVersion }
        },
        @{ Id = 'tutoriel-dossier'; Category = 'Exemple'; Name = 'Dossier d''exemple'; Remediation = 'Clear-TKTutorialFolder'; Script = {
                Get-TKTutoFolderCheck -Count (Get-TKTutoFileCount -Path (Get-TKTutoFolder)) }
        }
    )
}
```

`Invoke-TKDiagnostic` (étape suivante) exécute chaque bloc dans un `try/catch`. Une exception donne
« Non vérifiée » avec sa raison, au lieu de planter.

### Étape 5 : le point d'entrée (1 minute)

<!-- extrait : docs/tutoriel/Get-TKTutorialDiagnostic.ps1 entree -->
```powershell
function Invoke-TKTutorialDiagnostic {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Report = 'Html'
    )
    return (Invoke-TKDiagnostic -Title 'Tutoriel : exemple de diagnostic' -ModuleId 'Get-TKTutorialDiagnostic' `
            -Root $script:TKRacineOutil -Report $Report -Checks (Get-TKTutorialChecks))
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTutorialDiagnostic -Report $Report)
}
```

La garde `if ($MyInvocation.InvocationName -ne '.')` empêche le module de s'exécuter quand un test
le charge par *dot-sourcing* (`. .\Get-TK<Nom>Diagnostic.ps1`). Les tests peuvent ainsi appeler ses
fonctions une à une. Codes retour : `0` OK, `1` erreur, `2` annulé ou prérequis manquant.

### Étape 6 : les tests (3 minutes)

Les tests vont dans `tests/pester/Module.<Nom>.Tests.ps1`. Ils chargent le module, puis testent les
évaluations avec des valeurs choisies. Les lectures sont simulées : un test ne lit jamais la vraie
machine.

<!-- extrait : tests/pester/Tutoriel.Tests.ps1 tests-entete -->
```powershell
BeforeAll {
    $script:Racine = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $script:Tutoriel = Join-Path (Join-Path $script:Racine 'docs') 'tutoriel'
    # Une seule copie du core en mémoire, sinon Mock -ModuleName TechKnife.Core échoue.
    Get-Module -Name TechKnife.Core | Remove-Module -Force
    . (Join-Path $script:Tutoriel 'Get-TKTutorialDiagnostic.ps1')
    $script:RacineOrigine = $env:TK_ROOT
}
```

<!-- extrait : tests/pester/Tutoriel.Tests.ps1 tests-evaluation -->
```powershell
Describe 'Tutoriel : évaluations du diagnostic' {
    It 'PowerShell <Version> : <Statut>' -ForEach @(
        @{ Version = '5.1'; Statut = 'OK' },
        @{ Version = '7.4.6'; Statut = 'OK' },
        @{ Version = '4.0'; Statut = 'Critique' }
    ) {
        (Get-TKTutoPowerShellCheck -Version $Version).Status | Should -Be $Statut
    }

    It 'dossier d''exemple : absent ou 20 fichiers OK ; 21 fichiers « à surveiller » avec sa correction' {
        (Get-TKTutoFolderCheck -Count -1).Status | Should -Be 'OK'
        (Get-TKTutoFolderCheck -Count 20).Status | Should -Be 'OK'
        $c = Get-TKTutoFolderCheck -Count 21
        $c.Status | Should -Be 'Attention'
        $c.Remediation | Should -Be 'Clear-TKTutorialFolder'
        $c.Advice.Count | Should -BeGreaterThan 0
    }

    It 'la lecture est simulée dans les tests : aucun accès au vrai dossier' {
        Mock Get-TKTutoFileCount { 42 }
        $resultats = @(Invoke-TKChecks -Checks (Get-TKTutorialChecks) -NoProgress)
        @($resultats | Where-Object { $_.Id -eq 'tutoriel-dossier' })[0].Status | Should -Be 'Attention'
    }
}
```

Lancez-les, puis le lint :

```
pwsh -NoProfile -File tools/Invoke-Tests.ps1 -Path tests/pester/Module.<Nom>.Tests.ps1
pwsh -NoProfile -File tools/Invoke-Lint.ps1
bash tools/test-windows.sh     # depuis WSL : la même chose sous Windows PowerShell 5.1
```

### Étape 7 : le lancer pour de vrai

```
.\Launch.ps1 -List                              # le module apparaît, sans modifier le launcher
.\Launch.ps1 -Module Get-TK<Nom>Diagnostic      # récapitulatif, rapport HTML dans reports/
```

### Étape 8 : le catalogue

```
pwsh -NoProfile -File tools/New-TKCatalog.ps1
```

La commande met à jour [`docs/catalogue-des-verifications.md`](catalogue-des-verifications.md) et
`core/liens-corrections.tsv`. Un test échoue si vous oubliez cette étape.

### Et en Bash ?

Le principe est le même, avec `templates/module-template.sh` comme point de départ :

- options `--dry-run`, `--force`, `--report txt|none` et `--help` ;
- point d'entrée `if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then main "$@"; fi` ;
- une vérification est enregistrée par `tk_check <id> <statut> <constat> <explication> <conseils> [catégorie] [correction]`,
  avec les conseils séparés par `|` ;
- chaque vérification est aussi déclarée dans l'en-tête, pour le catalogue :
  `# .CHECK <id> | <catégorie> | <ce qui est vérifié> | <droits> | <correction>`. Un test vérifie
  que ces lignes correspondent aux appels `tk_check` ;
- les tests sont en bats, et les commandes système sont remplacées par des témoins placés en tête
  du `PATH`. Voir `modules/linux/tk-server-health.sh` et `tests/bats/tk-server-health.bats`.

---

## Tutoriel 2 : une correction

Objectif : vider le dossier d'exemple signalé par le tutoriel 1, **et rien d'autre**.

Un module qui modifie le système (`ModifiesSystem: true`) suit un contrat strict, vérifié
automatiquement (décision DEC-021) :

| Règle | Pourquoi |
|---|---|
| Le module décrit un **plan** (`Get-TK<Nom>Plan`) et le confie à `Invoke-TKRemediation` | Même déroulé partout : prérequis, plan affiché, simulation ou confirmation, journal, avant / après |
| Chaque étape annonce son **impact** et le plan son **retour en arrière** | Le technicien sait ce qu'il accepte |
| `-DryRun` ne modifie **rien** | La simulation doit pouvoir être lancée devant le client sans risque |
| Aucune suppression directe : pas de `Remove-Item`, seulement `Remove-TKOldFile` | Les chemins dangereux sont refusés (voir plus bas) |
| Interdits : `Invoke-Expression`, `Start-Process`, commandes construites à l'exécution, redémarrage, déconnexion, effacement de journaux, tâche planifiée | Image défensive et transparence |
| Aide complète, paramètres `-DryRun`, `-Force`, `-Report`, point d'entrée protégé | Contrat commun des modules |

### Étape 1 : l'en-tête

<!-- extrait : docs/tutoriel/Clear-TKTutorialFolder.ps1 entete -->
```powershell
# .TOOLKIT
# Name: Tutoriel : vider le dossier d'exemple
# Category: Correction
# Level: N1
# Platform: All
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Exemple du guide « Créer un module » : supprime les fichiers du dossier TechKnife-tutoriel.
# .ENDTOOLKIT
```

### Étape 2 : le plan

<!-- extrait : docs/tutoriel/Clear-TKTutorialFolder.ps1 plan -->
```powershell
function Get-TKTutorialFolderPlan {
    <# .SYNOPSIS Plan de la correction : prérequis, une étape, mesure, retour en arrière. #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory = $true)]
        [string] $Folder
    )
    return @{
        Title        = 'Vider le dossier d''exemple'
        RequireAdmin = $false
        # Prérequis : un texte explique pourquoi la correction ne peut pas s'appliquer (code 2).
        Prerequisite = {
            if ([System.IO.Path]::GetFileName($Folder.TrimEnd('\', '/')) -ne 'TechKnife-tutoriel') {
                'ce module ne vide que le dossier « TechKnife-tutoriel ».'
            }
            elseif (-not (Test-Path -LiteralPath $Folder -PathType Container)) {
                'le dossier d''exemple n''existe pas : rien à vider.'
            }
        }.GetNewClosure()
        Steps        = @(
            @{
                Description = 'Supprimer les fichiers du dossier d''exemple'
                Cible       = $Folder
                Impact      = 'Les fichiers du dossier d''exemple sont supprimés définitivement. Le dossier est conservé.'
                Arguments   = @($Folder)
                # Remove-TKOldFile : seule fonction de suppression autorisée (chemins sûrs, DEC-021).
                Script      = {
                    param($Dossier)
                    Remove-TKOldFile -Path $Dossier -AllowedRoot $Dossier -Days 0 -Confirm:$false
                }
            })
        Measure      = { [ordered]@{ 'Fichiers' = [string] (Get-TKTutoFolderCount -Path $Folder) } }.GetNewClosure()
        Compare      = { param($Avant, $Apres) "$($Avant['Fichiers']) fichier(s) avant, $($Apres['Fichiers']) après." }
        Rollback     = 'impossible : les fichiers supprimés ne sont pas récupérables (ce sont des fichiers d''exemple).'
    }
}
```

Clés du plan :

| Clé | Contenu |
|---|---|
| `Title` | Titre affiché, dans le journal et le rapport |
| `RequireAdmin` | `$true` : code 2 sans droits administrateur (la simulation reste possible) |
| `Prerequisite` | Bloc qui renvoie un texte si la correction ne peut pas s'appliquer (code 2, rien n'est fait) |
| `Steps` | Étapes : `Description`, `Cible`, `Impact`, `Script`, `Arguments` ; au besoin `Skip`, `OnError = 'Continue'`, `Always`, `SeparateConfirm` avec `Id` |
| `Measure`, `Compare` | Mesure avant et après, et phrase de bilan (« 25 fichier(s) avant, 0 après. ») |
| `Rollback` | Comment revenir en arrière, ou pourquoi c'est impossible |
| `RemoteRisk`, `NextStep` | Refus en session à distance sans `-Force` ; ce qu'il reste à faire (un redémarrage, par exemple) |

Une étape peut ne réussir qu'**en partie**. Son script renvoie alors un objet avec `Resume` (ce qui
a été fait) et `Partiel` (ce qui ne l'a pas été). Le journal écrit « Réussite partielle - non fait : … »
et la revérification reste proposée (DEC-022).

### Les chemins sûrs

`Remove-TKOldFile -Path <dossier> -AllowedRoot <racine autorisée> -Days <ancienneté>` est la seule
façon autorisée de supprimer des fichiers. Elle s'appuie sur `Test-TKSafePath`, qui refuse :

- un chemin vide ou relatif, ou une racine de disque ;
- tout chemin en dehors de la racine autorisée ;
- un lien symbolique ou une jonction, sur le chemin ou à l'intérieur.

Les fichiers verrouillés sont laissés en place et comptés, sans message d'erreur. Le module
d'exemple ajoute une garde à lui : il refuse tout dossier qui ne s'appelle pas `TechKnife-tutoriel`.

### Étape 3 : le point d'entrée

<!-- extrait : docs/tutoriel/Clear-TKTutorialFolder.ps1 entree -->
```powershell
function Invoke-TKTutorialFolder {
    <# .SYNOPSIS Point d'entrée du module. Code retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant. #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [string] $Folder = '',

        [switch] $DryRun,

        [switch] $Force,

        [string] $Report = 'Html'
    )
    if (-not $Folder) {
        $Folder = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'TechKnife-tutoriel')
    }
    return (Invoke-TKRemediation -Plan (Get-TKTutorialFolderPlan -Folder $Folder) -Root $script:TKRacineOutil `
            -DryRun:$DryRun -Force:$Force -Report $Report)
}

if ($MyInvocation.InvocationName -ne '.') {
    exit (Invoke-TKTutorialFolder -Folder $Folder -DryRun:$DryRun -Force:$Force -Report $Report)
}
```

### Étape 4 : le lien `-Remediation`

Le tutoriel 1 déclare déjà la correction à deux endroits (étapes 3 et 4) :

- dans le constat, `New-TKCheck ... -Remediation 'Clear-TKTutorialFolder'` : c'est ce qui affiche
  la touche `C` dans le récapitulatif ;
- dans la définition, `Remediation = 'Clear-TKTutorialFolder'` : c'est ce que lit le catalogue.

Relancez `tools/New-TKCatalog.ps1`. La colonne « Correction disponible » du catalogue est remplie,
et `core/liens-corrections.tsv` reçoit le lien. Grâce à ce fichier, une correction lancée seule,
hors touche `C`, propose aussi de revérifier les points qu'elle traite.

Le parcours complet, côté technicien : diagnostic, puis `C`, puis simulation, puis application
confirmée, puis revérification du seul point concerné, avec l'état avant et après au journal. Voir
« Corriger un problème » dans le [guide utilisateur](guide-utilisateur.md#corriger-un-problème).

### Étape 5 : le test de contrat

Tout module de `modules/correction/` est contrôlé automatiquement par
`tests/pester/Contrat.Corrections.Tests.ps1`, sans rien ajouter. Ce test lit le code (commandes
interdites, fonctions attendues, aide, paramètres), puis vérifie que :

- la simulation n'exécute rien ;
- un refus donne le code 2 ;
- une correction appliquée inscrit chaque étape au journal.

Ajoutez vos propres tests, sur des dossiers créés par le test lui-même dans `TestDrive` :

<!-- extrait : tests/pester/Tutoriel.Tests.ps1 tests-correction -->
```powershell
Describe 'Tutoriel : la correction' {
    BeforeAll {
        . (Join-Path (Join-Path $PSScriptRoot 'Helpers') 'Contrat.ps1')
        $script:Correction = Join-Path $script:Tutoriel 'Clear-TKTutorialFolder.ps1'
        . $script:Correction
    }

    BeforeEach {
        # Dossier créé par le test lui-même, dans TestDrive : jamais le vrai dossier temporaire.
        $script:Parent = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Dossier = Join-Path $script:Parent 'TechKnife-tutoriel'
        $null = New-Item -ItemType Directory -Path $script:Dossier -Force
        1..25 | ForEach-Object { Set-Content -LiteralPath (Join-Path $script:Dossier "f$_.txt") -Value 'x' }
        $script:Voisin = Join-Path $script:Parent 'a-garder.txt'
        Set-Content -LiteralPath $script:Voisin -Value 'ne pas supprimer'
        $env:TK_ROOT = Join-Path $script:Parent 'racine'
        Mock -ModuleName TechKnife.Core Write-TKConsole { }
        Mock -ModuleName TechKnife.Core Write-TKCheckText { }
    }

    It 'respecte le contrat des corrections (lecture du code)' {
        (Get-TKContratAnomalie -Path $script:Correction) -join "`n" | Should -BeNullOrEmpty
    }

    It 'simulation : rien n''est supprimé' {
        Invoke-TKTutorialFolder -Folder $script:Dossier -DryRun -Report None | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Dossier -File).Count | Should -Be 25
    }

    It 'appliquée : le dossier est vidé, rien n''est touché à côté' {
        Invoke-TKTutorialFolder -Folder $script:Dossier -Force -Report None | Should -Be 0
        @(Get-ChildItem -LiteralPath $script:Dossier -File).Count | Should -Be 0
        Test-Path -LiteralPath $script:Dossier | Should -BeTrue
        Test-Path -LiteralPath $script:Voisin | Should -BeTrue
    }

    It 'un autre dossier que « TechKnife-tutoriel » est refusé (code 2)' {
        Invoke-TKTutorialFolder -Folder $script:Parent -Force -Report None | Should -Be 2
        Test-Path -LiteralPath $script:Voisin | Should -BeTrue
    }
}
```

**Jamais** de test qui modifie la vraie machine : ni nettoyage réel, ni service arrêté, ni réseau
réinitialisé. Les commandes Windows sont simulées par `Mock`.

### Et en Bash ?

- `tk_require_root` : code 2 sans root, simple avertissement en simulation ;
- `tk_plan "<titre>" "<retour en arrière>" "<étape>|<impact>"…` : affiche le plan ;
- `tk_plan_confirm "<titre>"` : une seule confirmation (refus : code 2) ;
- `tk_run "<description>" <commande> <arguments>` : simulation ou exécution, journalisée, sans `eval` ;
  une fonction lancée par `tk_run` signale une réussite partielle en remplissant `TK_RUN_PARTIEL` ;
- le contrat bats `tests/bats/contrat-corrections.bats` s'applique à tout module Bash
  `ModifiesSystem: true`. Exemples : `modules/linux/tk-cleanup.sh` et `modules/linux/tk-restart-service.sh`.

---

## Avant d'ouvrir une demande de fusion (PR)

- [ ] `bash tools/check.sh` est vert, et `bash tools/test-windows.sh` aussi si vous êtes sous WSL.
- [ ] Le catalogue est régénéré (`tools/New-TKCatalog.ps1`).
- [ ] Le vocabulaire est celui de la maintenance : diagnostic, vérification, correction, rapport.
- [ ] Aucune donnée réelle : adresses de documentation seulement (`192.0.2.0/24`, `198.51.100.0/24`,
      `203.0.113.0/24`), `example.com`, pas de nom de client ni de machine réelle.
- [ ] Une entrée dans [decisions.md](decisions.md) si vous avez fait un choix d'architecture.
