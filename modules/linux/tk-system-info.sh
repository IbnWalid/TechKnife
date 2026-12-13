#!/usr/bin/env bash
# .TOOLKIT
# Name: Fiche système Linux
# Category: Inventaire
# Level: N1
# Platform: Linux
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Résumé du système, du processeur, de la mémoire, des disques et du réseau.
# .ENDTOOLKIT
#
# Module en lecture seule : consulte le système avec les commandes Debian standard
# (lscpu, free, df, ip), se dégrade proprement si l'une d'elles manque, note chaque
# lecture dans le journal d'intervention (« Consultation ») et produit un rapport texte.
# Lancement : bash modules/linux/tk-system-info.sh [--report txt|none]

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
TK_MODULE="Fiche système Linux"

SI_LIGNES=()
SI_NB_OK=0
SI_NB_ATTENTION=0
SI_NB_CRITIQUE=0

si_usage() {
  cat <<'AIDE'
Usage : bash tk-system-info.sh [options]

Fiche système Linux (lecture seule) : système, processeur, mémoire, démarrage,
disques et réseau.

Options :
  --dry-run          simulation (sans effet : le module ne fait que lire)
  --force            sans effet (aucune confirmation nécessaire)
  --report txt|none  rapport texte (par défaut) ou aucun rapport
  -h, --help         affiche cette aide
AIDE
}

# si_section <titre> <OK|Attention|Critique> <résumé> [lignes « clé : valeur »...]
si_section() {
  local titre="$1" statut="$2" resume="$3" libelle
  shift 3
  case "$statut" in
    OK) libelle="OK"; SI_NB_OK=$((SI_NB_OK + 1)) ;;
    Attention) libelle="ATTENTION"; SI_NB_ATTENTION=$((SI_NB_ATTENTION + 1)) ;;
    *) libelle="CRITIQUE"; SI_NB_CRITIQUE=$((SI_NB_CRITIQUE + 1)) ;;
  esac
  SI_LIGNES+=("" "[${libelle}] ${titre}" "$resume")
  local ligne
  for ligne in "$@"; do
    SI_LIGNES+=("  ${ligne}")
  done
  tk_log INFO "${titre} : ${resume}"
}

# si_lu <libellé> <cible> <résultat> : note une lecture dans le journal d'intervention.
si_lu() {
  tk_intervention "Lecture : $1" "$2" Consultation "$3"
}

si_systeme() {
  local nom noyau os="Linux"
  nom="$(uname -n 2>/dev/null || printf 'inconnue')"
  noyau="$(uname -r 2>/dev/null || printf 'inconnu')"
  if [[ -r /etc/os-release ]]; then
    os="$(sed -n 's/^PRETTY_NAME="\{0,1\}\([^"]*\)"\{0,1\}$/\1/p' /etc/os-release | head -n 1)"
    [[ -z "$os" ]] && os="Linux"
  fi
  si_lu "système d'exploitation" "/etc/os-release" "OK"
  si_section "Système" OK "La machine fonctionne sous ${os}." \
    "Nom de la machine : ${nom}" "Système : ${os}" "Noyau : ${noyau}"
}

si_processeur() {
  local modele="" coeurs=""
  if command -v lscpu >/dev/null 2>&1; then
    modele="$(lscpu 2>/dev/null | sed -n 's/^Model name:[[:space:]]*//p' | head -n 1)"
    coeurs="$(lscpu 2>/dev/null | sed -n 's/^CPU(s):[[:space:]]*//p' | head -n 1)"
  fi
  if [[ -z "$modele" && -r /proc/cpuinfo ]]; then
    modele="$(sed -n 's/^model name[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo | head -n 1)"
    coeurs="$(grep -c '^processor' /proc/cpuinfo)"
  fi
  if [[ -z "$modele" ]]; then
    si_lu "processeur" "lscpu, /proc/cpuinfo" "Indisponible"
    si_section "Processeur" Attention "Cette information n'a pas pu être lue sur la machine."
    return 0
  fi
  si_lu "processeur" "lscpu, /proc/cpuinfo" "OK"
  si_section "Processeur" OK "Processeur ${modele}." "Modèle : ${modele}" "Processeurs logiques : ${coeurs:-?}"
}

si_memoire() {
  local total_ko="" dispo_ko=""
  if command -v free >/dev/null 2>&1; then
    read -r _ total_ko _ _ _ _ dispo_ko < <(free -k 2>/dev/null | grep '^Mem:')
  fi
  if [[ -z "$total_ko" && -r /proc/meminfo ]]; then
    total_ko="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
    dispo_ko="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)"
  fi
  if [[ ! "$total_ko" =~ ^[0-9]+$ || ! "$dispo_ko" =~ ^[0-9]+$ || "$total_ko" -eq 0 ]]; then
    si_lu "mémoire" "free, /proc/meminfo" "Indisponible"
    si_section "Mémoire" Attention "Cette information n'a pas pu être lue sur la machine."
    return 0
  fi
  local pourcent=$((100 * dispo_ko / total_ko)) statut=OK resume
  resume="La mémoire est suffisante : ${pourcent} % est libre."
  if [[ $((100 - pourcent)) -ge $(tk_seuil MemoireUtiliseeAttentionPct) ]]; then
    statut=Attention
    resume="La mémoire est presque saturée (${pourcent} % libre) : la machine peut ralentir."
  fi
  si_lu "mémoire" "free, /proc/meminfo" "OK"
  si_section "Mémoire" "$statut" "$resume" \
    "Mémoire totale : $((total_ko / 1024)) Mo" "Mémoire disponible : $((dispo_ko / 1024)) Mo (${pourcent} %)"
}

si_demarrage() {
  local secondes=""
  if [[ -r /proc/uptime ]]; then
    secondes="$(cut -d. -f1 /proc/uptime 2>/dev/null || awk '{print int($1)}' /proc/uptime)"
  fi
  if [[ ! "$secondes" =~ ^[0-9]+$ ]]; then
    si_lu "temps de fonctionnement" "/proc/uptime" "Indisponible"
    si_section "Démarrage" Attention "Cette information n'a pas pu être lue sur la machine."
    return 0
  fi
  local jours=$((secondes / 86400)) heures=$(((secondes % 86400) / 3600)) statut=OK resume
  resume="La machine a redémarré il y a ${jours} jour(s)."
  if [[ $jours -gt $(tk_seuil UptimeAttentionJours) ]]; then
    statut=Attention
    resume="La machine n'a pas redémarré depuis ${jours} jours : un redémarrage est conseillé pour appliquer les mises à jour."
  fi
  si_lu "temps de fonctionnement" "/proc/uptime" "OK"
  si_section "Démarrage" "$statut" "$resume" "Temps de fonctionnement : ${jours} j ${heures} h"
}

# si_df : lecture brute de df (fonction séparée pour pouvoir la remplacer en test).
si_df() {
  df -P -k 2>/dev/null
}

si_disques() {
  local -a lignes=() alertes=()
  local statut=OK source taille libre point pourcent
  while read -r source taille _ libre _ point; do
    [[ "$taille" =~ ^[0-9]+$ ]] || continue
    [[ "$taille" -gt 0 ]] || continue
    # Systèmes virtuels et volumes snap (/dev/loop, toujours pleins) : sans intérêt ici.
    case "$source" in tmpfs | devtmpfs | overlay | squashfs | none | udev | /dev/loop*) continue ;; esac
    pourcent=$((100 * libre / taille))
    if [[ $pourcent -lt $(tk_seuil DisqueLibreCritiquePct) ]]; then
      statut=Critique
      alertes+=("$point")
    elif [[ $pourcent -lt $(tk_seuil DisqueLibreAttentionPct) ]]; then
      [[ "$statut" == "OK" ]] && statut=Attention
      alertes+=("$point")
    fi
    lignes+=("${point} : $((taille / 1048576)) Go, libre $((libre / 1048576)) Go (${pourcent} %)")
  done < <(si_df | tail -n +2)
  if [[ ${#lignes[@]} -eq 0 ]]; then
    si_lu "disques" "df" "Indisponible"
    si_section "Disques" Attention "Cette information n'a pas pu être lue sur la machine."
    return 0
  fi
  local resume="L'espace disque est suffisant."
  if [[ "$statut" == "Attention" ]]; then
    resume="Espace disque à surveiller (${alertes[*]}) : prévoir un nettoyage."
  elif [[ "$statut" == "Critique" ]]; then
    resume="Espace disque presque épuisé (${alertes[*]}) : la machine risque de mal fonctionner."
  fi
  si_lu "disques" "df" "OK"
  si_section "Disques" "$statut" "$resume" "${lignes[@]}"
}

si_reseau() {
  local -a lignes=()
  local nom etat adresses
  if command -v ip >/dev/null 2>&1; then
    while read -r nom etat adresses; do
      [[ "$nom" == "lo" ]] && continue
      lignes+=("${nom} : ${etat}, ${adresses:-sans adresse}")
    done < <(ip -br addr 2>/dev/null)
    si_lu "cartes réseau" "ip -br addr" "OK"
  elif [[ -d /sys/class/net ]]; then
    for nom in /sys/class/net/*; do
      nom="${nom##*/}"
      [[ "$nom" == "lo" ]] && continue
      etat="$(cat "/sys/class/net/${nom}/operstate" 2>/dev/null || printf 'inconnu')"
      lignes+=("${nom} : ${etat} (adresse non disponible : commande ip absente)")
    done
    si_lu "cartes réseau" "/sys/class/net" "OK (commande ip absente)"
  fi
  if [[ ${#lignes[@]} -eq 0 ]]; then
    si_lu "cartes réseau" "ip, /sys/class/net" "Indisponible"
    si_section "Réseau" Attention "Aucune carte réseau détectée : la machine n'est peut-être pas connectée."
    return 0
  fi
  si_section "Réseau" OK "${#lignes[@]} carte(s) réseau détectée(s)." "${lignes[@]}"
}

# si_rapport : écrit le rapport texte dans le dossier des rapports.
si_rapport() {
  local fichier="${TK_REPORT_DIR}/rapport-fiche-systeme-linux-${TK_SESSION_ID}.txt"
  {
    printf '%s\n' "Fiche système Linux" "==================="
    printf 'Machine : %s - Date : %s - TechKnife %s - Session : %s\n' \
      "$(uname -n 2>/dev/null)" "$(date '+%d/%m/%Y %H:%M')" "$TK_VERSION" "$TK_SESSION_ID"
    printf 'Bilan : %s OK, %s à surveiller, %s critique(s).\n' "$SI_NB_OK" "$SI_NB_ATTENTION" "$SI_NB_CRITIQUE"
    printf '%s\n' "${SI_LIGNES[@]}"
    printf '\nJournal d intervention : %s\n' "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
  } > "$fichier" || {
    tk_log ERROR "Rapport non écrit : ${fichier}"
    return 1
  }
  tk_log SUCCESS "Rapport : ${fichier}"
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
      -h | --help) si_usage; return 0 ;;
      *)
        printf 'Option inconnue : %s\n\n' "$1" >&2
        si_usage >&2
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
  si_systeme
  si_processeur
  si_memoire
  si_demarrage
  si_disques
  si_reseau
  if [[ "$rapport" == "txt" ]]; then
    si_rapport || return 1
  fi
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
