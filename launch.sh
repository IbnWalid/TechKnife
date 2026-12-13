#!/usr/bin/env bash
# TechKnife : launcher Linux. Toujours lancer avec : bash launch.sh
# (sur une clé USB en FAT32 ou exFAT, le droit d'exécution n'est pas conservé).
#
# Chaque module tourne dans un sous-processus bash : un module qui plante ne fait
# jamais tomber le launcher. Variables transmises au module : TK_SESSION_ID,
# TK_ROOT, TK_MODULE et TK_DRY_RUN (1 si la simulation est active).
# Codes retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant ; avec --module,
# le code retour du module.

set -uo pipefail

TK_LAUNCH_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=core/techknife-core.sh
source "${TK_LAUNCH_DIR}/core/techknife-core.sh"

# Modules découverts : une ligne par module (champs de tk_parse_header).
TK_MODULES=()

tk_usage() {
  cat <<'AIDE'
Usage : bash launch.sh [options]

Options :
  --list            affiche les modules disponibles et quitte
  --module <nom>    lance un module (nom de fichier sans extension ou nom affiché)
  --dry-run         simulation : aucun module ne modifie le système
  --root <dossier>  dossier de TechKnife contenant modules/ (par défaut : celui du script)
  -h, --help        affiche cette aide

Menu : numéro = lancer le module, S = simulation, ? = aide, Q = quitter.
N'utilisez la vérification des ports et la découverte réseau que sur des réseaux
dont vous êtes responsable ou avec une autorisation écrite.
AIDE
}

# tk_load_modules <racine> : remplit TK_MODULES (plateforme Linux ou All),
# trié par catégorie puis par nom (casse ignorée). Les modules .ps1 ne sont
# retenus que si pwsh est installé.
tk_load_modules() {
  local racine="$1" fichier ligne plateforme
  local -a lignes=()
  TK_MODULES=()
  if [[ ! -d "${racine}/modules" ]]; then
    TK_LOG_CONSOLE=0 tk_log WARNING "Dossier des modules introuvable : ${racine}/modules"
    return 0
  fi
  while IFS= read -r -d '' fichier; do
    if [[ "$fichier" == *.ps1 ]] && ! command -v pwsh >/dev/null 2>&1; then
      continue
    fi
    ligne="$(tk_parse_header "$fichier")" || continue
    IFS=$'\t' read -r _ _ _ _ plateforme _ <<< "$ligne"
    if [[ "$plateforme" == "Linux" || "$plateforme" == "All" ]]; then
      lignes+=("$ligne")
    fi
  done < <(find "${racine}/modules" -type f \( -name '*.sh' -o -name '*.ps1' \) -print0 2>/dev/null)
  if [[ ${#lignes[@]} -gt 0 ]]; then
    mapfile -t TK_MODULES < <(printf '%s\n' "${lignes[@]}" | LC_ALL=C sort -f -t $'\t' -k3,3 -k2,2)
  fi
}

# tk_format_module <ligne> : « [N1] Nom [ADMIN] [MODIFIE] ».
tk_format_module() {
  local id nom categorie niveau plateforme admin modifie
  IFS=$'\t' read -r id nom categorie niveau plateforme admin modifie _ <<< "$1"
  local texte="[${niveau}] ${nom}"
  [[ "$admin" == "true" ]] && texte+=" [ADMIN]"
  [[ "$modifie" == "true" ]] && texte+=" [MODIFIE]"
  printf '%s' "$texte"
}

# tk_run_module <ligne> <racine> <simulation 0|1> : lance le module, renvoie son code.
tk_run_module() {
  local id nom categorie niveau plateforme admin modifie description chemin
  IFS=$'\t' read -r id nom categorie niveau plateforme admin modifie description chemin <<< "$1"
  local racine="$2" simulation="$3"
  if [[ "$admin" == "true" && "$simulation" != "1" ]] && ! tk_is_root; then
    tk_log WARNING "« ${nom} » nécessite les droits root : relancez avec sudo bash launch.sh, ou activez la simulation (S)."
    return 2
  fi
  local -a commande
  if [[ "$chemin" == *.ps1 ]]; then
    commande=(pwsh -NoProfile -File "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(-DryRun)
  else
    commande=(bash "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(--dry-run)
  fi
  local mode=""
  [[ "$simulation" == "1" ]] && mode=" (simulation)"
  tk_log INFO "Lancement du module « ${nom} »${mode}."
  local code=0
  TK_SESSION_ID="$TK_SESSION_ID" TK_ROOT="$racine" TK_MODULE="$nom" TK_DRY_RUN="$simulation" \
    "${commande[@]}" || code=$?
  if [[ $code -eq 0 ]]; then
    tk_log SUCCESS "Module « ${nom} » terminé : code retour ${code}."
  elif [[ $code -eq 2 ]]; then
    tk_log WARNING "Module « ${nom} » terminé : code retour ${code}."
  else
    tk_log ERROR "Module « ${nom} » terminé : code retour ${code}."
  fi
  return "$code"
}

tk_show_banner() {
  local simulation="$1" admin="non"
  tk_is_root && admin="oui"
  printf '%s\n' '=========================================================='
  printf '  TechKnife %s - boîte à outils du technicien\n' "$TK_VERSION"
  printf '%s\n' '=========================================================='
  printf '  Session : %s    Droits root : %s\n' "$TK_SESSION_ID" "$admin"
  printf '  Journaux : %s\n' "$TK_LOG_DIR"
  if [[ "$TK_IS_FALLBACK" == "1" ]]; then
    printf '  (repli dans le dossier temporaire : le dossier de TechKnife est en lecture seule)\n'
  fi
  if [[ "$simulation" == "1" ]]; then
    printf '  Simulation : ACTIVE (aucune modification du système)\n'
  else
    printf '  Simulation : inactive (les modules [MODIFIE] demanderont confirmation)\n'
  fi
  printf '\n'
}

tk_show_menu_list() {
  if [[ ${#TK_MODULES[@]} -eq 0 ]]; then
    printf '  Aucun module disponible pour cette plateforme.\n\n'
    return 0
  fi
  local i categorie="" cat_ligne
  for i in "${!TK_MODULES[@]}"; do
    IFS=$'\t' read -r _ _ cat_ligne _ <<< "${TK_MODULES[$i]}"
    if [[ "$cat_ligne" != "$categorie" ]]; then
      categorie="$cat_ligne"
      printf '\n  %s\n' "$categorie"
    fi
    printf '  %3d. %s\n' "$((i + 1))" "$(tk_format_module "${TK_MODULES[$i]}")"
  done
  printf '\n'
}

tk_show_help() {
  printf '%s\n' 'Aide' \
    '  Numéro : lance le module correspondant dans un processus séparé.' \
    '  S      : active ou coupe la simulation (rien n est modifié, tout est journalisé).' \
    '  ?      : affiche cette aide.' \
    '  Q      : quitte en indiquant le journal d intervention de la session.' \
    '  [N1]/[N2] : niveau. [ADMIN] : droits root requis. [MODIFIE] : peut modifier le système.' ''
}

# tk_menu <racine> <simulation 0|1> : boucle du menu interactif.
tk_menu() {
  local racine="$1" simulation="$2" choix index
  while true; do
    tk_show_banner "$simulation"
    tk_show_menu_list
    printf 'Choix (numéro, S = simulation, ? = aide, Q = quitter) : '
    IFS= read -r choix || choix="Q"
    choix="${choix// /}"
    case "$choix" in
      '' ) ;;
      [sS])
        if [[ "$simulation" == "1" ]]; then simulation=0; else simulation=1; fi
        ;;
      '?') tk_show_help ;;
      [qQ])
        local journal="${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl" resume
        TK_LOG_CONSOLE=0 tk_log INFO "Fin de session TechKnife."
        if [[ -f "$journal" ]] && tk_confirm "Exporter le journal d'intervention pour le client ?"; then
          if resume="$(tk_export_intervention)"; then
            tk_log INFO "Journal d'intervention exporté : ${resume}"
          fi
        fi
        # Repli dans le dossier temporaire seulement : ouverture puis suppression proposées.
        tk_cleanup_fallback
        return 0
        ;;
      *)
        # 10# : base 10 imposée (« 010 » ne doit pas être lu en octal).
        if [[ "$choix" =~ ^[0-9]{1,6}$ ]] && ((10#$choix >= 1 && 10#$choix <= ${#TK_MODULES[@]})); then
          index=$((10#$choix - 1))
          tk_run_module "${TK_MODULES[$index]}" "$racine" "$simulation" || true
          printf 'Entrée pour revenir au menu '
          IFS= read -r _ || true
        else
          tk_log WARNING "Choix inconnu : ${choix} (? pour l'aide)"
        fi
        ;;
    esac
  done
}

main() {
  local lister=0 module="" simulation=0 racine="$TK_LAUNCH_DIR"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --list) lister=1 ;;
      --dry-run) simulation=1 ;;
      --module)
        module="${2:-}"
        [[ -z "$module" ]] && { tk_usage >&2; return 2; }
        shift
        ;;
      --root)
        racine="${2:-}"
        [[ -z "$racine" ]] && { tk_usage >&2; return 2; }
        shift
        ;;
      -h | --help) tk_usage; return 0 ;;
      *)
        printf 'Option inconnue : %s\n\n' "$1" >&2
        tk_usage >&2
        return 2
        ;;
    esac
    shift
  done

  tk_init_env "$racine" || return 1
  tk_load_modules "$racine"

  if [[ $lister -eq 1 ]]; then
    local ligne categorie id
    for ligne in "${TK_MODULES[@]}"; do
      IFS=$'\t' read -r id _ categorie _ <<< "$ligne"
      printf '%s : %s (%s)\n' "$categorie" "$(tk_format_module "$ligne")" "$id"
    done
    return 0
  fi

  if [[ -n "$module" ]]; then
    local ligne id nom
    for ligne in "${TK_MODULES[@]}"; do
      IFS=$'\t' read -r id nom _ <<< "$ligne"
      if [[ "$id" == "$module" || "$nom" == "$module" ]]; then
        tk_run_module "$ligne" "$racine" "$simulation"
        return $?
      fi
    done
    tk_log ERROR "Module introuvable : ${module} (voir --list)."
    return 1
  fi

  if ! _tk_is_interactive; then
    tk_log ERROR "Session non interactive : utilisez --list ou --module <nom>."
    return 2
  fi
  tk_menu "$racine" "$simulation"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
