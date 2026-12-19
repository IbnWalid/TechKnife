#!/usr/bin/env bash
# TechKnife : launcher Linux. Toujours lancer avec : bash launch.sh
# (sur une clé USB en FAT32 ou exFAT, le droit d'exécution n'est pas conservé).
#
# Chaque module tourne dans un sous-processus bash : un module qui plante ne fait
# jamais tomber le launcher. Variables transmises au module : TK_SESSION_ID,
# TK_ROOT, TK_MODULE, TK_MODULE_ID, TK_DRY_RUN (1 si la simulation est active) et
# TK_QUICKSCAN (1 pendant le bilan rapide) et TK_LAUNCHER (1 : le launcher affiche
# lui-même le récapitulatif du module), TK_ONLY_CHECK (seule vérification à refaire).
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
Après un diagnostic : D = détail (pourquoi, que faire), R = ouvrir le rapport,
C = corriger un point (simulation, confirmation, revérification), Entrée = retour.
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
    # Les corrections viennent après les autres catégories : on diagnostique d'abord.
    mapfile -t TK_MODULES < <(
      printf '%s\n' "${lignes[@]}" | awk -F'\t' '$3 != "Correction"' | LC_ALL=C sort -f -t $'\t' -k3,3 -k2,2
      printf '%s\n' "${lignes[@]}" | awk -F'\t' '$3 == "Correction"' | LC_ALL=C sort -f -t $'\t' -k2,2
    )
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

# tk_run_module <ligne> <racine> <simulation 0|1> [bilan 0|1] [id] : lance le module,
# renvoie son code. Pendant le bilan rapide : sans rapport individuel (--report none).
# [id] : ne refait que cette vérification ; résultats écrits sous « <module>-verification »,
# sans remplacer ceux du diagnostic complet.
tk_run_module() {
  local id nom categorie niveau plateforme admin modifie description chemin
  IFS=$'\t' read -r id nom categorie niveau plateforme admin modifie description chemin <<< "$1"
  local racine="$2" simulation="$3" bilan="${4:-0}" seule="${5:-}"
  if [[ "$admin" == "true" && "$simulation" != "1" ]] && ! tk_is_root; then
    tk_log WARNING "« ${nom} » nécessite les droits root : relancez avec sudo bash launch.sh, ou activez la simulation (S)."
    return 2
  fi
  local -a commande
  if [[ "$chemin" == *.ps1 ]]; then
    commande=(pwsh -NoProfile -File "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(-DryRun)
    [[ "$bilan" == "1" || -n "$seule" ]] && commande+=(-Report None)
  else
    commande=(bash "$chemin")
    [[ "$simulation" == "1" ]] && commande+=(--dry-run)
    [[ "$bilan" == "1" || -n "$seule" ]] && commande+=(--report none)
  fi
  [[ -n "$seule" ]] && id+="-verification"
  # Résultats d'un lancement précédent dans la même session : remplacés par celui-ci.
  local base="${TK_LOG_DIR}/resultats-${id}-${TK_SESSION_ID}"
  rm -f -- "${base}.tsv" "${base}.rapport" "${base}.json"
  local mode=""
  [[ "$simulation" == "1" ]] && mode=" (simulation)"
  tk_log INFO "Lancement du module « ${nom} »${mode}."
  local code=0
  TK_SESSION_ID="$TK_SESSION_ID" TK_ROOT="$racine" TK_MODULE="$nom" TK_MODULE_ID="$id" \
    TK_DRY_RUN="$simulation" TK_QUICKSCAN="$bilan" TK_LAUNCHER=1 \
    TK_ONLY_CHECK="$seule" "${commande[@]}" || code=$?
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

# tk_module_line <id> : ligne de TK_MODULES d'un module ; code 1 s'il est absent.
tk_module_line() {
  local ligne
  for ligne in "${TK_MODULES[@]}"; do
    if [[ "${ligne%%$'\t'*}" == "$1" ]]; then
      printf '%s\n' "$ligne"
      return 0
    fi
  done
  return 1
}

# tk_correctable <fichier .tsv> : lignes non OK dont la correction existe sur cette
# machine et est déclarée « ModifiesSystem: true ».
tk_correctable() {
  local l module modifie
  while IFS= read -r l; do
    _tk_champs "$l"
    [[ "${TK_CHAMPS[1]:-OK}" != "OK" && -n "${TK_CHAMPS[6]:-}" ]] || continue
    module="$(tk_module_line "${TK_CHAMPS[6]}")" || continue
    IFS=$'\t' read -r _ _ _ _ _ _ modifie _ <<< "$module"
    [[ "$modifie" == "true" ]] && printf '%s\n' "$l"
  done < "$1"
  return 0
}

# tk_correct <fichier .tsv> <racine> <simulation 0|1> : corrige un point au choix.
# 1. simulation du module de correction ; 2. application : le module demande lui-même
# la confirmation (jamais de --force transmis) ; 3. revérification du seul point
# concerné, avant / après. Les deux états sont inscrits au journal d'intervention.
tk_correct() {
  local fichier="$1" racine="$2" simulation="$3" choix i code=0
  local -a points=()
  mapfile -t points < <(tk_correctable "$fichier")
  if [[ ${#points[@]} -eq 0 ]]; then
    printf '  Aucune correction disponible pour ces points.\n'
    return 0
  fi
  printf '\n'
  _tk_paint 36 "  Corrections disponibles"
  for i in "${!points[@]}"; do
    _tk_champs "${points[$i]}"
    printf '%5d. ' "$((i + 1))"
    tk_check_line "${TK_CHAMPS[1]}" "${TK_CHAMPS[3]}"
    printf '              Correction : %s\n' "$(tk_format_module "$(tk_module_line "${TK_CHAMPS[6]}")")"
  done
  printf 'Numéro du point à corriger (Entrée = aucun) : '
  IFS= read -r choix || return 0
  choix="${choix// /}"
  if [[ ! "$choix" =~ ^[0-9]{1,6}$ ]] || ((10#$choix < 1 || 10#$choix > ${#points[@]})); then
    return 0
  fi
  _tk_champs "${points[$((10#$choix - 1))]}"
  local id="${TK_CHAMPS[0]}" statut="${TK_CHAMPS[1]}" constat="${TK_CHAMPS[3]}" origine="${TK_CHAMPS[7]:-}"
  local correction nom admin
  correction="$(tk_module_line "${TK_CHAMPS[6]}")" || return 0
  IFS=$'\t' read -r _ nom _ _ _ admin _ <<< "$correction"

  printf '\n'
  _tk_paint 36 "  Étape 1 sur 3 : simulation (rien n'est modifié)"
  tk_run_module "$correction" "$racine" 1 || code=$?
  if [[ $code -ne 0 ]]; then
    printf "  La correction ne peut pas s'appliquer ici (voir le message ci-dessus). Rien n'a été modifié.\n"
    return 0
  fi
  if [[ "$simulation" == "1" ]]; then
    printf '  Simulation active : correction non appliquée. Touche S du menu pour couper la simulation.\n'
    return 0
  fi
  if [[ "$admin" == "true" ]] && ! tk_is_root; then
    printf '  Pour appliquer cette correction, relancez avec : sudo bash launch.sh\n'
    return 0
  fi

  printf '\n'
  _tk_paint 36 "  Étape 2 sur 3 : application (le module demande votre confirmation avant d'agir)"
  tk_intervention "État avant correction : ${id}" "$id" Consultation "${statut} - ${constat}" "$nom" || true
  tk_run_module "$correction" "$racine" 0 || code=$?
  if [[ $code -eq 2 ]]; then
    printf '  Correction non appliquée.\n'
    return 0
  fi

  local ligne_origine nouveau
  ligne_origine="$(tk_module_line "$origine")" || return 0
  printf '\n'
  _tk_paint 36 "  Étape 3 sur 3 : revérification"
  tk_confirm "Refaire la vérification « ${id} » ?" || return 0
  tk_run_module "$ligne_origine" "$racine" 0 0 "$id" || true
  nouveau="$(head -n 1 "${TK_LOG_DIR}/resultats-${origine}-verification-${TK_SESSION_ID}.tsv" 2>/dev/null)"
  if [[ -z "$nouveau" ]]; then
    printf "  La revérification n'a pas donné de résultat : relancez le diagnostic.\n"
    return 0
  fi
  _tk_champs "$nouveau"
  tk_intervention "État après correction : ${id}" "$id" Consultation "${TK_CHAMPS[1]} - ${TK_CHAMPS[3]}" "$nom" || true
  printf '  Avant : %s\n' "$(tk_check_line "$statut" "$constat")"
  printf '  Après : %s\n' "$(tk_check_line "${TK_CHAMPS[1]}" "${TK_CHAMPS[3]}")"
  # Met à jour la ligne du point dans les résultats affichés (même point, même module).
  local l temporaire="${fichier}.nouveau"
  while IFS= read -r l; do
    _tk_champs "$l"
    if [[ "${TK_CHAMPS[0]}" == "$id" && "${TK_CHAMPS[7]:-}" == "$origine" ]]; then
      printf '%s\t%s\n' "${nouveau%$'\t'*}" "$origine"
    else
      printf '%s\n' "$l"
    fi
  done < "$fichier" > "$temporaire" && mv -- "$temporaire" "$fichier"
  return 0
}

# tk_reverify_after <ligne du module> <racine> <simulation 0|1> <code retour> : après une
# correction lancée seule (hors touche C), propose de refaire les vérifications qu'elle
# traite (core/liens-corrections.tsv, généré avec le catalogue) et affiche leur état après.
# Rien en simulation, si la correction n'a pas été appliquée (code 2) ou sans lien.
tk_reverify_after() {
  local id nom modifie racine="$2" simulation="$3" code="$4"
  IFS=$'\t' read -r id nom _ _ _ _ modifie _ <<< "$1"
  [[ "$modifie" == "true" && "$simulation" != "1" && "$code" != "2" ]] || return 0
  local liens="${racine}/core/liens-corrections.tsv" correction module verif libelle
  [[ -f "$liens" ]] || return 0
  local -a modules=() ids=() noms=()
  while IFS=$'\t' read -r correction module verif libelle; do
    [[ "$correction" == "$id" && -n "$verif" ]] || continue
    tk_module_line "$module" > /dev/null || continue
    modules+=("$module")
    ids+=("$verif")
    noms+=("$libelle")
  done < "$liens"
  [[ ${#ids[@]} -gt 0 ]] || return 0
  local liste
  liste="$(printf '%s\n' "${noms[@]}" | awk '!vu[$0]++' | paste -sd ',' - | sed 's/,/, /g')"
  printf '\n'
  tk_confirm "Revérifier les points que traite « ${nom} » (${liste}) ?" || return 0
  local m i seules resultats l
  local -a distincts=()
  mapfile -t distincts < <(printf '%s\n' "${modules[@]}" | awk '!vu[$0]++')
  for m in "${distincts[@]}"; do
    seules=""
    for i in "${!modules[@]}"; do
      [[ "${modules[$i]}" == "$m" ]] && seules+="${seules:+,}${ids[$i]}"
    done
    tk_run_module "$(tk_module_line "$m")" "$racine" 0 0 "$seules" > /dev/null || true
    resultats="${TK_LOG_DIR}/resultats-${m}-verification-${TK_SESSION_ID}.tsv"
    if [[ ! -s "$resultats" ]]; then
      printf "  La revérification n'a pas donné de résultat : relancez le diagnostic.\n"
      continue
    fi
    while IFS= read -r l; do
      _tk_champs "$l"
      for i in "${!ids[@]}"; do
        [[ "${modules[$i]}" == "$m" && "${ids[$i]}" == "${TK_CHAMPS[0]}" ]] || continue
        tk_intervention "État après correction : ${noms[$i]}" "${TK_CHAMPS[0]}" Consultation "${TK_CHAMPS[1]} - ${TK_CHAMPS[3]}" "$nom" || true
        printf '  Après : %s\n' "$(tk_check_line "${TK_CHAMPS[1]}" "${TK_CHAMPS[3]}")"
      done
    done < "$resultats"
  done
  return 0
}

# tk_results_menu <fichier .tsv> <interactif 0|1> [racine] [simulation 0|1] : récapitulatif
# sur une ligne, puis D (détail), R (ouvrir le rapport), C (corriger) ou Entrée (retour).
# C n'est affiché que si un point non OK a un module de correction sur cette machine.
tk_results_menu() {
  local fichier="$1" interactif="$2" racine="${3:-$TK_LAUNCH_DIR}" simulation="${4:-0}"
  local rapport="" choix l proposer
  printf '\n'
  _tk_paint 36 "  Bilan : $(tk_check_summary "$fichier")"
  if [[ -r "${fichier%.tsv}.rapport" ]]; then
    rapport="$(head -n 1 "${fichier%.tsv}.rapport")"
    printf '  Rapport : %s\n' "$rapport"
  fi
  [[ "$interactif" == "1" ]] || return 0
  while true; do
    proposer=""
    [[ -n "$(tk_correctable "$fichier")" ]] && proposer=" · Corriger (C)"
    printf 'Voir le détail (D) · Ouvrir le rapport (R)%s · Retour (Entrée) : ' "$proposer"
    IFS= read -r choix || return 0
    choix="${choix// /}"
    case "$choix" in
      '') return 0 ;;
      [dD])
        while IFS= read -r l; do
          _tk_champs "$l"
          printf '  '
          tk_check_line "${TK_CHAMPS[1]:-}" "${TK_CHAMPS[3]:-}"
          [[ "${TK_CHAMPS[1]:-}" == "OK" ]] || tk_check_detail "${TK_CHAMPS[4]:-}" "${TK_CHAMPS[5]:-}"
        done < "$fichier"
        ;;
      [cC]) tk_correct "$fichier" "$racine" "$simulation" ;;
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
  tk_results_menu "$commun" "$interactif" "$racine" "$simulation"
  return 0
}

tk_show_help() {
  printf '%s\n' 'Aide' \
    '  0      : bilan rapide, tous les diagnostics N1 en lecture seule, un seul rapport.' \
    '  Numéro : lance le module correspondant dans un processus séparé.' \
    '  Après un diagnostic : D = détail (pourquoi, que faire), R = ouvrir le rapport,' \
    '           C = corriger un point (simulation, puis confirmation, puis revérification).' \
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
          local code_module=0
          tk_run_module "${TK_MODULES[$index]}" "$racine" "$simulation" || code_module=$?
          tk_reverify_after "${TK_MODULES[$index]}" "$racine" "$simulation" "$code_module"
          local id_module resultats
          IFS=$'\t' read -r id_module _ <<< "${TK_MODULES[$index]}"
          resultats="${TK_LOG_DIR}/resultats-${id_module}-${TK_SESSION_ID}.tsv"
          if [[ -s "$resultats" ]]; then
            tk_results_menu "$resultats" 1 "$racine" "$simulation"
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
        tk_reverify_after "$ligne" "$racine" "$simulation" "$code"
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
