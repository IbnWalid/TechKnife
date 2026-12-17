#!/usr/bin/env bash
# .TOOLKIT
# Name: Redémarrer un service en échec
# Category: Correction
# Level: N1
# Platform: Linux
# RequiresAdmin: true
# ModifiesSystem: true
# Description: Choisit un service dans « systemctl --failed », montre son journal, le redémarre et contrôle son état.
# .ENDTOOLKIT
#
# Le service est choisi uniquement parmi ceux que systemd signale en échec : aucun autre
# nom n'est accepté. Avant le redémarrage, les 20 dernières lignes de son journal sont
# affichées (la cause est souvent là) ; après, son état est contrôlé.
# Lancement : sudo bash modules/linux/tk-restart-service.sh [--service <nom>] [--dry-run] [--force]

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
TK_MODULE="Redémarrer un service en échec"
RS_TITRE="Redémarrer un service en échec"

rs_usage() {
  cat <<'AIDE'
Usage : sudo bash tk-restart-service.sh [--service <nom>] [--dry-run] [--force] [--report txt|none] [--help]
Redémarre un service systemd en échec :
  1. le service est choisi dans la liste de « systemctl --failed » (--service pour le nommer) ;
  2. les 20 dernières lignes de son journal sont affichées avant le redémarrage ;
  3. le service est redémarré, puis son état est contrôlé.
Avec --dry-run, rien n'est modifié. Codes retour : 0 OK, 1 le service ne repart pas,
2 annulé, droits root manquants ou service inconnu.
AIDE
}

# Services en échec, un par ligne.
rs_lire_echecs() {
  systemctl --failed --no-legend --plain --type=service 2>/dev/null | awk '{ print $1 }'
}

# rs_choisir <liste> <service demandé> : écrit le service retenu ; code 2 si aucun.
rs_choisir() {
  local liste="$1" demande="$2" choix n i=0 ligne
  local -a services=()
  mapfile -t services < <(grep . <<< "$liste")
  if [[ -n "$demande" ]]; then
    [[ "$demande" == *.service ]] || demande+=".service"
    for ligne in "${services[@]}"; do
      if [[ "$ligne" == "$demande" ]]; then
        printf '%s\n' "$ligne"
        return 0
      fi
    done
    printf "[X] « %s » n'est pas dans la liste des services en échec.\n" "$demande" >&2
    return 2
  fi
  n=${#services[@]}
  if [[ $n -eq 1 ]]; then
    printf '%s\n' "${services[0]}"
    return 0
  fi
  if ! _tk_is_interactive; then
    printf '[X] Plusieurs services en échec : précisez lequel avec --service <nom>.\n' >&2
    return 2
  fi
  for ligne in "${services[@]}"; do
    i=$((i + 1))
    printf '  %d. %s\n' "$i" "$ligne" >&2
  done
  printf 'Numéro du service à redémarrer (Entrée = aucun) : ' >&2
  IFS= read -r choix || choix=""
  if [[ ! "$choix" =~ ^[0-9]{1,4}$ ]] || ((10#$choix < 1 || 10#$choix > n)); then
    return 2
  fi
  printf '%s\n' "${services[$((10#$choix - 1))]}"
}

main() {
  local rapport="txt" demande=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) export TK_DRY_RUN=1 ;;
      --force) export TK_FORCE=1 ;;
      --service)
        demande="${2:-}"
        shift
        ;;
      --report)
        rapport="${2:-}"
        shift
        ;;
      -h | --help) rs_usage; return 0 ;;
      *) rs_usage >&2; return 2 ;;
    esac
    shift
  done
  case "$rapport" in
    txt | none) ;;
    *) printf 'Format de rapport inconnu : %s (txt ou none)\n' "$rapport" >&2; return 2 ;;
  esac
  if [[ "$(uname -s 2>/dev/null)" != "Linux" ]] || ! command -v systemctl > /dev/null 2>&1; then
    printf '[X] Ce module demande Linux avec systemd.\n' >&2
    return 2
  fi
  tk_init_env "${TK_ROOT:-$(cd -- "${TK_MODULE_DIR}/../.." && pwd -P)}" || return 1
  tk_require_root || return $?

  local liste service
  liste="$(rs_lire_echecs)"
  tk_intervention "Lecture des services en échec" "systemctl --failed" Consultation "$(grep -c . <<< "$liste" || true) service(s)" || true
  if [[ -z "$liste" ]]; then
    tk_log SUCCESS "Aucun service en échec : rien à redémarrer."
    return 0
  fi
  service="$(rs_choisir "$liste" "$demande")" || return 2
  # Nom venu de systemd lui-même ; contrôle de forme en plus, avant tout usage.
  if [[ ! "$service" =~ ^[A-Za-z0-9@._:-]+\.service$ ]]; then
    tk_log ERROR "Nom de service inattendu : ${service}"
    return 2
  fi

  printf '\n  Journal de %s (20 dernières lignes) :\n' "$service"
  journalctl -u "$service" -n 20 --no-pager 2>&1 | sed 's/^/    /'
  tk_intervention "Lecture du journal du service" "$service" Consultation "20 dernières lignes affichées" || true

  tk_plan "${RS_TITRE} : ${service}" "si le service pose problème une fois relancé : « sudo systemctl stop ${service} »." \
    "Redémarrer ${service}|Le service est indisponible quelques secondes. S'il échoue à nouveau, la cause est dans le journal ci-dessus."
  tk_plan_confirm "${RS_TITRE} : ${service}" || return $?

  local code=0 etat="(simulation)"
  tk_run "Redémarrer le service ${service}" systemctl restart -- "$service" || code=1
  if [[ "${TK_DRY_RUN:-0}" != "1" ]]; then
    # Un service qui plante au démarrage repasse en échec après quelques secondes.
    sleep 3
    etat="$(systemctl is-active -- "$service" 2>/dev/null)"
    tk_intervention "État après correction" "$service" Consultation "${etat:-inconnu}" || true
    printf '  Avant : failed\n  Après : %s\n' "${etat:-inconnu}"
    if [[ "$etat" == "active" ]]; then
      tk_log SUCCESS "Le service ${service} fonctionne."
    else
      code=1
      tk_log ERROR "Le service ${service} ne repart pas (${etat:-inconnu}) : lire le journal ci-dessus, puis escalader en N2."
      journalctl -u "$service" -n 10 --no-pager 2>&1 | sed 's/^/    /'
    fi
  fi
  [[ "$rapport" == "txt" ]] && tk_remediation_report "${RS_TITRE} : ${service}" "Service : ${service}" "Avant : failed" "Après : ${etat}"
  return "$code"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
