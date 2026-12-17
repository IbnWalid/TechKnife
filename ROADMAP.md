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

## Corrections (mission 04)
- [x] Lien diagnostic → correction → revérification (touche `C`), colonne du catalogue
- [x] Moteur commun et contrat testé des corrections (chemins sûrs, plan, simulation, avant / après)
- [x] Sept corrections N1 Windows, deux corrections N2 Windows
- [x] Deux corrections Linux (nettoyage, service en échec)
- [x] `docs/corrections.md`, « Corriger un problème » dans le guide utilisateur

## Prochaines étapes
- [ ] Essais réels des corrections réseau, Windows Update et DISM/SFC dans une machine virtuelle jetable
- [ ] Documentation : `docs/creer-un-module.md`, `docs/usage-responsable.md`
- [ ] `CONTRIBUTING.md`, `SECURITY.md`
- [ ] Vérification des ports ouverts sur la machine locale (bandeau d'autorisation, confirmation)
- [ ] Première version publiée (0.1.0)
