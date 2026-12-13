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

## Prochaines étapes
- [ ] Documentation : `docs/guide-utilisateur.md`, `docs/creer-un-module.md`, `docs/usage-responsable.md`
- [ ] `CONTRIBUTING.md`, `SECURITY.md`, FAQ antivirus / SmartScreen
- [ ] Export lisible du journal d'intervention côté Bash
- [ ] Modules réseau (vérification des ports ouverts sur la machine locale, DNS, connectivité)
- [ ] Nettoyage des fichiers temporaires de TechKnife en fin de session
- [ ] Première version publiée (0.1.0)
