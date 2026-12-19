# Exemples de sortie console

Ce que voit le technicien dans la console, sous Windows, pour une session fictive : machine
`PC-DEMO-01`, domaine `exemple.local`, utilisateur `technicien`, clé USB en `E:`. Ces textes viennent
des vraies fonctions d'affichage de TechKnife (`Format-TKBanner`, `Format-TKMenu`,
`Format-TKQuickScanTable`, `Format-TKCheckLine`). Seules les données de la machine sont fictives.

Dans la console, les couleurs aident à lire : vert pour OK, jaune pour « à surveiller », rouge pour
« critique », gris pour les modules non disponibles sans droits administrateur.

Les rapports produits pendant cette session sont dans ce dossier :

- [rapport du bilan rapide (HTML)](rapport-bilan-rapide-20261201-093000-a1b2c3.html) et [en texte](rapport-bilan-rapide-20261201-093000-a1b2c3.txt) ;
- [résumé de l'intervention pour le client (HTML)](intervention-20261201-093000-a1b2c3.html) et [en texte](intervention-20261201-093000-a1b2c3.txt) ;
- [journal d'intervention brut (JSON Lines)](intervention-20261201-093000-a1b2c3.jsonl).

## 1. Démarrage : bannière et menu

Lancement par un double-clic sur `Launch.cmd`, en utilisateur standard :

```text
+-----------------------------------------------------------------+
|  TechKnife 0.1.0 - boîte à outils du technicien                 |
+-----------------------------------------------------------------+
|  Machine           : PC-DEMO-01                                 |
|  Système           : Microsoft Windows 11 Professionnel         |
|  Utilisateur       : technicien                                 |
|  Domaine           : exemple.local                              |
|  Droits admin      : non                                        |
|  Simulation        : inactive ([MODIFIE] demande confirmation)  |
|  Journaux          : E:\TechKnife\logs                          |
|  Session           : 20261201-093000-a1b2c3                     |
+-----------------------------------------------------------------+

    0. Bilan rapide : toutes les vérifications N1, en lecture seule

  Diagnostic
    1. [N1] Domaine, heure et session
    2. [N1] Événements critiques expliqués
    3. [N1] Impression
    4. [N1] Matériel et pilotes
    5. [N1] Mises à jour Windows
    6. [N1] Performance et démarrage lent
    7. [N1] Réseau approfondi
    8. [N2] Santé d'un serveur Windows
    9. [N1] Sécurité du poste
   10. [N1] Stockage et santé des disques

  Inventaire
   11. [N1] Fiche système

  Correction
   12. [N1] Débloquer l'impression [ADMIN] [MODIFIE] (droits requis)
   13. [N1] Nettoyage des fichiers temporaires [MODIFIE]
   14. [N1] Réappliquer les stratégies de groupe [MODIFIE]
   15. [N1] Redémarrer l'Explorateur Windows [MODIFIE]
   16. [N1] Réinitialiser la pile réseau [ADMIN] [MODIFIE] (droits requis)
   17. [N2] Réparer Windows Update [ADMIN] [MODIFIE] (droits requis)
   18. [N1] Synchroniser l'heure [ADMIN] [MODIFIE] (droits requis)
   19. [N2] Vérifier l'intégrité de Windows [ADMIN] [MODIFIE] (droits requis)
   20. [N1] Vider le cache DNS [MODIFIE]

Choix (0 = bilan rapide, numéro, S = simulation, ? = aide, Q = quitter):
```

- `[MODIFIE]` : le module modifie le système. Il affiche son plan, puis demande une confirmation.
  En mode simulation (`S`), il montre ce qu'il ferait sans rien changer.
- `[ADMIN]` : le module demande des droits administrateur. Sans ces droits, il est grisé, avec la
  mention « (droits requis) ».

## 2. Bilan rapide (touche 0)

Tous les diagnostics N1 s'enchaînent, en lecture seule, chacun dans son propre processus. Un tableau
résume ensuite chaque module :

```text
  Bilan rapide : 9 diagnostic(s), en lecture seule
  [1/9] Domaine, heure et session
  [2/9] Événements critiques expliqués
  ...

  Module                          OK  À surveiller  Critique  Non vérifiée
  Stockage et santé des disques    0             1         0             0
  Performance et démarrage lent    2             0         0             0
  Réseau approfondi                1             1         0             0
  Domaine, heure et session        2             0         0             0
  Mises à jour Windows             0             0         1             0
  Impression                       1             0         0             0
  Matériel et pilotes              1             0         0             0
  Sécurité du poste                1             0         0             0
  Événements critiques expliqués   0             0         0             1

  Bilan : 8 OK · 2 à surveiller · 1 critique · 1 non vérifiée
  Rapport : E:\TechKnife\reports\rapport-bilan-rapide-20261201-093000-a1b2c3.html
Voir le détail (D) · Ouvrir le rapport (R) · Corriger (C) · Retour (Entrée):
```

La touche `D` affiche chaque point, avec son explication et les conseils à suivre dans l'ordre :

```text
[ ! ] example.com est résolu, mais en 1 850 ms (seuil : 1 000 ms).
         Pourquoi : Une résolution de noms lente donne l'impression qu'Internet « rame » à chaque nouvelle page.
         1. Vider le cache DNS (correction proposée).
         2. Si la lenteur persiste, vérifier les serveurs DNS 192.0.2.10 et 192.0.2.11.
[ OK ] La passerelle 192.0.2.1 répond (2 ms).
```

Pastilles : `[ OK ]` OK, `[ ! ]` à surveiller, `[ X ]` critique, `[ ? ]` non vérifiée. Une
vérification non faite dit toujours pourquoi, par exemple « Journal Système illisible sans droits
administrateur ».

## 3. Correction depuis le récapitulatif (touche C)

La touche `C` propose les corrections liées aux points signalés. La correction affiche son plan, la
simulation montre ce qui serait fait, puis l'application est confirmée. Enfin, **seul le point
concerné** est revérifié :

```text
  Avant : [ ! ] example.com est résolu, mais en 1 850 ms (seuil : 1 000 ms).
  ...
  Après : [ OK ] example.com est résolu en 38 ms.
```

Chaque étape est inscrite au journal d'intervention : une simulation, une modification, puis la
consultation « État après correction ».

## 4. Fin de session (touche Q) : le résumé pour le client

```text
Exporter le journal d'intervention pour le client ? (o/N): o
[OK] Journal d'intervention exporté : E:\TechKnife\reports\intervention-20261201-093000-a1b2c3.html
[OK] Journal d'intervention exporté : E:\TechKnife\reports\intervention-20261201-093000-a1b2c3.txt
```

Contenu du résumé texte remis au client ([fichier complet](intervention-20261201-093000-a1b2c3.txt)) :

```text
Journal d'intervention TechKnife
Machine : PC-DEMO-01 - Utilisateur : technicien
Session : 20261201-093000-a1b2c3 - Résumé établi le 01/12/2026 09:30

Ce qui a été consulté
---------------------
- 09:31:12 : Bilan rapide : 12 vérifications (1 critique, 2 à surveiller) - PC-DEMO-01 - OK (Bilan rapide)
- 09:34:09 : État après correction : Résolution de noms Internet - example.com - OK : résolu en 38 ms (Clear-TKDnsCache)

Ce qui a été modifié
--------------------
- 09:34:05 : Vider le cache DNS du poste - Cache DNS - Réussi : cache DNS vidé (184 entrées) (Clear-TKDnsCache)

Ce qui a été seulement simulé
-----------------------------
- 09:33:40 : Vider le cache DNS du poste - Cache DNS - Simulé : rien n'a été modifié (Clear-TKDnsCache)
```

Si la clé était en lecture seule, TechKnife propose ensuite d'ouvrir le dossier temporaire pour
copier les rapports, puis de le supprimer.
