# Journal des décisions techniques

Chaque entrée : Pourquoi / Alternatives / Compromis.

## DEC-010 — Pester 6

- **Pourquoi** : une seule version de Pester (6.3.0) partout, en local WSL, sous Windows et en CI ; l'import se fait toujours avec `-MinimumVersion 6.0` pour ne jamais charger le Pester 3.4 livré avec Windows.
- **Alternatives** : Pester 5 (plus répandu, mais deux versions majeures à maintenir à terme) ; Pester 3.4 intégré à Windows (obsolète, syntaxe différente, sans `New-PesterConfiguration`).
- **Compromis** : Pester 6 doit être installé en portée utilisateur sur chaque poste Windows de test ; `tools/test-windows.sh` le vérifie et s'arrête avec un message clair s'il manque.
