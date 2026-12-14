# Feuille de route

## Socle (mission 02)
- [x] Environnement : détection Windows/admin, dossiers logs/ et reports/, repli TEMP, SessionId FAT32
- [x] Journal technique et journal d'intervention (JSON Lines, résumé client Txt/Html)
- [x] En-tête `.TOOLKIT` et découverte des modules
- [x] Confirmation et simulation (`Invoke-TKAction`, `tk_run`)
- [x] Rapports HTML autonomes et texte
- [x] Launcher Windows (`Launch.ps1`, `Launch.cmd`)
- [x] Cœur Bash et launcher Linux (`launch.sh`)
- [x] Modules de démonstration « Fiche système » (Windows, Linux) et modèles de module
- [x] README, CHANGELOG, ROADMAP

## Diagnostics (mission 03)
- [x] Moteur de vérifications (constat, explication, conseils) et seuils réglables
- [x] Interface du launcher et bilan rapide en un seul rapport
- [x] Neuf diagnostics de poste Windows, santé d'un serveur Windows
- [x] Santé d'un serveur Linux, réseau approfondi Linux
- [x] Export du journal d'intervention côté Bash, nettoyage du repli en fin de session
- [x] Guide utilisateur et catalogue des vérifications généré

## Prochaines étapes
- [ ] Modules de correction (mission 04) : nettoyage, réinitialisation réseau, vidage du cache DNS,
      toujours avec simulation puis confirmation
- [ ] Documentation : `docs/creer-un-module.md`, `docs/usage-responsable.md`
- [ ] `CONTRIBUTING.md`, `SECURITY.md`
- [ ] Vérification des ports ouverts sur la machine locale (bandeau d'autorisation, confirmation)
- [ ] Première version publiée (0.1.0)
