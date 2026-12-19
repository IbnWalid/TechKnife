# Feuille de route

## v0.1.0 : première version publique

**Socle**
- [x] Environnement : détection Windows et droits admin, dossiers `logs/` et `reports/`, repli TEMP, SessionId FAT32
- [x] Journal technique et journal d'intervention (JSON Lines, résumé client en texte et HTML)
- [x] En-tête `.TOOLKIT` et découverte des modules
- [x] Confirmation et simulation (`Invoke-TKAction`, `tk_run`), réussite partielle signalée
- [x] Rapports HTML autonomes et texte
- [x] Launchers Windows (`Launch.ps1`, `Launch.cmd`) et Linux (`launch.sh`)

**Diagnostics**
- [x] Moteur de vérifications (constat, explication, conseils) et seuils réglables
- [x] Interface du launcher et bilan rapide en un seul rapport
- [x] Neuf diagnostics de poste Windows, santé d'un serveur Windows
- [x] Santé d'un serveur Linux, réseau approfondi Linux, fiches système
- [x] Guide utilisateur et catalogue des vérifications généré

**Corrections**
- [x] Lien diagnostic → correction → revérification (touche `C`, et après une correction lancée seule)
- [x] Moteur commun et contrat testé des corrections (chemins sûrs, plan, simulation, avant / après)
- [x] Neuf corrections Windows (sept N1, deux N2), deux corrections Linux

**Prêt à publier**
- [x] Documentation open source : créer un module (tutoriels testés), architecture, usage responsable, FAQ
- [x] `CONTRIBUTING.md`, `SECURITY.md`, code de conduite, formulaires de tickets, Dependabot
- [x] Exemples de rapports anonymisés et vérifiés
- [x] Paquet pour clé USB (zip, SHA256SUMS, contrôles FAT32), guide d'installation
- [x] Publication en brouillon avec attestation de provenance, scan des secrets sur tout l'historique

## v0.2 : intégrations GLPI et Wazuh

- [ ] Export d'un rapport d'intervention vers GLPI (ticket ou suivi), sur action du technicien
- [ ] Lecture de l'état de l'agent Wazuh du poste (présent, connecté, version) dans un diagnostic
- [ ] Aucun identifiant stocké sur la clé : saisie à l'usage, rien dans les journaux

## Plus tard

- [ ] Vérification des ports ouverts sur la machine locale (bandeau d'autorisation, confirmation)
- [ ] Essais réels des corrections réseau, Windows Update et DISM/SFC dans une machine virtuelle jetable
- [ ] Signature des scripts PowerShell (certificat de signature de code)
