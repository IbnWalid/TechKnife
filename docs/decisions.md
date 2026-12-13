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
