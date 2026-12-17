#!/usr/bin/env bash
# .TOOLKIT
# Name: Nettoyage Linux
# Category: Correction
# Level: N1
# Platform: Linux
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Vide le cache des paquets et les anciens journaux ; liste les anciens noyaux sans les supprimer.
# .ENDTOOLKIT
#
# Pour Debian et Ubuntu. Étapes : apt-get clean (paquets déjà installés, retéléchargeables),
# journalctl --vacuum-time (journaux plus vieux que JournauxConservationJours, dans
# config/seuils.conf). Les anciens noyaux sont seulement listés : les retirer reste une
# décision N2. Aucun fichier n'est supprimé directement par ce module.
# Lancement : sudo bash modules/linux/tk-cleanup.sh [--dry-run] [--force] [--report txt|none]

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
TK_MODULE="Nettoyage Linux"
NL_TITRE="Nettoyage Linux"

nl_usage() {
  cat <<'AIDE'
Usage : sudo bash tk-cleanup.sh [--dry-run] [--force] [--report txt|none] [--help]
Nettoyage Linux (Debian, Ubuntu) :
  1. vide le cache des paquets (apt-get clean) ;
  2. supprime les journaux systemd plus anciens que la durée de config/seuils.conf ;
  3. liste les anciens noyaux, sans jamais les supprimer.
Affiche l'espace libéré. Avec --dry-run, rien n'est modifié.
Codes retour : 0 OK, 1 erreur, 2 annulé ou droits root manquants.
AIDE
}

nl_a() { command -v "$1" > /dev/null 2>&1; }

# Paquets de noyau installés, un par ligne.
nl_lire_noyaux() {
  nl_a dpkg-query || return 0
  dpkg-query -W -f='${Package}\t${Status}\n' 'linux-image-[0-9]*' 2>/dev/null |
    awk -F'\t' '$2 ~ /install ok installed/ { print $1 }'
}

# nl_anciens_noyaux <version en cours> <liste> : noyaux plus anciens que celui en cours.
nl_anciens_noyaux() {
  local courant="linux-image-$1" liste="$2"
  [[ -n "$liste" ]] || return 0
  printf '%s\n%s\n' "$liste" "$courant" | sort -V -u | awk -v c="$courant" '$0 == c { exit } { print }'
}

main() {
  local rapport="txt"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) export TK_DRY_RUN=1 ;;
      --force) export TK_FORCE=1 ;;
      --report)
        rapport="${2:-}"
        shift
        ;;
      -h | --help) nl_usage; return 0 ;;
      *) nl_usage >&2; return 2 ;;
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
  tk_init_env "${TK_ROOT:-$(cd -- "${TK_MODULE_DIR}/../.." && pwd -P)}" || return 1
  local code=0
  tk_require_root || return $?
  if ! nl_a apt-get && ! nl_a journalctl; then
    tk_log WARNING "Ni apt-get ni journalctl : rien à nettoyer sur ce système."
    return 2
  fi

  local jours
  jours="$(tk_seuil JournauxConservationJours 30)"
  tk_plan "$NL_TITRE" "rien à annuler pour le cache (les paquets se retéléchargent au besoin) ; les journaux supprimés ne peuvent pas être récupérés." \
    "Vider le cache des paquets (apt-get clean)|Aucun effet sur les logiciels installés." \
    "Supprimer les journaux système de plus de ${jours} jours (journalctl --vacuum-time)|L'historique plus ancien ne sera plus consultable." \
    "Lister les anciens noyaux, sans les supprimer"
  tk_plan_confirm "$NL_TITRE" || return $?

  local avant apres lignes=()
  avant="$(tk_free_bytes /var)"
  tk_intervention "Mesure avant correction" "/var" Consultation "$(tk_size "${avant:-0}") libres" || true
  if nl_a apt-get; then
    tk_run "Vider le cache des paquets (apt-get clean)" apt-get clean || code=1
    lignes+=("Cache des paquets : $([[ $code -eq 0 ]] && printf 'vidé' || printf 'échec')")
  else
    lignes+=("Cache des paquets : apt-get absent, étape ignorée")
  fi
  if nl_a journalctl; then
    if tk_run "Supprimer les journaux système de plus de ${jours} jours" journalctl "--vacuum-time=${jours}d"; then
      lignes+=("Journaux système : plus de ${jours} jours supprimés")
    else
      code=1
      lignes+=("Journaux système : échec")
    fi
  fi

  local anciens
  anciens="$(nl_anciens_noyaux "$(uname -r)" "$(nl_lire_noyaux)")"
  tk_intervention "Lecture des noyaux installés" "dpkg" Consultation "$(grep -c . <<< "$anciens" || true) ancien(s)" || true
  if [[ -n "$anciens" ]]; then
    printf '  Anciens noyaux installés (non supprimés) : %s\n' "$(paste -sd ' ' - <<< "$anciens")"
    printf '  Les retirer est une décision N2 : vérifier que le noyau actuel démarre bien, puis « sudo apt autoremove --purge ».\n'
    lignes+=("Anciens noyaux (non supprimés) : $(paste -sd ' ' - <<< "$anciens")")
  else
    lignes+=("Anciens noyaux : aucun")
  fi

  if [[ "${TK_DRY_RUN:-0}" != "1" ]]; then
    apres="$(tk_free_bytes /var)"
    tk_intervention "Mesure après correction" "/var" Consultation "$(tk_size "${apres:-0}") libres" || true
    local gain=$(( ${apres:-0} - ${avant:-0} ))
    if [[ $gain -ge 1048576 ]]; then
      tk_log SUCCESS "Résultat : $(tk_size "$gain") libérés."
      lignes+=("Espace libéré : $(tk_size "$gain")")
    else
      tk_log INFO "Résultat : pas de gain mesurable, il y avait peu à nettoyer."
      lignes+=("Espace libéré : pas de gain mesurable")
    fi
  fi
  [[ "$rapport" == "txt" ]] && tk_remediation_report "$NL_TITRE" "${lignes[@]}"
  return "$code"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
