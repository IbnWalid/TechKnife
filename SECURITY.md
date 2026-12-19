# Politique de sécurité

## Versions maintenues

| Version | Correctifs de sécurité |
|---|---|
| 0.1.x | oui |
| versions antérieures (non publiées) | non |

Seule la dernière version publiée reçoit des correctifs. Mettez votre clé à jour avec la dernière
version de la page *Releases* (voir [docs/installation-cle-usb.md](docs/installation-cle-usb.md)).

## Signaler une faille, en privé

**N'ouvrez pas de ticket public** pour une faille de sécurité : elle serait visible de tous avant
d'être corrigée.

Utilisez le **signalement privé de GitHub** :

1. Ouvrez l'onglet **Security** du dépôt.
2. Cliquez sur **Report a vulnerability** (« Signaler une vulnérabilité »).
3. Décrivez :
   - la version de TechKnife, le système (Windows, Linux) et la version de PowerShell ou de Bash ;
   - le module ou le fichier concerné ;
   - comment reproduire le problème, pas à pas ;
   - ce qu'un tiers pourrait obtenir ou casser (l'impact).

Le signalement n'est visible que de vous et des mainteneurs. Aucune adresse électronique n'est
nécessaire, et aucune n'est publiée ici.

**N'envoyez pas de données réelles** : pas de journal d'un client, pas de nom de machine ou
d'utilisateur réel, pas d'adresse IP réelle. Anonymisez les extraits comme indiqué dans la
[charte d'usage responsable](docs/usage-responsable.md#partager-un-journal-pour-signaler-un-problème).

## Ce qui se passe ensuite

- Accusé de réception sous 7 jours.
- Évaluation de la faille, puis correctif dans une nouvelle version, développé dans un
  *security advisory* privé.
- Publication de l'avis de sécurité avec la version corrigée. Vous y êtes remercié·e, sauf si vous
  préférez rester anonyme.

TechKnife est maintenu à titre personnel : ces délais sont un objectif, pas une garantie contractuelle.

## Ce qui est une faille, et ce qui n'en est pas une

**Exemples de failles à signaler** :

- une correction qui supprime ou modifie autre chose que ce que son plan annonce ;
- un chemin non contrôlé qui permettrait de supprimer des fichiers hors du dossier prévu ;
- une donnée d'un rapport HTML non échappée, qui permettrait d'injecter du code ;
- une action qui modifie le système sans simulation ni confirmation, ou sans entrée au journal ;
- une donnée sensible écrite dans un journal ou un rapport alors qu'elle ne devrait pas l'être.

**Ce qui n'est pas une faille** :

- un antivirus ou SmartScreen qui signale TechKnife : voir la [FAQ](docs/faq.md#mon-antivirus-ou-smartscreen-bloque-techknife) ;
- `-ExecutionPolicy Bypass` dans `Launch.cmd` : il ne vaut que pour le processus de TechKnife
  (voir la [FAQ](docs/faq.md)) ;
- une action qui demande des droits administrateur que l'utilisateur a lui-même accordés.

## Vérifier ce que vous téléchargez

Chaque version publiée est accompagnée :

- d'un fichier `SHA256SUMS` ;
- d'une **attestation de provenance**, qui prouve que le zip a été construit par l'intégration
  continue du dépôt à partir du code publié.

La procédure de vérification est dans [docs/installation-cle-usb.md](docs/installation-cle-usb.md).
