# Journal des décisions techniques

Chaque entrée : Pourquoi / Alternatives / Compromis.

## DEC-010 — Pester 6

- **Pourquoi** : une seule version de Pester (6.3.0) partout, en local WSL, sous Windows et en CI ; l'import se fait toujours avec `-MinimumVersion 6.0` pour ne jamais charger le Pester 3.4 livré avec Windows.
- **Alternatives** : Pester 5 (plus répandu, mais deux versions majeures à maintenir à terme) ; Pester 3.4 intégré à Windows (obsolète, syntaxe différente, sans `New-PesterConfiguration`).
- **Compromis** : Pester 6 doit être installé en portée utilisateur sur chaque poste Windows de test ; `tools/test-windows.sh` le vérifie et s'arrête avec un message clair s'il manque.

## DEC-011 — Scripts tools/ partagés entre local et CI

- **Pourquoi** : une seule source de vérité ; chaque job CI appelle `tools/check.sh <étape>`, `tools/Invoke-Lint.ps1` ou `tools/Invoke-Tests.ps1`, donc un échec CI se rejoue à l'identique en local.
- **Alternatives** : logique de test écrite dans le YAML (dupliquée, impossible à lancer hors GitHub) ; actions toutes faites du Marketplace (dépendances tierces de plus, comportement opaque).
- **Compromis** : le YAML ne garde que l'installation des outils (versions épinglées) ; les scripts tools/ doivent rester compatibles Linux, Windows PowerShell 5.1 et PowerShell 7.

## DEC-012 — SessionId et repli TEMP

- **Pourquoi** : sur une clé USB verrouillée, TechKnife doit continuer à fonctionner ; il se replie dans `TEMP\TechKnife` (ou `${TMPDIR:-/tmp}/TechKnife`), le signale et l'indique dans `IsFallback`. Le SessionId `yyyyMMdd-HHmmss-xxxxxx` (6 hexadécimaux aléatoires) trie les sessions par date et ne contient que des caractères valides en FAT32.
- **Alternatives** : échouer net si la clé est en lecture seule (inutilisable en intervention) ; écrire dans le profil utilisateur (laisse des traces durables chez le client) ; GUID complet comme SessionId (illisible, ni tri ni date).
- **Compromis** : en repli, journaux et rapports restent sur la machine du client jusqu'au nettoyage de fin de session ; l'écriture est vérifiée par un fichier sonde créé puis supprimé aussitôt.

## DEC-013 — Journal d'intervention en JSON Lines

- **Pourquoi** : une ligne JSON par action (`logs/intervention-<SessionId>.jsonl`, UTF-8 sans BOM) se lit par une machine, s'ajoute sans relire le fichier, peut être collectée tel quel par un agent Wazuh, et sert de source unique au résumé client (`Export-TKIntervention`, Txt ou Html).
- **Alternatives** : un seul document JSON (à réécrire entièrement à chaque action, corrompu en cas de coupure) ; CSV (échappement fragile, pas de typage) ; journal d'événements Windows (écriture sur la machine du client, droits requis, pas de Linux).
- **Compromis** : le fichier brut n'est pas fait pour le client ; c'est le résumé exporté (consulté, modifié, simulé) qui lui est remis. Un fichier partiellement écrit perd au plus sa dernière ligne, ignorée à la lecture.

## DEC-014 — Repli Linux privé par utilisateur

- **Pourquoi** : sous Linux, `/tmp` est partagé ; un dossier de repli fixe (`/tmp/TechKnife`) pouvait être créé à l'avance par un autre utilisateur local et piégé par des liens symboliques, y compris pendant un lancement avec `sudo`. Le repli Bash est donc `${TMPDIR:-/tmp}/TechKnife-<uid>`, créé en 700, propriétaire vérifié, lien symbolique refusé.
- **Alternatives** : `mktemp -d` à chaque session (journaux dispersés, impossible de retrouver la session précédente) ; `$XDG_RUNTIME_DIR` (absent hors session graphique et sous `sudo`).
- **Compromis** : le chemin dépend de l'utilisateur (root et technicien n'ont pas le même repli). Sous Windows, TEMP est déjà propre à chaque utilisateur ; la branche Linux d'`Initialize-TKEnvironment` (PowerShell 7) garde `TechKnife` et sera alignée si le launcher PowerShell devient une cible Linux.

## DEC-015 — Moteur de vérifications commun : constat, explication, conseil

- **Pourquoi** : un technicien N1 veut savoir ce qui ne va pas, pourquoi, et quoi faire. Chaque module de diagnostic renvoie donc des vérifications au même format (`New-TKCheck` / `tk_check`) : statut (OK, Info, Attention, Critique, NonVerifie), constat, explication, conseils en étapes. `Invoke-TKChecks` isole chaque vérification : un plantage devient `NonVerifie` avec la raison, jamais une erreur rouge. Les seuils sont dans `config/seuils.psd1` et `config/seuils.conf` (mêmes noms, vérifiés par un test).
- **Alternatives** : garder les « sections » de rapport de la mission 02 (inventaire sans conseil) ; un format libre par module (rendu et bilan impossibles à unifier).
- **Compromis** : les modules sont plus verbeux (chaque explication est écrite à la main). Le moteur vit dans `core/TechKnife.Checks.ps1`, chargé par le module du socle. Les résultats d'un module sont aussi écrits dans `logs/resultats-<module>-<session>.json` (ou `.tsv` en Bash) pour que le launcher affiche le récapitulatif et assemble le bilan rapide.

## DEC-016 — Diagnostics : lecture enveloppée, évaluation pure

- **Pourquoi** : chaque module sépare les lectures du système (petites fonctions `Get-TK…`, `sh_lire_*`, `nd_lire_*`) des évaluations qui jugent les données et appellent `New-TKCheck` / `tk_check`. Les tests remplacent les lectures par des données factices et couvrent chaque statut sans dépendre des cmdlets Windows ni du réseau ; les évaluations partagées (durée depuis le démarrage, services, espace des volumes) vivent dans `core/TechKnife.Evaluations.ps1`.
- **Alternatives** : appeler les cmdlets directement dans les vérifications (tests fragiles, mocks partout) ; tests d'intégration seuls (impossibles en CI pour les cas Critique).
- **Compromis** : davantage de petites fonctions ; un test « bout en bout » lance aussi chaque module et le bilan rapide pour de vrai sous Windows pour vérifier que les lectures réelles s'enchaînent sans erreur interne.

## DEC-017 — Diagnostics sans droits administrateur, dégradés honnêtement

- **Pourquoi** : le technicien lance souvent TechKnife avec le compte du client. Tous les diagnostics sont donc `RequiresAdmin: false` : ce qui exige des droits (SMART, SMBv1, sessions SMB, DHCP, configuration SSH effective…) devient « Non vérifiée » avec la raison, ou passe par une source lisible sans droits (registre W32Time, propriété Shell BitLocker).
- **Alternatives** : marquer ces modules `[ADMIN]` (inutilisables dans la plupart des interventions) ; demander l'élévation (interdit par les règles du projet).
- **Compromis** : certaines lectures de repli sont moins documentées (valeurs Shell BitLocker : seules 1, 2 et 6 sont jugées). La colonne « Droits admin » du catalogue dit où une session administrateur donne un résultat plus complet.

## DEC-018 — Catalogue des vérifications généré

- **Pourquoi** : la liste des vérifications doit rester exacte sans relecture manuelle. `tools/New-TKCatalog.ps1` charge chaque module PowerShell par dot-sourcing (point d'entrée protégé, aucune lecture du système) et lit sa fonction `Get-TK*Checks` ; pour Bash, il lit les lignes `# .CHECK` de l'en-tête. Un test Pester échoue si le fichier est périmé ou si les `.CHECK` ne correspondent pas aux identifiants utilisés.
- **Alternatives** : catalogue écrit à la main (périmé au premier ajout) ; lancer les modules pour collecter les identifiants (lent, dépend de la machine).
- **Compromis** : les modules Bash dupliquent leurs identifiants dans l'en-tête (contrôlé par test) ; la clé `Admin = $true` des définitions PowerShell ne sert qu'au catalogue.

## DEC-019 — Diagnostic → correction → vérification

- **Pourquoi** : un constat n'est utile que s'il mène à une action contrôlée. Une vérification peut nommer son module de correction (`New-TKCheck -Remediation`, 7e argument de `tk_check`). Le launcher propose alors `C` : simulation, application confirmée, puis nouvelle exécution de la seule vérification concernée (`TK_ONLY_CHECK`). L'état avant et l'état après sont inscrits au journal d'intervention : le client voit ce que la correction a changé.
- **Alternatives** : corriger directement depuis le diagnostic (mélange lecture et modification) ; relancer tout le diagnostic après la correction (lent, résultat noyé dans la liste) ; une table de correspondance dans le launcher (à modifier à chaque nouveau module).
- **Compromis** : c'est le module de correction qui demande la confirmation, une seule fois, et le launcher ne lui transmet jamais `-Force` : les garde-fous (session à distance, étapes à confirmer à part) restent actifs. Le lien est déclaré deux fois (dans le constat et dans la définition lue par le catalogue) ; un test vérifie que les deux concordent.

## DEC-020 — Bilan rapide adapté aux serveurs

- **Pourquoi** : sur un Windows Server (`Win32_OperatingSystem.ProductType` différent de 1), le bilan doit inclure la santé du serveur. Le module le déclare lui-même dans son en-tête avec la ligne facultative `QuickScan: Server`.
- **Alternatives** : nommer le module dans le launcher (contraire à la règle « ajouter un outil sans toucher au launcher ») ; passer le module en N1 (il apparaîtrait dans le bilan de tous les postes).
- **Compromis** : certaines vérifications (espace disque, temps depuis le démarrage) apparaissent deux fois dans le bilan d'un serveur, avec leur module d'origine.

## DEC-021 — Un moteur commun et un contrat testé pour les corrections

- **Pourquoi** : onze modules qui modifient le système ne doivent pas réinventer onze fois les garde-fous. Chaque module décrit seulement un plan (`Get-TK<Nom>Plan` : étapes, impact, mesure, retour en arrière) et `Invoke-TKRemediation` applique toujours le même déroulé : prérequis, plan affiché, simulation ou confirmation, journal, avant / après. La suppression de fichiers passe par une seule fonction (`Remove-TKOldFile`), protégée par `Test-TKSafePath`. Un test de contrat s'applique tout seul à chaque module de `modules/correction/`, présent ou futur.
- **Alternatives** : `SupportsShouldProcess` et `-WhatIf` partout (messages en anglais, pas de journal, pas d'avant / après) ; laisser chaque module gérer son déroulé (contrat impossible à tester de façon générique).
- **Compromis** : en Bash, le même déroulé repose sur des fonctions plus simples (`tk_plan`, `tk_plan_confirm`, `tk_run`) et un contrat bats ; aucune suppression directe de fichier n'y est autorisée. Le plan est une table de hachage dont les clés sont une convention à connaître (documentée dans l'aide de `Invoke-TKRemediation`). Une seule confirmation vaut pour tout le plan ; les étapes plus lourdes (corbeille, réparation par DISM) ont leur propre question, que `-Force` n'accepte jamais à lui seul.

## DEC-022 — Réussite partielle et revérification d'une correction lancée seule

- **Pourquoi** : une commande native peut ne réussir qu'en partie. Par exemple, `netsh int ip reset` renvoie 1 quand une clé protégée lui est refusée, alors que le reste est fait. L'afficher comme « réussi » cache une information au client ; l'afficher comme « échec » fait croire que rien n'a changé. Une action peut donc renvoyer le statut `Partiel` avec ce qui n'a pas été fait (`Partiel` dans l'objet renvoyé en PowerShell, `TK_RUN_PARTIEL` en Bash). Le journal d'intervention et le résumé client écrivent « Réussite partielle - non fait : … ». Une correction lancée seule, hors touche `C`, propose aussi de refaire les vérifications qu'elle traite. Le launcher les trouve dans `core/liens-corrections.tsv`, généré avec le catalogue à partir des champs `Remediation`.
- **Alternatives** : compter la réussite partielle comme un échec, ce qui arrêterait la suite de la correction sans raison. Pour la revérification : charger le code des diagnostics dans le launcher (plus lent, et du code exécuté pour une simple lecture), ou une table écrite à la main dans le launcher (à modifier à chaque module, contraire à la règle 4).
- **Compromis** : la réussite partielle compte comme une réussite pour la suite du plan et le code retour (0) : c'est la revérification qui dit si le problème est réglé. Le fichier de liens est un fichier généré de plus, contrôlé par le même test que le catalogue.

## DEC-023 — Paquet USB : liste blanche et octets copiés tels quels

- **Pourquoi** : le zip est ce que les techniciens copient sur leur clé. Il ne doit contenir que ce qui sert sur le terrain : launchers, `core/`, `modules/`, `config/`, `templates/`, documentation utilisateur et exemples. `tools/New-TKPackage.ps1` part des fichiers versionnés (`git ls-files`, ou le disque hors dépôt) et applique une **liste blanche**. Il recopie les octets sans conversion, pour garder le BOM et les fins de ligne dont Windows PowerShell 5.1 a besoin. Il contrôle les noms FAT32, la casse, les chemins de moins de 200 caractères, la taille sous 50 Mo, et refuse les liens symboliques. La version vient du seul fichier `VERSION`, lu par les deux socles.
- **Alternatives** : `Compress-Archive` (séparateur `\` dans les noms sous 5.1, illisible ailleurs) ; une liste d'exclusions (un nouveau dossier d'outillage partirait dans le paquet par défaut) ; `zip` en Bash (absent sous Windows et des postes WSL testés).
- **Compromis** : un outil PowerShell de plus (pwsh est déjà requis pour la CI). Le README du paquet garde des liens vers la documentation des contributeurs, qui n'est pas dans le zip : ils pointent vers le dépôt.

## DEC-024 — Publication en brouillon et scan des secrets par le binaire gitleaks

- **Pourquoi** : publier doit rester un geste humain. Le workflow `release.yml` refait toute la CI (appel de `ci.yml`), construit le paquet, l'atteste (`actions/attest-build-provenance`) et crée un **brouillon** que la personne qui publie relit avant de le rendre public. Seul le job de publication a des droits d'écriture. Le scan des secrets utilise le **binaire** officiel de gitleaks (MIT), épinglé par version et somme SHA-256 dans `tools/secrets.sh`, sur tout l'historique. Le même script tourne en local (`tools/check.sh secrets`) et en CI.
- **Alternatives** : l'action `gitleaks/gitleaks-action` (licence payante pour les organisations, code qui change sous le même tag) ; une publication directe (rien à relire, erreur visible tout de suite) ; un téléchargement automatique dans `check.sh` (une exécution réseau implicite sur le poste du contributeur).
- **Compromis** : l'installation locale est une commande explicite (`bash tools/secrets.sh --install`), limitée à Linux x64. Ailleurs, on installe gitleaks 8.30.1 soi-même, et le script vérifie la version.
