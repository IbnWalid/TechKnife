#!/usr/bin/env bash
# .TOOLKIT
# Name: Santé d'un serveur Linux
# Category: Diagnostic
# Level: N1
# Platform: Linux
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Services en échec, charge, mémoire, disques et inodes, erreurs du journal, OOM, heure, mises à jour, ports en écoute, réglages SSH.
# .ENDTOOLKIT
#
# Vérifications (catalogue : id | catégorie | ce qui est vérifié | droits administrateur | correction) :
# .CHECK linux-services-echec | Services | Services systemd en échec | non | tk-restart-service
# .CHECK linux-charge | Processeur | Charge moyenne par processeur | non
# .CHECK linux-memoire | Mémoire | Mémoire disponible | non
# .CHECK linux-echange | Mémoire | Espace d'échange (swap) | non
# .CHECK linux-disques | Stockage | Espace libre des systèmes de fichiers locaux | non | tk-cleanup
# .CHECK linux-inodes | Stockage | Inodes libres | non
# .CHECK linux-journal-erreurs | Journal | Erreurs du journal depuis le démarrage | recommandés (groupe adm)
# .CHECK linux-oom | Mémoire | Processus arrêtés faute de mémoire (OOM) | recommandés (groupe adm)
# .CHECK linux-heure | Heure | Synchronisation de l'heure (NTP) | non
# .CHECK linux-mises-a-jour | Mises à jour | Mises à jour en attente, dont sécurité | non
# .CHECK linux-redemarrage | Mises à jour | Redémarrage requis | non
# .CHECK linux-ports-ecoute | Réseau | Ports TCP en écoute (inventaire local) | recommandés (noms des processus)
# .CHECK linux-ssh | Accès à distance | Connexion root et mots de passe SSH | recommandés (configuration effective)
#
# Module en lecture seule pour Debian et Ubuntu. Chaque lecture passe par une fonction
# « sh_lire_* » (remplaçable dans les tests), chaque évaluation par une fonction
# « sh_eval_* » qui reçoit les données et appelle tk_check. Sans droits root, certaines
# lectures sont partielles (journal, processus des ports) : c'est indiqué en clair.
# Lancement : bash modules/linux/tk-server-health.sh [--report txt|none]

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
TK_MODULE="Santé d'un serveur Linux"
TK_CHECK_MODULE_ID="tk-server-health"
SH_TITRE="Santé d'un serveur Linux"

sh_usage() {
  cat <<'AIDE'
Usage : bash tk-server-health.sh [options]

Santé d'un serveur Linux (lecture seule) : services systemd en échec, charge par
processeur, mémoire et échange, espace disque et inodes, erreurs du journal depuis
le démarrage, arrêts de processus faute de mémoire (OOM), synchronisation de l'heure,
mises à jour en attente et redémarrage requis, ports en écoute (inventaire local),
réglages SSH à risque. Rien n'est modifié.

Options :
  --dry-run          simulation (sans effet : le module ne fait que lire)
  --force            sans effet (aucune confirmation nécessaire)
  --report txt|none  rapport texte (par défaut) ou aucun rapport
  -h, --help         affiche cette aide
AIDE
}

# --- Lectures (lecture seule ; remplacées par des données factices dans les tests) ---

sh_a() { command -v "$1" > /dev/null 2>&1; }

# Unités systemd en échec : une par ligne.
sh_lire_units_echec() {
  sh_a systemctl || return 1
  systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}'
}

sh_lire_loadavg() { cat /proc/loadavg 2>/dev/null; }
sh_lire_nproc() { nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null; }
sh_lire_meminfo() { cat /proc/meminfo 2>/dev/null; }

# df au format POSIX (blocs ou inodes) : systèmes de fichiers locaux et réels seulement
# (pas les partages réseau, dont le remplissage regarde le serveur qui les héberge).
sh_lire_df() {
  local option="${1:-}"
  # shellcheck disable=SC2086 # $option est vide ou « -i », volontairement non cité
  df -P -l $option -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x 9p -x drvfs 2>/dev/null
}

# Messages d'erreur du journal depuis le démarrage (texte seul), et avertissements de droits.
sh_lire_journal_erreurs() {
  sh_a journalctl || return 1
  journalctl -p err -b --no-pager -q -o cat 2>&1
}

sh_lire_journal_noyau() {
  sh_a journalctl || return 1
  journalctl -k -b --no-pager -q -o cat 2>&1
}

# Synchronisation de l'heure : « yes » ou « no ».
sh_lire_ntp() {
  sh_a timedatectl || return 1
  timedatectl show -p NTPSynchronized --value 2>/dev/null
}

# Paquets à mettre à jour (d'après le dernier « apt update »), une ligne par paquet.
sh_lire_apt() {
  sh_a apt || return 1
  apt list --upgradable 2>/dev/null | grep -v '^Listing\|^En train de lister\|^$'
}

# Date du dernier « apt update » (jj/mm/aaaa), vide si inconnue.
sh_lire_apt_date() {
  local f
  for f in /var/lib/apt/periodic/update-success-stamp /var/lib/apt/lists; do
    if [[ -e "$f" ]]; then
      date -r "$f" '+%d/%m/%Y' 2>/dev/null
      return 0
    fi
  done
}

sh_lire_reboot_required() {
  local f="${SH_REBOOT_FILE:-/var/run/reboot-required}"
  [[ -e "$f" ]] || return 1
  cat "${f}.pkgs" 2>/dev/null || true
}

# Ports TCP en écoute (adresse locale), avec le processus si les droits le permettent.
sh_lire_ports() {
  sh_a ss || return 1
  ss -tlnpH 2>/dev/null
}

# Configuration SSH effective (« clé valeur » en minuscules) : sshd -T si root,
# sinon lecture des fichiers (première valeur trouvée, comme sshd).
sh_lire_ssh() {
  local conf="${SH_SSHD_CONFIG:-/etc/ssh/sshd_config}"
  [[ -e "$conf" ]] || return 2
  if tk_is_root && sh_a sshd; then
    sshd -T 2>/dev/null && return 0
  fi
  [[ -r "$conf" ]] || return 1
  sh_ssh_fichiers "$conf"
}

# sh_ssh_fichiers <fichier> : lignes utiles, Include développés à leur place, arrêt au
# premier bloc Match (ses réglages ne concernent que certaines connexions).
# shellcheck disable=SC2094 # le fichier est seulement lu (dirname n'écrit rien)
sh_ssh_fichiers() {
  local ligne cle valeur inclus
  while IFS= read -r ligne || [[ -n "$ligne" ]]; do
    ligne="${ligne%%#*}"
    read -r cle valeur <<< "$ligne"
    [[ -n "${cle:-}" ]] || continue
    cle="${cle,,}"
    case "$cle" in
      match) return 0 ;;
      include)
        for inclus in $valeur; do
          [[ "$inclus" == /* ]] || inclus="$(dirname -- "$1")/${inclus}"
          local f
          for f in $inclus; do
            [[ -r "$f" ]] && sh_ssh_fichiers "$f"
          done
        done
        ;;
      *) printf '%s %s\n' "$cle" "${valeur,,}" ;;
    esac
  done < "$1"
}

# --- Évaluations (reçoivent les données, appellent tk_check) ---------------------------

sh_eval_units() {
  local statut="$1" liste="$2" n
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-services-echec NonVerifie "systemd absent : services non vérifiés." "" "" "Services"
    return
  fi
  n="$(grep -c . <<< "$liste" || true)"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-services-echec OK "Aucun service systemd en échec." "" "" "Services"
    return
  fi
  tk_check linux-services-echec Attention "${n} service(s) systemd en échec : $(head -n 5 <<< "$liste" | paste -sd ',' - | sed 's/,/, /g')." \
    "Un service en échec s'est arrêté sur une erreur ou n'a pas pu démarrer : la fonction qu'il assure (site web, base de données, sauvegarde...) peut être indisponible." \
    "Lire la cause avec « systemctl status <service> » et « journalctl -u <service> -b »|Ne relancer le service qu'après avoir compris l'erreur (correction « Redémarrer un service en échec », qui montre son journal d'abord)|Escalader en N2 s'il s'agit d'un service métier" "Services" "tk-restart-service"
}

sh_eval_charge() {
  local loadavg="$1" cpus="$2" c1 c5 c15 pct att crit statut
  read -r c1 c5 c15 _ <<< "$loadavg"
  if [[ -z "${c5:-}" || ! "${cpus:-}" =~ ^[0-9]+$ || "$cpus" -eq 0 ]]; then
    tk_check linux-charge NonVerifie "Charge du système illisible." "" "" "Processeur"
    return
  fi
  pct="$(awk -v c="$c5" -v n="$cpus" 'BEGIN { printf "%d", (c / n) * 100 + 0.5 }')"
  att="$(tk_seuil ChargeParCpuAttentionPct)"
  crit="$(tk_seuil ChargeParCpuCritiquePct)"
  local constat="Charge moyenne ${c1} / ${c5} / ${c15} (1, 5 et 15 min) pour ${cpus} processeur(s), soit ${pct} % sur 5 min."
  if [[ "$pct" -lt "$att" ]]; then
    tk_check linux-charge OK "$constat" "" "" "Processeur"
    return
  fi
  statut=Attention
  [[ "$pct" -ge "$crit" ]] && statut=Critique
  tk_check linux-charge "$statut" "$constat" \
    "La charge compte les processus qui attendent le processeur ou le disque. Au-delà de 100 % par processeur, des tâches font la queue : le serveur répond lentement." \
    "Repérer les processus en cause avec « top » (touche P pour le processeur)|Une charge élevée avec un processeur peu occupé indique souvent un disque ou un stockage réseau lent|Escalader en N2 si la charge reste élevée" "Processeur"
}

# sh_meminfo_kb <texte meminfo> <clé> : valeur en kio.
sh_meminfo_kb() { awk -v k="$2:" '$1 == k { print $2; exit }' <<< "$1"; }

sh_eval_memoire() {
  local meminfo="$1" total dispo pct att crit statut
  total="$(sh_meminfo_kb "$meminfo" MemTotal)"
  dispo="$(sh_meminfo_kb "$meminfo" MemAvailable)"
  if [[ ! "${total:-}" =~ ^[0-9]+$ || "$total" -eq 0 || ! "${dispo:-}" =~ ^[0-9]+$ ]]; then
    tk_check linux-memoire NonVerifie "Mémoire illisible (/proc/meminfo)." "" "" "Mémoire"
    return
  fi
  pct=$(( (total - dispo) * 100 / total ))
  att="$(tk_seuil MemoireUtiliseeAttentionPct)"
  crit="$(tk_seuil MemoireUtiliseeCritiquePct)"
  local constat="Mémoire utilisée à ${pct} % ($(( total / 1024 )) Mo au total, $(( dispo / 1024 )) Mo disponibles)."
  if [[ "$pct" -lt "$att" ]]; then
    tk_check linux-memoire OK "$constat" "" "" "Mémoire"
    return
  fi
  statut=Attention
  [[ "$pct" -ge "$crit" ]] && statut=Critique
  tk_check linux-memoire "$statut" "$constat" \
    "Quand la mémoire disponible s'épuise, Linux utilise l'espace d'échange (bien plus lent) puis arrête des processus pour se protéger (OOM)." \
    "Repérer les processus gourmands avec « top » (touche M pour la mémoire)|Vérifier ci-dessous s'il y a eu des arrêts faute de mémoire (OOM)|Escalader en N2 si la mémoire manque en usage normal" "Mémoire"
}

sh_eval_echange() {
  local meminfo="$1" total libre pct att
  total="$(sh_meminfo_kb "$meminfo" SwapTotal)"
  libre="$(sh_meminfo_kb "$meminfo" SwapFree)"
  if [[ ! "${total:-}" =~ ^[0-9]+$ ]]; then
    tk_check linux-echange NonVerifie "Espace d'échange illisible." "" "" "Mémoire"
    return
  fi
  if [[ "$total" -eq 0 ]]; then
    tk_check linux-echange Info "Aucun espace d'échange (swap) configuré." \
      "Sans espace d'échange, un manque de mémoire se traduit directement par l'arrêt de processus (OOM)." "" "Mémoire"
    return
  fi
  pct=$(( (total - ${libre:-0}) * 100 / total ))
  att="$(tk_seuil EchangeUtiliseAttentionPct)"
  if [[ "$pct" -lt "$att" ]]; then
    tk_check linux-echange OK "Espace d'échange utilisé à ${pct} % ($(( total / 1024 )) Mo)." "" "" "Mémoire"
    return
  fi
  tk_check linux-echange Attention "Espace d'échange utilisé à ${pct} % ($(( total / 1024 )) Mo)." \
    "Un espace d'échange très utilisé montre que la mémoire vive manque : le serveur ralentit fortement." \
    "Voir la vérification de la mémoire et les processus gourmands|Escalader en N2 (ajout de mémoire ou réglage des services)" "Mémoire"
}

# sh_eval_df <id> <nom> <sortie df> <seuil attention> <seuil critique> <unité>
sh_eval_df() {
  local id="$1" nom="$2" sortie="$3" att="$4" crit="$5" unite="$6"
  local ligne fs taille _u _l pct point libre pire=OK resume="" n=0 conseils_nettoyage=""
  local -a alertes=()
  while IFS= read -r ligne; do
    read -r fs taille _u _l pct point <<< "$ligne"
    [[ "$fs" == "Filesystem" || "$fs" == "Sys."* || -z "${point:-}" ]] && continue
    [[ "$pct" =~ ^([0-9]+)%$ ]] || continue
    [[ "$taille" == "0" ]] && continue
    libre=$((100 - BASH_REMATCH[1]))
    n=$((n + 1))
    if [[ "$libre" -lt "$crit" ]]; then
      pire=Critique
      alertes+=("${point} ${libre} % libres")
    elif [[ "$libre" -lt "$att" ]]; then
      [[ "$pire" == OK ]] && pire=Attention
      alertes+=("${point} ${libre} % libres")
    fi
    [[ -n "$resume" ]] && resume+=", "
    resume+="${point} ${libre} %"
  done <<< "$sortie"
  if [[ "$n" -eq 0 ]]; then
    tk_check "$id" NonVerifie "${nom} : aucun système de fichiers lisible." "" "" "Stockage"
    return
  fi
  if [[ "$pire" == OK ]]; then
    tk_check "$id" OK "${nom} libre : ${resume}." "" "" "Stockage"
    return
  fi
  local liste correction=""
  liste="$(printf '%s, ' "${alertes[@]}")"
  # Le nettoyage libère de la place dans /var (cache des paquets, journaux).
  if [[ "$id" == "linux-disques" && ", ${liste}" =~ ,\ (/|/var)\  ]]; then
    correction="tk-cleanup"
    conseils_nettoyage="Lancer la correction « Nettoyage Linux » (cache des paquets, anciens journaux)|"
  fi
  tk_check "$id" "$pire" "${nom} faible : ${liste%, }." \
    "Un système de fichiers plein (${unite}) empêche d'écrire : journaux perdus, base de données ou service web en erreur, mises à jour impossibles. Seuils : à surveiller sous ${att} %, critique sous ${crit} %." \
    "${conseils_nettoyage}Repérer ce qui occupe la place avec « du -xh --max-depth=1 <point> », puis trier le résultat par taille|Vérifier la taille des journaux (/var/log) et de leur rotation|Escalader en N2 avant de supprimer des fichiers de données" "Stockage" "$correction"
}

sh_eval_journal() {
  local statut="$1" sortie="$2" n seuil top
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-journal-erreurs NonVerifie "journalctl absent : erreurs du journal non vérifiées." "" "" "Journal"
    return
  fi
  if grep -qi 'insufficient permissions\|not seeing messages from other users\|No journal files were opened' <<< "$sortie"; then
    tk_check linux-journal-erreurs NonVerifie "Journal système non lisible avec ce compte (droits insuffisants)." \
      "Le journal complet n'est lisible que par root ou les membres des groupes adm et systemd-journal." \
      "Relancer avec un compte membre du groupe adm, ou avec sudo si l'intervention le justifie" "Journal"
    return
  fi
  n="$(grep -c . <<< "$sortie" || true)"
  seuil="$(tk_seuil JournalErreursAttention)"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-journal-erreurs OK "Aucune erreur dans le journal système depuis le démarrage." "" "" "Journal"
    return
  fi
  top="$(grep . <<< "$sortie" | cut -c1-80 | sort | uniq -c | sort -rn | head -n 3 | sed 's/^ *\([0-9]*\) /\1 × /' | paste -sd ';' - | sed 's/;/ ; /g')"
  if [[ "$n" -lt "$seuil" ]]; then
    tk_check linux-journal-erreurs Info "${n} erreur(s) dans le journal depuis le démarrage. Plus fréquentes : ${top}." \
      "Quelques erreurs au démarrage sont courantes (matériel absent, service optionnel)." \
      "Lire le détail avec « journalctl -p err -b »" "Journal"
    return
  fi
  tk_check linux-journal-erreurs Attention "${n} erreurs dans le journal depuis le démarrage. Plus fréquentes : ${top}." \
    "Un grand nombre d'erreurs signale souvent un service qui échoue en boucle ou un problème matériel (disque, mémoire)." \
    "Lire le détail avec « journalctl -p err -b »|Traiter d'abord le message le plus fréquent|Escalader en N2 pour les erreurs matérielles (I/O error, EXT4-fs error, Hardware Error)" "Journal"
}

sh_eval_oom() {
  local statut="$1" sortie="$2" n procs
  if [[ "$statut" -ne 0 ]] || grep -qi 'insufficient permissions\|No journal files were opened' <<< "$sortie"; then
    tk_check linux-oom NonVerifie "Journal du noyau non lisible : arrêts faute de mémoire non vérifiés." "" \
      "Relancer avec un compte membre du groupe adm, ou avec sudo si l'intervention le justifie" "Mémoire"
    return
  fi
  n="$(grep -ci 'out of memory: kill' <<< "$sortie" || true)"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-oom OK "Aucun processus arrêté faute de mémoire depuis le démarrage." "" "" "Mémoire"
    return
  fi
  procs="$(grep -io 'killed process [0-9]* ([^)]*)' <<< "$sortie" | sed 's/.*(\(.*\))/\1/' | sort -u | head -n 5 | paste -sd ',' - | sed 's/,/, /g')"
  tk_check linux-oom Attention "${n} processus arrêté(s) faute de mémoire (OOM) depuis le démarrage : ${procs}." \
    "Quand la mémoire est épuisée, le noyau arrête le processus le plus gourmand pour sauver le système : un service a pu s'arrêter brutalement." \
    "Vérifier que les services concernés sont repartis (« systemctl status »)|Repérer ce qui consomme la mémoire|Escalader en N2 (mémoire à augmenter ou service à limiter)" "Mémoire"
}

sh_eval_heure() {
  local statut="$1" valeur="$2"
  if [[ "$statut" -ne 0 || -z "$valeur" ]]; then
    tk_check linux-heure NonVerifie "État de synchronisation de l'heure illisible (timedatectl)." "" "" "Heure"
    return
  fi
  if [[ "$valeur" == "yes" ]]; then
    tk_check linux-heure OK "Heure synchronisée avec une source réseau (NTP)." "" "" "Heure"
    return
  fi
  tk_check linux-heure Attention "L'heure n'est pas synchronisée avec une source réseau (NTP)." \
    "Une horloge qui dérive fausse la date des journaux, peut faire refuser des certificats et casse l'authentification Kerberos (plus de 5 minutes d'écart)." \
    "Voir l'état avec « timedatectl status »|Vérifier que le service de synchronisation (systemd-timesyncd ou chrony) tourne|Vérifier l'accès au port UDP 123 vers le serveur de temps" "Heure"
}

sh_eval_maj() {
  local statut="$1" liste="$2" date="$3" n secu quand=""
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-mises-a-jour NonVerifie "apt absent : mises à jour non vérifiées (système non Debian/Ubuntu ?)." "" "" "Mises à jour"
    return
  fi
  [[ -n "$date" ]] && quand=" (liste des paquets du ${date})"
  n="$(grep -c . <<< "$liste" || true)"
  secu="$(grep -c -- '-security' <<< "$liste" || true)"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-mises-a-jour OK "Aucune mise à jour en attente${quand}." "" "" "Mises à jour"
    return
  fi
  if [[ "$secu" -eq 0 ]]; then
    tk_check linux-mises-a-jour Info "${n} mise(s) à jour en attente, aucune de sécurité${quand}." "" \
      "Les appliquer lors de la prochaine maintenance planifiée" "Mises à jour"
    return
  fi
  tk_check linux-mises-a-jour Attention "${n} mise(s) à jour en attente, dont ${secu} de sécurité${quand}." \
    "Les mises à jour de sécurité corrigent des failles connues et publiées : tant qu'elles ne sont pas installées, le serveur reste exposé." \
    "Planifier l'installation (« sudo apt upgrade ») dans une fenêtre de maintenance, après une sauvegarde|La liste n'est à jour qu'après un « apt update » récent" "Mises à jour"
}

sh_eval_reboot() {
  local statut="$1" paquets="$2" liste
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-redemarrage OK "Aucun redémarrage requis." "" "" "Mises à jour"
    return
  fi
  liste="$(head -n 5 <<< "$paquets" | paste -sd ',' - | sed 's/,/, /g')"
  tk_check linux-redemarrage Attention "Redémarrage requis${liste:+ (paquets : ${liste})}." \
    "Des mises à jour (souvent le noyau ou des bibliothèques essentielles) ne seront actives qu'après un redémarrage." \
    "Planifier le redémarrage dans une fenêtre de maintenance, après avoir prévenu les utilisateurs" "Mises à jour"
}

sh_eval_ports() {
  local statut="$1" sortie="$2" ligne local_ processus inventaire="" n=0
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-ports-ecoute NonVerifie "ss absent : ports en écoute non listés." "" "" "Réseau"
    return
  fi
  while IFS= read -r ligne; do
    [[ -n "$ligne" ]] || continue
    read -r _ _ _ local_ _ processus <<< "$ligne"
    processus="$(grep -o '(("[^"]*"' <<< "${processus:-}" | head -n 1 | tr -d '("' || true)"
    n=$((n + 1))
    [[ -n "$inventaire" ]] && inventaire+=", "
    inventaire+="${local_}${processus:+ (${processus})}"
  done <<< "$sortie"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-ports-ecoute Info "Aucun port TCP en écoute." "" "" "Réseau"
    return
  fi
  tk_check linux-ports-ecoute Info "${n} port(s) TCP en écoute sur cette machine : ${inventaire}." \
    "Inventaire local (aucune connexion vers d'autres machines). Une adresse 0.0.0.0 ou [::] écoute sur toutes les cartes réseau ; 127.0.0.1 seulement en local. Sans droits root, le nom des processus des autres comptes n'apparaît pas." \
    "Vérifier que chaque service exposé à toutes les cartes est attendu et protégé par le pare-feu" "Réseau"
}

sh_eval_ssh() {
  local statut="$1" config="$2" root mdp
  if [[ "$statut" -eq 2 ]]; then
    tk_check linux-ssh Info "Pas de serveur SSH installé." "" "" "Accès à distance"
    return
  fi
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-ssh NonVerifie "Configuration SSH illisible avec ce compte." "" "" "Accès à distance"
    return
  fi
  root="$(awk '$1 == "permitrootlogin" { print $2; exit }' <<< "$config")"
  mdp="$(awk '$1 == "passwordauthentication" { print $2; exit }' <<< "$config")"
  # Valeurs par défaut d'OpenSSH quand la directive est absente.
  root="${root:-prohibit-password}"
  [[ "$root" == "without-password" ]] && root="prohibit-password"
  mdp="${mdp:-yes}"
  local constat="Connexion root : ${root} ; authentification par mot de passe : ${mdp}."
  if [[ "$root" == "yes" && "$mdp" == "yes" ]]; then
    tk_check linux-ssh Critique "$constat" \
      "Le compte root peut se connecter en SSH avec un simple mot de passe : c'est la cible de tentatives de connexion automatisées en continu sur tout serveur joignable." \
      "Escalader en N2 rapidement : interdire la connexion root (PermitRootLogin no) et préférer les clés SSH|Vérifier les tentatives de connexion dans le journal (« journalctl -u ssh »)" "Accès à distance"
  elif [[ "$root" == "yes" ]]; then
    tk_check linux-ssh Attention "$constat" \
      "La connexion directe en root est autorisée : en cas de clé volée, l'accès est total, et les actions ne sont pas attribuables à une personne." \
      "Escalader en N2 : se connecter avec un compte nominatif puis utiliser sudo (PermitRootLogin no)" "Accès à distance"
  elif [[ "$mdp" == "yes" ]]; then
    tk_check linux-ssh Info "$constat" \
      "Les mots de passe peuvent être devinés par des essais répétés ; les clés SSH sont plus sûres." \
      "Si le serveur est joignable depuis Internet, proposer au N2 le passage aux clés SSH" "Accès à distance"
  else
    tk_check linux-ssh OK "$constat" "" "" "Accès à distance"
  fi
}

# --- Point d'entrée ----------------------------------------------------------------------

sh_verifications() {
  local sortie statut
  sortie="$(sh_lire_units_echec)"; statut=$?
  sh_eval_units "$statut" "$sortie"
  tk_progress 1 9 "Charge"
  sh_eval_charge "$(sh_lire_loadavg)" "$(sh_lire_nproc)"
  sortie="$(sh_lire_meminfo)"
  sh_eval_memoire "$sortie"
  sh_eval_echange "$sortie"
  tk_progress 3 9 "Disques"
  sh_eval_df linux-disques "Espace disque" "$(sh_lire_df)" "$(tk_seuil DisqueLibreAttentionPct)" "$(tk_seuil DisqueLibreCritiquePct)" "plus de place"
  sh_eval_df linux-inodes "Inodes" "$(sh_lire_df -i)" "$(tk_seuil InodesLibreAttentionPct)" "$(tk_seuil InodesLibreCritiquePct)" "plus d'inodes, même s'il reste de la place"
  tk_progress 5 9 "Journal"
  sortie="$(sh_lire_journal_erreurs)"; statut=$?
  sh_eval_journal "$statut" "$sortie"
  sortie="$(sh_lire_journal_noyau)"; statut=$?
  sh_eval_oom "$statut" "$sortie"
  sortie="$(sh_lire_ntp)"; statut=$?
  sh_eval_heure "$statut" "$sortie"
  tk_progress 7 9 "Mises à jour"
  sortie="$(sh_lire_apt)"; statut=$?
  # grep sans résultat renvoie 1 : seule l'absence d'apt est un échec de lecture.
  sh_a apt && statut=0
  sh_eval_maj "$statut" "$sortie" "$(sh_lire_apt_date)"
  sortie="$(sh_lire_reboot_required)"; statut=$?
  sh_eval_reboot "$statut" "$sortie"
  tk_progress 9 9 "Ports et SSH"
  sortie="$(sh_lire_ports)"; statut=$?
  sh_eval_ports "$statut" "$sortie"
  sortie="$(sh_lire_ssh)"; statut=$?
  sh_eval_ssh "$statut" "$sortie"
}

main() {
  local rapport="txt" simulation="${TK_DRY_RUN:-0}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) simulation=1 ;;
      --force) ;;
      --report)
        rapport="${2:-}"
        shift
        ;;
      -h | --help) sh_usage; return 0 ;;
      *)
        printf 'Option inconnue : %s\n\n' "$1" >&2
        sh_usage >&2
        return 2
        ;;
    esac
    shift
  done
  case "$rapport" in
    txt | none) ;;
    *) printf 'Format de rapport inconnu : %s (txt ou none)\n' "$rapport" >&2; return 2 ;;
  esac
  if [[ "$(uname -s 2>/dev/null)" != "Linux" ]]; then
    printf '[X] Ce module est réservé à Linux.\n' >&2
    return 2
  fi
  local racine="${TK_ROOT:-$(cd -- "${TK_MODULE_DIR}/../.." && pwd -P)}"
  tk_init_env "$racine" || return 1
  if [[ "$simulation" == "1" ]]; then
    tk_log INFO "Simulation : ce module ne fait que lire, la lecture a lieu normalement."
  fi
  tk_diagnostic_begin "$SH_TITRE"
  sh_verifications
  tk_diagnostic_end "$SH_TITRE" "$rapport"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
