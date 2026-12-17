# Catalogue des vérifications

> Fichier généré par `tools/New-TKCatalog.ps1` à partir des modules : ne pas le modifier à la main.
> Pour le mettre à jour : `pwsh -NoProfile -File tools/New-TKCatalog.ps1` (un test signale un catalogue périmé).

TechKnife compte 12 modules de diagnostic et 88 vérifications, toutes en lecture seule.
Chaque vérification donne un statut (OK, Info, À surveiller, Critique, Non vérifiée), un constat,
une explication et des conseils. Sans les droits indiqués, elle reste utile mais devient partielle ou « non vérifiée » : elle ne plante jamais.

Colonne « Droits admin » : *non* (lecture normale), *recommandés* (lecture complète avec droits administrateur ou root), *oui* (module réservé aux administrateurs).

Colonne « Correction disponible » : module proposé par la touche `C` quand le point n'est pas OK. Il se lance d'abord en simulation, puis demande une confirmation. Ce que fait chaque correction : [corrections.md](corrections.md).

## Domaine, heure et session

`Get-TKDomainDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `domaine-canal-securise` | Domaine | Domaine et canal sécurisé | non | - |
| `domaine-strategies` | Domaine | Stratégies de groupe | non | Réappliquer les stratégies de groupe (`Update-TKGroupPolicy`) |
| `domaine-heure` | Heure | Décalage d'heure | non | Synchroniser l'heure (`Sync-TKTime`) |
| `domaine-lecteurs-reseau` | Session | Lecteurs réseau | non | - |
| `domaine-profil-temporaire` | Session | Profil de l'utilisateur | non | - |

## Événements critiques expliqués

`Get-TKEventDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `evenements-ecrans-bleus` | Événements | Écrans bleus | non | Vérifier l'intégrité de Windows (`Repair-TKSystemFiles`) |
| `evenements-arrets-inattendus` | Événements | Arrêts inattendus | non | - |
| `evenements-erreurs-disque` | Événements | Erreurs disque | non | - |
| `evenements-materiel` | Événements | Erreurs matérielles (WHEA) | non | - |
| `evenements-mises-a-jour` | Événements | Échecs de mise à jour | non | Réparer Windows Update (`Repair-TKWindowsUpdate`) |
| `evenements-strategies` | Événements | Échecs de stratégie de groupe | non | Réappliquer les stratégies de groupe (`Update-TKGroupPolicy`) |
| `evenements-delais-dns` | Événements | Délais DNS dépassés | non | Vider le cache DNS (`Clear-TKDnsCache`) |
| `evenements-profils-temporaires` | Événements | Profils temporaires | non | - |
| `evenements-plantages-applications` | Événements | Plantages d'applications | non | Redémarrer l'Explorateur Windows (`Restart-TKExplorer`), Vérifier l'intégrité de Windows (`Repair-TKSystemFiles`) |

## Impression

`Get-TKPrinterDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `impression-spouleur` | Spouleur | Spouleur d'impression | non | Débloquer l'impression (`Repair-TKPrintSpooler`) |
| `impression-travaux-bloques` | Files d'attente | Travaux bloqués | non | Débloquer l'impression (`Repair-TKPrintSpooler`) |
| `impression-imprimante-defaut` | Imprimantes | Imprimante par défaut | non | - |
| `impression-imprimantes-ports` | Imprimantes | Imprimantes et ports | non | - |

## Matériel et pilotes

`Get-TKHardwareDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `materiel-peripheriques` | Périphériques | Périphériques en erreur | non | - |
| `materiel-batterie` | Batterie | Usure de la batterie | non | - |
| `materiel-bios` | BIOS | Version du BIOS | non | - |

## Mises à jour Windows

`Get-TKUpdateDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `maj-dernier-correctif` | Mises à jour | Dernier correctif installé | non | Réparer Windows Update (`Repair-TKWindowsUpdate`) |
| `maj-redemarrage-attente` | Redémarrage | Redémarrage en attente | non | - |
| `maj-services` | Services | Services Windows Update et BITS | non | - |

## Performance et démarrage lent

`Get-TKPerformanceDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `performance-uptime` | Démarrage | Temps depuis le démarrage | non | - |
| `performance-demarrage-rapide` | Démarrage | Démarrage rapide | non | - |
| `performance-processus-cpu` | Processus | Processus les plus gourmands (processeur) | non | - |
| `performance-processus-memoire` | Processus | Processus les plus gourmands (mémoire) | non | - |
| `performance-memoire` | Mémoire | Mémoire vive | non | - |
| `performance-fichier-echange` | Mémoire | Fichier d'échange | non | - |
| `performance-programmes-demarrage` | Démarrage | Programmes au démarrage | non | - |
| `performance-services-arretes` | Services | Services automatiques arrêtés | non | - |
| `performance-alimentation` | Alimentation | Mode d'alimentation | non | - |

## Réseau approfondi

`Test-TKNetworkDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `reseau-cartes` | Carte réseau | Cartes réseau actives | non | - |
| `reseau-apipa` | Adressage | Adresse automatique (APIPA) | non | Réinitialiser la pile réseau (`Reset-TKNetworkStack`) |
| `reseau-passerelle` | Passerelle | Passerelle par défaut | non | - |
| `reseau-dns-configures` | DNS | Serveurs DNS configurés | non | - |
| `reseau-resolution-internet` | DNS | Résolution de noms Internet | non | Vider le cache DNS (`Clear-TKDnsCache`) |
| `reseau-resolution-domaine` | DNS | Résolution du domaine | non | Vider le cache DNS (`Clear-TKDnsCache`) |
| `reseau-hosts` | DNS | Fichier hosts | non | - |
| `reseau-https-sortant` | Internet | Connexion HTTPS sortante | non | - |
| `reseau-proxy` | Internet | Proxy | non | - |
| `reseau-vpn` | VPN | Cartes VPN | non | - |
| `reseau-wifi` | Wi-Fi | Qualité du Wi-Fi | non | - |

## Sécurité du poste

`Get-TKSecurityDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `securite-antivirus` | Antivirus | Antivirus | non | - |
| `securite-signatures` | Antivirus | Signatures antivirus | non | - |
| `securite-derniere-analyse` | Antivirus | Dernière analyse | non | - |
| `securite-pare-feu` | Pare-feu | Pare-feu | non | - |
| `securite-uac` | Comptes | Contrôle de compte (UAC) | non | - |
| `securite-administrateurs-locaux` | Comptes | Administrateurs locaux | non | - |
| `securite-compte-administrateur` | Comptes | Compte Administrateur intégré | non | - |
| `securite-smbv1` | Partage de fichiers | Protocole SMBv1 | recommandés | - |
| `securite-bureau-a-distance` | Accès à distance | Bureau à distance | non | - |
| `securite-bitlocker-systeme` | Chiffrement | BitLocker du disque système | non | - |

## Stockage et santé des disques

`Get-TKStorageDiagnostic.ps1` · Windows · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `stockage-espace` | Espace disque | Espace libre des volumes | non | Nettoyage des fichiers temporaires (`Clear-TKTempFiles`) |
| `stockage-dossiers-volumineux` | Espace disque | Dossiers volumineux | non | Nettoyage des fichiers temporaires (`Clear-TKTempFiles`) |
| `stockage-sante-disques` | Disques physiques | Santé des disques | non | - |
| `stockage-usure-temperature` | Disques physiques | Usure et température | recommandés | - |
| `stockage-bitlocker` | Chiffrement | BitLocker par volume | non | - |

## Santé d'un serveur Windows

`Get-TKServerDiagnostic.ps1` · Windows · niveau N2 · bilan rapide : sur un Windows Server

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `serveur-roles` | Rôles | Rôles installés | non | - |
| `serveur-uptime` | Démarrage | Temps depuis le démarrage | non | - |
| `serveur-redemarrage-attente` | Redémarrage | Redémarrage en attente | non | - |
| `serveur-services-arretes` | Services | Services automatiques arrêtés | non | - |
| `serveur-espace` | Espace disque | Espace libre des volumes | non | Nettoyage des fichiers temporaires (`Clear-TKTempFiles`) |
| `serveur-certificats` | Certificats | Certificats de l'ordinateur | non | - |
| `serveur-taches-echec` | Tâches planifiées | Tâches planifiées en échec | non | - |
| `serveur-partages` | Partages | Partages et sessions | recommandés | - |
| `serveur-dhcp` | DHCP | Étendues DHCP | recommandés | - |
| `serveur-dns` | DNS | Service DNS | non | - |
| `serveur-ad-ds` | Active Directory | Services du contrôleur de domaine | non | - |

## Réseau approfondi Linux

`tk-network-diagnostic.sh` · Linux · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `linux-reseau-adresses` | Adressage | Cartes actives et adresse APIPA | non | - |
| `linux-reseau-passerelle` | Passerelle | Route par défaut et réponse de la passerelle | non | - |
| `linux-reseau-dns` | DNS | Serveurs DNS configurés | non | - |
| `linux-reseau-resolution` | DNS | Résolution de example.com | non | - |
| `linux-reseau-https` | Internet | Connexion HTTPS sortante (TCP 443) | non | - |

## Santé d'un serveur Linux

`tk-server-health.sh` · Linux · niveau N1 · bilan rapide : oui

| Id | Catégorie | Ce qui est vérifié | Droits admin | Correction disponible |
|----|-----------|--------------------|--------------|-----------------------|
| `linux-services-echec` | Services | Services systemd en échec | non | Redémarrer un service en échec (`tk-restart-service`) |
| `linux-charge` | Processeur | Charge moyenne par processeur | non | - |
| `linux-memoire` | Mémoire | Mémoire disponible | non | - |
| `linux-echange` | Mémoire | Espace d'échange (swap) | non | - |
| `linux-disques` | Stockage | Espace libre des systèmes de fichiers locaux | non | Nettoyage Linux (`tk-cleanup`) |
| `linux-inodes` | Stockage | Inodes libres | non | - |
| `linux-journal-erreurs` | Journal | Erreurs du journal depuis le démarrage | recommandés (groupe adm) | - |
| `linux-oom` | Mémoire | Processus arrêtés faute de mémoire (OOM) | recommandés (groupe adm) | - |
| `linux-heure` | Heure | Synchronisation de l'heure (NTP) | non | - |
| `linux-mises-a-jour` | Mises à jour | Mises à jour en attente, dont sécurité | non | - |
| `linux-redemarrage` | Mises à jour | Redémarrage requis | non | - |
| `linux-ports-ecoute` | Réseau | Ports TCP en écoute (inventaire local) | recommandés (noms des processus) | - |
| `linux-ssh` | Accès à distance | Connexion root et mots de passe SSH | recommandés (configuration effective) | - |
