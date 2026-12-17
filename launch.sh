#!/usr/bin/env bash
# TechKnife : launcher Linux. Toujours lancer avec : bash launch.sh
# (sur une clé USB en FAT32 ou exFAT, le droit d'exécution n'est pas conservé).
#
# Chaque module tourne dans un sous-processus bash : un module qui plante ne fait
# jamais tomber le launcher. Variables transmises au module : TK_SESSION_ID,
# TK_ROOT, TK_MODULE, TK_MODULE_ID, TK_DRY_RUN (1 si la simulation est active) et
# TK_QUICKSCAN (1 pendant le bilan rapide) et TK_LAUNCHER (1 : le launcher affiche
# lui-même le récapitulatif du module).
# Un module .ps1 (seulement si pwsh est installé) affiche lui-même ses vérifications ;
# son récapitulatif (D, R) n'est pas repris ici, car ses résultats sont en JSON et ce
# launcher n'exige pas de lecteur JSON. Le rapport et le journal sont bien écrits.
# Aucune couleur si la sortie n'est pas un terminal ou si NO_COLOR est défini.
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
  --quick-scan      bilan rapide : tous les diagnostics N1 en lecture seule, un seul rapport
  --dry-run         simulation : aucun module ne modifie le système
  --root <dossier>  dossier de TechKnife contenant modules/ (par défaut : celui du script)
  -h, --help        affiche cette aide

Menu : 0 = bilan rapide, numéro = lancer le module, S = simulation, ? = aide, Q = quitter.
Après un diagnostic : D = détail (pourquoi, que faire), R = ouvrir le rapport, Entrée = retour.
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

# tk_run_module <ligne> <racine> <simulation 0|1> [bilan 0|1] : lance le module,
# renvoie son code. Pendant le bilan rapide : sans rapport individuel (--report none).
tk_run_module() {
  local id nom categorie niveau plateforme admin modifie description chemin
  IFS=$'\t' read -r id nom categorie niveau plateforme admin modifie description chemin <<< "$1"
  local racine="$2" simulation="$3" bilan="${4:-0}"
  if [[ "$admin" == "true" && "$simulation" != "1" ]] && ! tk_is_root; then
    tk_log WARNING "« ${nom} » nécessite les droits root : relancez avec sudo bash launch.sh, ou activez la simulation (S)."
    return 2
  fi
  local -a commande
  if [[ "$chemin" == *.ps1 ]]; then
    commande=(pwsh -NoProfile -File "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(-DryRun)
    [[ "$bilan" == "1" ]] && commande+=(-Report None)
  else
    commande=(bash "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(--dry-run)
    [[ "$bilan" == "1" ]] && commande+=(--report none)
  fi
  # Résultats d'un lancement précédent dans la même session : remplacés par celui-ci.
  local base="${TK_LOG_DIR}/resultats-${id}-${TK_SESSION_ID}"
  rm -f -- "${base}.tsv" "${base}.rapport" "${base}.json"
  local mode=""
  [[ "$simulation" == "1" ]] && mode=" (simulation)"
  tk_log INFO "Lancement du module « ${nom} »${mode}."
  local code=0
  TK_SESSION_ID="$TK_SESSION_ID" TK_ROOT="$racine" TK_MODULE="$nom" TK_MODULE_ID="$id" \
    TK_DRY_RUN="$simulation" TK_QUICKSCAN="$bilan" TK_LAUNCHER=1 "${commande[@]}" || code=$?
  if [[ $code -eq 0 ]]; then
    tk_log SUCCESS "Module « ${nom} » terminé : code retour ${code}."
  elif [[ $code -eq 2 ]]; then
    tk_log WARNING "Module « ${nom} » terminé : code retour ${code}."
  else
    tk_log ERROR "Module « ${nom} » terminé : code retour ${code}."
  fi
  return "$code"
}

# _tk_paint <code ANSI> <texte> : texte en couleur si la console le permet.
_tk_paint() {
  if tk_color_enabled; then
    printf '\033[%sm%s\033[0m\n' "$1" "$2"
  else
    printf '%s\n' "$2"
  fi
}

# tk_host_info : système et domaine de la machine (TK_HOTE_OS, TK_HOTE_DOMAINE).
tk_host_info() {
  TK_HOTE_OS="inconnu"
  TK_HOTE_DOMAINE="aucun"
  local ligne
  if [[ -r /etc/os-release ]]; then
    while IFS= read -r ligne; do
      if [[ "$ligne" =~ ^PRETTY_NAME=\"?([^\"]*)\"?$ ]]; then
        TK_HOTE_OS="${BASH_REMATCH[1]}"
      fi
    done < /etc/os-release
  fi
  # Domaine Active Directory rejoint avec realmd (lecture de la configuration locale).
  if command -v realm >/dev/null 2>&1; then
    ligne="$(realm list --name-only 2>/dev/null | head -n 1)"
    [[ -n "$ligne" ]] && TK_HOTE_DOMAINE="$ligne"
  fi
}

# tk_show_banner <simulation 0|1> : bannière encadrée (cadre ASCII).
tk_show_banner() {
  local simulation="$1" droits="non" ligne texte largeur=60 bord
  tk_is_root && droits="oui"
  [[ -n "${TK_HOTE_OS:-}" ]] || tk_host_info
  local -a lignes=(
    "TechKnife ${TK_VERSION} - boîte à outils du technicien"
    "-"
    "Machine           : $(uname -n 2>/dev/null)"
    "Système           : ${TK_HOTE_OS}"
    "Utilisateur       : $(id -un 2>/dev/null)"
    "Domaine           : ${TK_HOTE_DOMAINE}"
    "Droits root       : ${droits}"
  )
  if [[ "$simulation" == "1" ]]; then
    lignes+=(">>> SIMULATION ACTIVE : aucune modification du système <<<")
  else
    lignes+=("Simulation        : inactive ([MODIFIE] demande confirmation)")
  fi
  lignes+=("Journaux          : ${TK_LOG_DIR}")
  [[ "$TK_IS_FALLBACK" == "1" ]] && lignes+=("(repli dans le dossier temporaire : clé en lecture seule)")
  lignes+=("Session           : ${TK_SESSION_ID}")
  for ligne in "${lignes[@]}"; do
    [[ ${#ligne} -gt $largeur ]] && largeur=${#ligne}
  done
  [[ $largeur -gt 90 ]] && largeur=90
  bord="+$(printf '%*s' "$((largeur + 4))" '' | tr ' ' '-')+"
  _tk_paint 36 "$bord"
  for ligne in "${lignes[@]}"; do
    if [[ "$ligne" == "-" ]]; then
      _tk_paint 36 "$bord"
      continue
    fi
    texte="$ligne"
    if [[ ${#texte} -gt $largeur ]]; then
      texte="${texte:0:20}...${texte: -$((largeur - 23))}"
    fi
    # Remplissage calculé en caractères (printf compte les octets des accents).
    texte="|  ${texte}$(printf '%*s' "$((largeur - ${#texte}))" '')  |"
    case "$ligne" in
      ">>> SIMULATION"*) _tk_paint 32 "$texte" ;;
      "Simulation"* | "(repli"*) _tk_paint 33 "$texte" ;;
      *) printf '%s\n' "$texte" ;;
    esac
  done
  _tk_paint 36 "$bord"
  printf '\n'
}

# tk_show_menu_list : 0 Bilan rapide, puis modules par catégorie (numéros alignés) ;
# modules [ADMIN] grisés sans les droits root.
tk_show_menu_list() {
  _tk_paint 32 "    0. Bilan rapide : toutes les vérifications N1, en lecture seule"
  if [[ ${#TK_MODULES[@]} -eq 0 ]]; then
    printf '\n  Aucun module disponible pour cette plateforme.\n\n'
    return 0
  fi
  local i categorie="" cat_ligne admin modifie texte
  for i in "${!TK_MODULES[@]}"; do
    IFS=$'\t' read -r _ _ cat_ligne _ _ admin modifie _ <<< "${TK_MODULES[$i]}"
    if [[ "$cat_ligne" != "$categorie" ]]; then
      categorie="$cat_ligne"
      printf '\n'
      _tk_paint 36 "  ${categorie}"
    fi
    texte="$(printf '%5d. %s' "$((i + 1))" "$(tk_format_module "${TK_MODULES[$i]}")")"
    if [[ "$admin" == "true" ]] && ! tk_is_root; then
      _tk_paint 90 "${texte} (droits requis)"
    elif [[ "$modifie" == "true" ]]; then
      _tk_paint 33 "$texte"
    else
      printf '%s\n' "$texte"
    fi
  done
  printf '\n'
}

# tk_results_menu <fichier .tsv> <interactif 0|1> : récapitulatif sur une ligne,
# puis D (détail), R (ouvrir le rapport) ou Entrée (retour).
tk_results_menu() {
  local fichier="$1" interactif="$2" rapport="" choix l id statut categorie constat explication conseils
  printf '\n'
  _tk_paint 36 "  Bilan : $(tk_check_summary "$fichier")"
  if [[ -r "${fichier%.tsv}.rapport" ]]; then
    rapport="$(head -n 1 "${fichier%.tsv}.rapport")"
    printf '  Rapport : %s\n' "$rapport"
  fi
  [[ "$interactif" == "1" ]] || return 0
  while true; do
    printf 'Voir le détail (D) · Ouvrir le rapport (R) · Retour (Entrée) : '
    IFS= read -r choix || return 0
    choix="${choix// /}"
    case "$choix" in
      '') return 0 ;;
      [dD])
        while IFS= read -r l; do
          IFS=$'\t' read -r id statut categorie constat explication conseils <<< "$l"
          printf '  '
          tk_check_line "$statut" "$constat"
          [[ "$statut" == "OK" ]] || tk_check_detail "$explication" "$conseils"
        done < "$fichier"
        ;;
      [rR])
        if [[ -n "$rapport" ]]; then
          _tk_open_path "$rapport"
        else
          printf '  Aucun rapport pour ce module.\n'
        fi
        ;;
    esac
  done
}

# tk_quick_scan <racine> <simulation 0|1> <interactif 0|1> : bilan rapide. Enchaîne
# les diagnostics N1 en lecture seule, puis un seul rapport et un tableau de synthèse.
tk_quick_scan() {
  local racine="$1" simulation="$2" interactif="${3:-0}" ligne id nom categorie niveau admin modifie
  local -a eligibles=() fichiers=() titres=()
  for ligne in "${TK_MODULES[@]}"; do
    IFS=$'\t' read -r _ _ categorie niveau _ admin modifie _ <<< "$ligne"
    if [[ "$categorie" == "Diagnostic" && "$niveau" == "N1" && "$admin" != "true" && "$modifie" != "true" ]]; then
      eligibles+=("$ligne")
    fi
  done
  if [[ ${#eligibles[@]} -eq 0 ]]; then
    tk_log WARNING "Bilan rapide : aucun module de diagnostic N1 disponible sur cette machine."
    return 0
  fi
  printf '\n'
  _tk_paint 36 "  Bilan rapide : ${#eligibles[@]} diagnostic(s), en lecture seule"
  local i code fichier manquants="${TK_LOG_DIR}/resultats-bilan-manquants-${TK_SESSION_ID}.tsv"
  rm -f -- "$manquants"
  for i in "${!eligibles[@]}"; do
    IFS=$'\t' read -r id nom _ <<< "${eligibles[$i]}"
    printf '  [%d/%d] %s\n' "$((i + 1))" "${#eligibles[@]}" "$nom"
    code=0
    tk_run_module "${eligibles[$i]}" "$racine" "$simulation" 1 || code=$?
    fichier="${TK_LOG_DIR}/resultats-${id}-${TK_SESSION_ID}.tsv"
    if [[ ! -s "$fichier" ]]; then
      fichier="${TK_LOG_DIR}/resultats-${id}-manquant-${TK_SESSION_ID}.tsv"
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "${id}-module" NonVerifie "Diagnostic" \
        "Le module « ${nom} » n'a pas produit de résultat (code retour ${code})." "" \
        "Relancer ce module seul depuis le menu pour voir le message|Consulter le journal technique (dossier logs)" > "$fichier"
    fi
    fichiers+=("$fichier")
    titres+=("$nom")
  done
  local commun="${TK_LOG_DIR}/resultats-bilan-rapide-${TK_SESSION_ID}.tsv" rapport
  cat "${fichiers[@]}" > "$commun"
  if rapport="$(tk_check_report "Bilan rapide" "$commun")"; then
    printf '%s\n' "$rapport" > "${commun%.tsv}.rapport"
  fi
  # Tableau de synthèse : une ligne par module.
  printf '\n  %-30s  OK  À surveiller  Critique  Non vérifiée\n' "Module"
  local ok att crit nv statut titre
  for i in "${!fichiers[@]}"; do
    ok=0 att=0 crit=0 nv=0
    while IFS=$'\t' read -r _ statut _; do
      case "$statut" in
        OK) ok=$((ok + 1)) ;;
        Attention) att=$((att + 1)) ;;
        Critique) crit=$((crit + 1)) ;;
        NonVerifie) nv=$((nv + 1)) ;;
      esac
    done < "${fichiers[$i]}"
    titre="${titres[$i]}"
    [[ ${#titre} -gt 30 ]] && titre="${titre:0:27}..."
    printf '  %s%*s%4d%14d%10d%14d\n' "$titre" "$((30 - ${#titre}))" '' "$ok" "$att" "$crit" "$nv"
  done
  tk_results_menu "$commun" "$interactif"
  return 0
}

tk_show_help() {
  printf '%s\n' 'Aide' \
    '  0      : bilan rapide, tous les diagnostics N1 en lecture seule, un seul rapport.' \
    '  Numéro : lance le module correspondant dans un processus séparé.' \
    '  Après un diagnostic : D = détail (pourquoi, que faire), R = ouvrir le rapport.' \
    '  Résultats : [ OK ] correct, [ ! ] à surveiller, [ X ] critique, [ i ] information,' \
    '              [ ? ] non vérifié (droits ou élément absent, la raison est indiquée).' \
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
    printf 'Choix (0 = bilan rapide, numéro, S = simulation, ? = aide, Q = quitter) : '
    IFS= read -r choix || choix="Q"
    choix="${choix// /}"
    case "$choix" in
      '' ) ;;
      [sS])
        if [[ "$simulation" == "1" ]]; then simulation=0; else simulation=1; fi
        ;;
      '?') tk_show_help ;;
      0) tk_quick_scan "$racine" "$simulation" 1 ;;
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
          local id_module resultats
          IFS=$'\t' read -r id_module _ <<< "${TK_MODULES[$index]}"
          resultats="${TK_LOG_DIR}/resultats-${id_module}-${TK_SESSION_ID}.tsv"
          if [[ -s "$resultats" ]]; then
            tk_results_menu "$resultats" 1
          else
            printf 'Entrée pour revenir au menu '
            IFS= read -r _ || true
          fi
        else
          tk_log WARNING "Choix inconnu : ${choix} (? pour l'aide)"
        fi
        ;;
    esac
  done
}

main() {
  local lister=0 module="" simulation=0 bilan=0 racine="$TK_LAUNCH_DIR"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --list) lister=1 ;;
      --quick-scan) bilan=1 ;;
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
        local code=0 resultats="${TK_LOG_DIR}/resultats-${id}-${TK_SESSION_ID}.tsv"
        tk_run_module "$ligne" "$racine" "$simulation" || code=$?
        [[ -s "$resultats" ]] && tk_results_menu "$resultats" 0
        return "$code"
      fi
    done
    tk_log ERROR "Module introuvable : ${module} (voir --list)."
    return 1
  fi

  if [[ $bilan -eq 1 ]]; then
    tk_quick_scan "$racine" "$simulation" 0
    return $?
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
