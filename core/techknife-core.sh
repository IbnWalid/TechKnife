#!/usr/bin/env bash
# TechKnife : cœur Bash (bibliothèque à charger avec « source »).
# Même logique que core/TechKnife.Core.psm1 : environnement, journaux, journal
# d'intervention (JSON Lines, sans jq), confirmation, simulation, en-tête .TOOLKIT.
# Bash 4+ (Debian/Ubuntu). Aucune commande n'est évaluée (pas d'eval).

# Lit la version dans <racine>/VERSION (source unique) ; « inconnue » si absente ou invalide.
tk_read_version() {
  local fichier="$1/VERSION" texte=""
  if [[ -f "$fichier" ]]; then
    texte="$(tr -d '[:space:]' < "$fichier")"
  fi
  if [[ "$texte" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf '%s\n' "$texte"
  else
    printf 'inconnue\n'
  fi
}

TK_VERSION="$(tk_read_version "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)")"
TK_SESSION_REGEX='^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$'
TK_ROOT_DIR="${TK_ROOT_DIR:-}"
TK_LOG_DIR="${TK_LOG_DIR:-}"
TK_REPORT_DIR="${TK_REPORT_DIR:-}"
TK_IS_FALLBACK="${TK_IS_FALLBACK:-0}"
# Dossier du cœur (pour trouver config/ quel que soit le dossier courant).
TK_CORE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"

# tk_version : affiche la version de TechKnife.
tk_version() {
  printf '%s\n' "$TK_VERSION"
}

# ---------------------------------------------------------------------------
# Environnement
# ---------------------------------------------------------------------------

# _tk_prepare_dirs <base> : crée logs/ et reports/ et vérifie l'écriture
# (fichier sonde aussitôt supprimé). Code 0 si inscriptible.
_tk_prepare_dirs() {
  local base="$1" nom dossier sonde
  for nom in logs reports; do
    dossier="${base}/${nom}"
    mkdir -p -- "$dossier" 2>/dev/null || return 1
    sonde="${dossier}/.tk-sonde-$$-${RANDOM}.tmp"
    if ! : > "$sonde" 2>/dev/null; then
      return 1
    fi
    rm -f -- "$sonde"
  done
  return 0
}

# _tk_new_session_id : horodatage + 6 caractères hexadécimaux aléatoires.
_tk_new_session_id() {
  local alea
  alea="$(od -An -N3 -tx1 /dev/urandom 2>/dev/null | tr -d ' \n')"
  if [[ ! "$alea" =~ ^[0-9a-f]{6}$ ]]; then
    alea="$(printf '%06x' "$(( (RANDOM << 9 ^ RANDOM) & 0xFFFFFF ))")"
  fi
  printf '%s-%s' "$(date +%Y%m%d-%H%M%S)" "$alea"
}

# _tk_private_fallback <dossier> : crée ou vérifie un dossier de repli privé
# (700, appartenant à l'utilisateur, pas un lien symbolique). Code 1 sinon.
_tk_private_fallback() {
  local dossier="$1"
  if [[ -L "$dossier" ]]; then
    printf '[X] Repli refusé : %s est un lien symbolique.\n' "$dossier" >&2
    return 1
  fi
  if [[ ! -d "$dossier" ]]; then
    mkdir -m 700 -- "$dossier" 2>/dev/null || return 1
  fi
  if [[ ! -O "$dossier" ]]; then
    printf '[X] Repli refusé : %s appartient à un autre utilisateur.\n' "$dossier" >&2
    return 1
  fi
  chmod 700 -- "$dossier" 2>/dev/null || return 1
}

# tk_init_env <dossier TechKnife> : prépare logs/ et reports/.
# Si le dossier n'est pas inscriptible (clé USB verrouillée), se replie dans un
# dossier privé ${TMPDIR:-/tmp}/TechKnife-<uid> (700) et le signale. Renseigne TK_ROOT_DIR, TK_LOG_DIR,
# TK_REPORT_DIR, TK_IS_FALLBACK et TK_SESSION_ID (repris s'il est bien formé).
tk_init_env() {
  local racine="${1:?tk_init_env : dossier de TechKnife requis}"
  local repli
  repli="${TMPDIR:-/tmp}/TechKnife-$(id -u 2>/dev/null || printf 'inconnu')"

  TK_IS_FALLBACK=0
  if ! _tk_prepare_dirs "$racine"; then
    if ! _tk_private_fallback "$repli" || ! _tk_prepare_dirs "$repli"; then
      printf '[X] Aucun dossier inscriptible : ni %s ni le repli %s.\n' "$racine" "$repli" >&2
      return 1
    fi
    printf '[!] Dossier TechKnife non inscriptible (%s) : repli dans %s.\n' "$racine" "$repli" >&2
    racine="$repli"
    TK_IS_FALLBACK=1
  fi

  TK_ROOT_DIR="$racine"
  TK_LOG_DIR="${racine}/logs"
  TK_REPORT_DIR="${racine}/reports"
  if [[ ! "${TK_SESSION_ID:-}" =~ $TK_SESSION_REGEX ]]; then
    TK_SESSION_ID="$(_tk_new_session_id)"
  fi
  export TK_SESSION_ID
  return 0
}

# ---------------------------------------------------------------------------
# Journaux
# ---------------------------------------------------------------------------

_tk_timestamp() {
  date +%Y-%m-%dT%H:%M:%S.%3N%:z
}

# tk_log <INFO|WARNING|ERROR|SUCCESS|DEBUG> <message...>
# Écrit dans logs/techknife-AAAAMMJJ.log et affiche sur la sortie d'erreur
# (DEBUG seulement si TK_DEBUG=1, rien si TK_LOG_CONSOLE=0). Ne plante jamais.
tk_log() {
  local niveau="${1^^}"
  shift || true
  local message="$*" prefixe
  case "$niveau" in
    INFO) prefixe='[i]' ;;
    WARNING) prefixe='[!]' ;;
    ERROR) prefixe='[X]' ;;
    SUCCESS) prefixe='[OK]' ;;
    DEBUG) prefixe='[.]' ;;
    *)
      printf '[X] tk_log : niveau inconnu « %s ».\n' "$niveau" >&2
      return 1
      ;;
  esac
  if [[ -n "$TK_LOG_DIR" ]]; then
    printf '%s [%s] %s\n' "$(_tk_timestamp)" "$niveau" "$message" \
      >> "${TK_LOG_DIR}/techknife-$(date +%Y%m%d).log" 2>/dev/null || true
  fi
  if [[ "${TK_LOG_CONSOLE:-1}" == "0" ]]; then
    return 0
  fi
  if [[ "$niveau" == "DEBUG" && "${TK_DEBUG:-0}" != "1" ]]; then
    return 0
  fi
  printf '%s %s\n' "$prefixe" "$message" >&2
  return 0
}

# _tk_json_escape <texte> : échappe une chaîne pour JSON (sans jq).
_tk_json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  # Autres caractères de contrôle : supprimés (aucun intérêt dans un journal lisible).
  printf '%s' "$s" | tr -d '\000-\010\013\014\016-\037'
}

# tk_intervention <action> <cible> <Consultation|Modification|Simulation> <résultat> [module]
# Ajoute une ligne JSON dans logs/intervention-<SessionId>.jsonl.
tk_intervention() {
  local action="${1:-}" cible="${2:-}" type="${3:-}" resultat="${4:-}"
  local module="${5:-${TK_MODULE:-TechKnife}}"
  case "$type" in
    Consultation | Modification | Simulation) ;;
    *)
      printf '[X] tk_intervention : type inconnu « %s » (Consultation, Modification ou Simulation).\n' "$type" >&2
      return 1
      ;;
  esac
  if [[ -z "$TK_LOG_DIR" || -z "${TK_SESSION_ID:-}" ]]; then
    printf '[!] Journal d intervention indisponible : appelez tk_init_env.\n' >&2
    return 1
  fi
  local machine utilisateur ligne
  machine="$(uname -n 2>/dev/null || printf '%s' "${HOSTNAME:-inconnue}")"
  utilisateur="$(id -un 2>/dev/null || printf '%s' "${USER:-inconnu}")"
  ligne="{\"horodatage\":\"$(_tk_timestamp)\""
  ligne+=",\"machine\":\"$(_tk_json_escape "$machine")\""
  ligne+=",\"utilisateur\":\"$(_tk_json_escape "$utilisateur")\""
  ligne+=",\"module\":\"$(_tk_json_escape "$module")\""
  ligne+=",\"action\":\"$(_tk_json_escape "$action")\""
  ligne+=",\"cible\":\"$(_tk_json_escape "$cible")\""
  ligne+=",\"type\":\"${type}\""
  ligne+=",\"resultat\":\"$(_tk_json_escape "$resultat")\"}"
  if ! printf '%s\n' "$ligne" >> "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl" 2>/dev/null; then
    printf '[!] Journal d intervention non écrit (%s).\n' "$TK_LOG_DIR" >&2
  fi
  return 0
}

# ---------------------------------------------------------------------------
# Droits, confirmation et simulation
# ---------------------------------------------------------------------------

# tk_is_root : code 0 si l'utilisateur courant est root.
tk_is_root() {
  [[ "$(id -u 2>/dev/null)" == "0" ]]
}

# _tk_is_interactive : code 0 si l'entrée standard est un terminal (remplaçable en test).
_tk_is_interactive() {
  [[ -t 0 ]]
}

# tk_confirm <message> : code 0 si o, oui, y ou yes (casse ignorée).
# TK_FORCE=1 confirme sans demander ; en mode non interactif, refuse sans attendre.
tk_confirm() {
  local message="${1:-Confirmer ?}" reponse=""
  if [[ "${TK_FORCE:-0}" == "1" ]]; then
    return 0
  fi
  if ! _tk_is_interactive; then
    tk_log WARNING "Confirmation impossible (session non interactive) : action refusée. ${message}"
    return 1
  fi
  printf '%s (o/N) ' "$message" >&2
  IFS= read -r reponse || reponse=""
  reponse="${reponse,,}"
  reponse="${reponse// /}"
  case "$reponse" in
    o | oui | y | yes) return 0 ;;
    *) return 1 ;;
  esac
}

# tk_run <description> <commande> [arguments...]
# TK_DRY_RUN=1 : n'exécute rien, journalise « Simulation ». Sinon : confirmation
# (code 2 si refus), exécution directe de "$@" (sans eval), journal « Modification ».
# Réussite partielle : une fonction lancée par tk_run met dans TK_RUN_PARTIEL ce qu'elle
# n'a pas pu faire ; tk_run renvoie 0 et journalise « Réussite partielle - non fait : … ».
# TK_RUN_STATUT vaut ensuite Simulé, Annulé, Réussi, Partiel ou Échec.
# shellcheck disable=SC2034 # TK_RUN_STATUT est lu par les modules, pas dans ce fichier.
tk_run() {
  local description="${1:?tk_run : description requise}"
  shift
  if [[ $# -eq 0 ]]; then
    printf '[X] tk_run : commande manquante.\n' >&2
    return 1
  fi
  local cible="${1##*/}"
  TK_RUN_PARTIEL=""
  if [[ "${TK_DRY_RUN:-0}" == "1" ]]; then
    TK_RUN_STATUT="Simulé"
    tk_log INFO "[SIMULATION] ${description} : rien n'est exécuté."
    tk_intervention "$description" "$cible" Simulation "Non exécuté (simulation)"
    return 0
  fi
  if ! tk_confirm "Confirmer : ${description} ?"; then
    TK_RUN_STATUT="Annulé"
    tk_log INFO "Action annulée : ${description}"
    return 2
  fi
  local code=0
  "$@" || code=$?
  TK_RUN_STATUT="Réussi"
  if [[ $code -eq 0 && -n "${TK_RUN_PARTIEL:-}" ]]; then
    TK_RUN_STATUT="Partiel"
    tk_log WARNING "${description} : réussite partielle - non fait : ${TK_RUN_PARTIEL}."
    tk_intervention "$description" "$cible" Modification "Réussite partielle - non fait : ${TK_RUN_PARTIEL}"
  elif [[ $code -eq 0 ]]; then
    tk_log SUCCESS "${description} : réussi."
    tk_intervention "$description" "$cible" Modification "Réussi"
  else
    TK_RUN_STATUT="Échec"
    tk_log ERROR "${description} : échec (code ${code})."
    tk_intervention "$description" "$cible" Modification "Échec (code ${code})"
  fi
  TK_RUN_PARTIEL=""
  return "$code"
}

# ---------------------------------------------------------------------------
# En-tête .TOOLKIT
# ---------------------------------------------------------------------------

# tk_parse_header <fichier> : lit l'en-tête .TOOLKIT (30 premières lignes, hors
# bloc de commentaire PowerShell). Affiche une ligne séparée par des tabulations :
# id, nom, catégorie, niveau, plateforme, requires_admin, modifies_system,
# description (« - » si absente : un champ vide décalerait la lecture), chemin. Code 1 (avertissement au journal) si absent ou invalide.
tk_parse_header() {
  local fichier="${1:-}"
  local -A champs=()
  local ligne debut=0 fin=0 dans_bloc=0 n=0 cle valeur

  _tk_rejeter() {
    TK_LOG_CONSOLE=0 tk_log WARNING "Module ignoré (${fichier}) : $1"
    return 1
  }

  if [[ ! -r "$fichier" || ! -f "$fichier" ]]; then
    _tk_rejeter "fichier illisible"
    return 1
  fi
  while IFS= read -r ligne || [[ -n "$ligne" ]]; do
    n=$((n + 1))
    if [[ $n -gt 30 ]]; then
      break
    fi
    ligne="${ligne%$'\r'}"
    # BOM UTF-8 (obligatoire pour les .ps1) en tête de la première ligne.
    [[ $n -eq 1 ]] && ligne="${ligne#$'\xef\xbb\xbf'}"
    ligne="${ligne#"${ligne%%[![:space:]]*}"}"
    if [[ $dans_bloc -eq 1 ]]; then
      [[ "$ligne" == *'#>'* ]] && dans_bloc=0
      continue
    fi
    if [[ "$ligne" == '<#'* ]]; then
      [[ "${ligne:2}" != *'#>'* ]] && dans_bloc=1
      continue
    fi
    if [[ $debut -eq 0 ]]; then
      [[ "$ligne" =~ ^#[[:space:]]*\.TOOLKIT[[:space:]]*$ ]] && debut=1
      continue
    fi
    if [[ "$ligne" =~ ^#[[:space:]]*\.ENDTOOLKIT[[:space:]]*$ ]]; then
      fin=1
      break
    fi
    if [[ "$ligne" =~ ^#[[:space:]]*([A-Za-z]+)[[:space:]]*:[[:space:]]*(.*)$ ]]; then
      cle="${BASH_REMATCH[1]}"
      valeur="${BASH_REMATCH[2]}"
      valeur="${valeur%"${valeur##*[![:space:]]}"}"
      champs["$cle"]="$valeur"
    fi
  done < "$fichier"

  if [[ $debut -eq 0 || $fin -eq 0 ]]; then
    _tk_rejeter "en-tête .TOOLKIT absent des 30 premières lignes"
    return 1
  fi
  for cle in Name Category Platform; do
    if [[ -z "${champs[$cle]:-}" ]]; then
      _tk_rejeter "champ obligatoire manquant : ${cle}"
      return 1
    fi
  done

  local niveau="${champs[Level]:-N2}"
  niveau="${niveau^^}"
  if [[ "$niveau" != "N1" && "$niveau" != "N2" ]]; then
    _tk_rejeter "Level invalide : ${champs[Level]} (attendu N1 ou N2)"
    return 1
  fi
  local plateforme="${champs[Platform]}"
  case "$plateforme" in
    Windows | Linux | All) ;;
    *)
      _tk_rejeter "Platform invalide : ${plateforme} (attendu Windows, Linux ou All)"
      return 1
      ;;
  esac
  local admin="${champs[RequiresAdmin]:-false}" modifie="${champs[ModifiesSystem]:-true}"
  admin="${admin,,}"
  modifie="${modifie,,}"
  for valeur in "$admin" "$modifie"; do
    if [[ "$valeur" != "true" && "$valeur" != "false" ]]; then
      _tk_rejeter "RequiresAdmin ou ModifiesSystem invalide : ${valeur} (attendu true ou false)"
      return 1
    fi
  done

  local id="${fichier##*/}"
  id="${id%.*}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "${champs[Name]}" "${champs[Category]}" \
    "$niveau" "$plateforme" "$admin" "$modifie" "${champs[Description]:--}" "$fichier"
}

# _tk_json_field <ligne JSON> <nom> : valeur texte d'un champ d'une ligne écrite par
# tk_intervention (format connu, sans jq), déséchappée. Vide si absent.
_tk_json_field() {
  local ligne="$1" nom="$2" brut="" sortie="" i c
  local motif="\"${nom}\":\"((\\\\.|[^\"\\\\])*)\""
  if [[ "$ligne" =~ $motif ]]; then
    brut="${BASH_REMATCH[1]}"
  fi
  for ((i = 0; i < ${#brut}; i++)); do
    c="${brut:i:1}"
    if [[ "$c" == "\\" && $((i + 1)) -lt ${#brut} ]]; then
      i=$((i + 1))
      case "${brut:i:1}" in
        n) c=$'\n' ;;
        r) c=$'\r' ;;
        t) c=$'\t' ;;
        *) c="${brut:i:1}" ;;
      esac
    fi
    sortie+="$c"
  done
  printf '%s' "$sortie"
}

# tk_export_intervention : résumé texte lisible du journal d'intervention de la session
# (reports/intervention-<session>.txt), en trois parties comme sous Windows.
# Affiche le chemin du fichier créé. Code 1 si le journal est introuvable.
tk_export_intervention() {
  local source="${TK_LOG_DIR:-}/intervention-${TK_SESSION_ID:-}.jsonl"
  if [[ -z "${TK_LOG_DIR:-}" || ! -f "$source" ]]; then
    printf "[X] Journal d'intervention introuvable : %s\n" "$source" >&2
    return 1
  fi
  local sortie="${TK_REPORT_DIR}/intervention-${TK_SESSION_ID}.txt"
  local -a lignes=()
  mapfile -t lignes < "$source"
  local machine="" utilisateur=""
  if [[ ${#lignes[@]} -gt 0 ]]; then
    machine="$(_tk_json_field "${lignes[0]}" machine)"
    utilisateur="$(_tk_json_field "${lignes[0]}" utilisateur)"
  fi
  local type titre ligne horodatage n partielles=0
  for ligne in "${lignes[@]}"; do
    [[ "$(_tk_json_field "$ligne" type)" == "Modification" && "$(_tk_json_field "$ligne" resultat)" == "Réussite partielle"* ]] &&
      partielles=$((partielles + 1))
  done
  {
    printf "Journal d'intervention TechKnife\n"
    printf 'Machine : %s - Utilisateur : %s\n' "$machine" "$utilisateur"
    printf 'Session : %s - Résumé établi le %s\n' "$TK_SESSION_ID" "$(date '+%d/%m/%Y %H:%M')"
    for type in Consultation Modification Simulation; do
      case "$type" in
        Consultation) titre="Ce qui a été consulté" ;;
        Modification) titre="Ce qui a été modifié" ;;
        Simulation) titre="Ce qui a été seulement simulé" ;;
      esac
      printf '\n%s\n%s\n' "$titre" "$(printf '%*s' "${#titre}" '' | tr ' ' '-')"
      if [[ "$type" == "Modification" && $partielles -gt 0 ]]; then
        printf "Attention : %d action(s) n'ont réussi qu'en partie. Ce qui n'a pas été fait est indiqué après « non fait ».\n" "$partielles"
      fi
      n=0
      for ligne in "${lignes[@]}"; do
        [[ "$(_tk_json_field "$ligne" type)" == "$type" ]] || continue
        horodatage="$(_tk_json_field "$ligne" horodatage)"
        printf -- '- %s : %s - %s - %s (%s)\n' "${horodatage:11:8}" "$(_tk_json_field "$ligne" action)" \
          "$(_tk_json_field "$ligne" cible)" "$(_tk_json_field "$ligne" resultat)" "$(_tk_json_field "$ligne" module)"
        n=$((n + 1))
      done
      if [[ $n -eq 0 ]]; then
        printf 'Rien.\n'
      fi
    done
  } > "$sortie" || return 1
  printf '%s\n' "$sortie"
}

# _tk_open_path <chemin> : ouvre un dossier ou un rapport avec l'application par
# défaut (xdg-open en session graphique), sinon affiche seulement son chemin.
_tk_open_path() {
  local dossier="$1"
  if command -v xdg-open >/dev/null 2>&1 && [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
    xdg-open "$dossier" >/dev/null 2>&1 &
    return 0
  fi
  printf 'Ouvrez ce fichier ou ce dossier : %s\n' "$dossier"
}

# tk_cleanup_fallback : fin de session. Uniquement en cas de repli dans le dossier
# temporaire : affiche le chemin, propose d'ouvrir le dossier pour copier les rapports,
# puis propose sa suppression (avec confirmation). Rien n'est supprimé sur la clé.
tk_cleanup_fallback() {
  if [[ "${TK_IS_FALLBACK:-0}" != "1" ]]; then
    return 0
  fi
  local dossier="${TK_ROOT_DIR:-}"
  printf 'Journaux et rapports de cette session : %s (dossier temporaire, la clé était en lecture seule).\n' "$dossier"
  if tk_confirm "Ouvrir ce dossier pour copier les rapports ?"; then
    _tk_open_path "$dossier"
  fi
  # Garde-fous : seulement un dossier TechKnife-<uid> directement sous le dossier temporaire.
  local parent nom
  parent="$(cd -- "${TMPDIR:-/tmp}" 2>/dev/null && pwd -P)"
  nom="${dossier##*/}"
  if [[ -z "$dossier" || -L "$dossier" || ! -d "$dossier" || "${dossier%/*}" != "$parent" ||
    ! "$nom" =~ ^TechKnife-([0-9]+|inconnu)$ ]]; then
    printf "[!] Suppression refusée : %s n'est pas un dossier de repli TechKnife.\n" "$dossier" >&2
    return 0
  fi
  if tk_confirm "Supprimer ce dossier et tout son contenu (${dossier}) ?"; then
    rm -rf -- "${dossier:?}"
    printf 'Dossier de repli supprimé : %s\n' "$dossier"
  fi
  return 0
}

# --- Moteur de vérifications (constat, explication, conseil) -----------------
# Même format que le moteur PowerShell : statuts OK, Info, Attention, Critique,
# NonVerifie ; pastilles ASCII ; résultats dans logs/resultats-<module>-<session>.tsv
# (une ligne par vérification : id, statut, catégorie, constat, explication, conseils
# séparés par « | », module de correction ou vide, module d'origine).

# tk_seuil <nom> [défaut] : lit un seuil de config/seuils.conf (NOM=entier, sans
# source ni eval). Code 1 si le seuil est absent et sans valeur par défaut.
tk_seuil() {
  local nom="${1:?tk_seuil : nom requis}" defaut="${2:-}" fichier ligne
  fichier="${TK_CORE_DIR}/../config/seuils.conf"
  if [[ -r "$fichier" ]]; then
    while IFS= read -r ligne || [[ -n "$ligne" ]]; do
      ligne="${ligne%$'\r'}"
      if [[ "$ligne" =~ ^[[:space:]]*([A-Za-z0-9]+)=([0-9]+)[[:space:]]*$ && "${BASH_REMATCH[1]}" == "$nom" ]]; then
        printf '%s\n' "${BASH_REMATCH[2]}"
        return 0
      fi
    done < "$fichier"
  fi
  if [[ -n "$defaut" ]]; then
    printf '%s\n' "$defaut"
    return 0
  fi
  printf '[X] Seuil inconnu : %s (à ajouter dans config/seuils.conf et config/seuils.psd1).\n' "$nom" >&2
  return 1
}

# tk_color_enabled : code 0 si la sortie standard est un terminal et NO_COLOR absent.
tk_color_enabled() {
  [[ -z "${NO_COLOR:-}" && -t 1 ]]
}

# _tk_check_pastille <statut> : pastille ASCII et code couleur ANSI.
_tk_check_pastille() {
  case "$1" in
    OK) printf '[ OK ]\t32' ;;
    Info) printf '[ i ]\t36' ;;
    Attention) printf '[ ! ]\t33' ;;
    Critique) printf '[ X ]\t31' ;;
    NonVerifie) printf '[ ? ]\t90' ;;
    *) return 1 ;;
  esac
}

# tk_check_line <statut> <constat> : ligne de console, pastille alignée sur 6 caractères.
tk_check_line() {
  local statut="$1" constat="$2" info pastille couleur
  info="$(_tk_check_pastille "$statut")" || return 1
  pastille="${info%%$'\t'*}"
  couleur="${info##*$'\t'}"
  if tk_color_enabled; then
    printf '\033[%sm%-6s\033[0m %s\n' "$couleur" "$pastille" "$constat"
  else
    printf '%-6s %s\n' "$pastille" "$constat"
  fi
}

# tk_check_detail <explication> <conseils séparés par |> : lignes de détail.
tk_check_detail() {
  local explication="$1" conseils="$2" retrait="       " n=0 conseil
  local -a etapes=()
  if [[ -n "$explication" ]]; then
    printf '%sPourquoi : %s\n' "$retrait" "$explication"
  fi
  IFS='|' read -r -a etapes <<< "$conseils"
  for conseil in "${etapes[@]}"; do
    conseil="${conseil#"${conseil%%[![:space:]]*}"}"
    conseil="${conseil%"${conseil##*[![:space:]]}"}"
    [[ -n "$conseil" ]] || continue
    n=$((n + 1))
    printf '%s%d. %s\n' "$retrait" "$n" "$conseil"
  done
}

# tk_check_file : chemin du fichier de résultats du module courant.
tk_check_file() {
  printf '%s/resultats-%s-%s.tsv\n' "$TK_LOG_DIR" "${TK_MODULE_ID:-${TK_CHECK_MODULE_ID:-module}}" "$TK_SESSION_ID"
}

# _tk_tsv <texte> : texte sur une ligne, sans tabulation (champ TSV).
_tk_tsv() {
  local t="$1"
  t="${t//$'\t'/ }"
  t="${t//$'\r'/ }"
  t="${t//$'\n'/ }"
  printf '%s' "$t"
}

# _tk_champs <ligne TSV> : découpe une ligne de résultats dans le tableau TK_CHAMPS.
# La tabulation est d'abord remplacée : « read » fusionnerait sinon les champs vides.
_tk_champs() {
  TK_CHAMPS=()
  IFS=$'\x1f' read -r -a TK_CHAMPS <<< "${1//$'\t'/$'\x1f'}"
}

# tk_check <id> <statut> <constat> <explication> <conseils> [catégorie] [correction]
# Enregistre une vérification, l'inscrit au journal d'intervention (Consultation)
# et affiche sa ligne. Catégorie par défaut : TK_CHECK_CATEGORY, sinon « Général ».
# Correction : identifiant du module de correction, proposé par le launcher (touche C).
# TK_ONLY_CHECK=<id>[,<id>…] : seules ces vérifications sont retenues (revérification).
tk_check() {
  local id="${1:-}" statut="${2:-}" constat="${3:-}" explication="${4:-}" conseils="${5:-}"
  local categorie="${6:-${TK_CHECK_CATEGORY:-Général}}" correction="${7:-}"
  if [[ -z "$id" || -z "$constat" ]] || ! _tk_check_pastille "$statut" > /dev/null; then
    printf '[X] tk_check : id, statut (OK, Info, Attention, Critique, NonVerifie) et constat requis.\n' >&2
    return 1
  fi
  if [[ -n "${TK_ONLY_CHECK:-}" && ",${TK_ONLY_CHECK// /}," != *",${id},"* ]]; then
    return 0
  fi
  if [[ -n "${TK_LOG_DIR:-}" && -n "${TK_SESSION_ID:-}" ]]; then
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(_tk_tsv "$id")" "$statut" "$(_tk_tsv "$categorie")" "$(_tk_tsv "$constat")" \
      "$(_tk_tsv "$explication")" "$(_tk_tsv "$conseils")" "$(_tk_tsv "$correction")" \
      "$(_tk_tsv "${TK_MODULE_ID:-${TK_CHECK_MODULE_ID:-module}}")" >> "$(tk_check_file)" 2>/dev/null || true
    tk_intervention "Vérification : ${id}" "$id" Consultation "${statut} - ${constat}" || true
  fi
  # Pendant un bilan rapide, seul le récapitulatif du module s'affiche.
  if [[ "${TK_QUICKSCAN:-0}" != "1" ]]; then
    printf '  '
    tk_check_line "$statut" "$constat"
  fi
}

# tk_progress <n> <total> <libellé> : compteur simple « [n/total] libellé » sur la
# sortie d'erreur, seulement dans un terminal et hors bilan rapide.
tk_progress() {
  if [[ -t 2 && "${TK_QUICKSCAN:-0}" != "1" ]]; then
    printf '  [%s/%s] %s\n' "$1" "$2" "$3" >&2
  fi
}

# tk_diagnostic_begin <titre> : début d'un module de diagnostic (efface les résultats
# d'un lancement précédent dans la même session, affiche le titre).
tk_diagnostic_begin() {
  local fichier
  fichier="$(tk_check_file)"
  rm -f -- "$fichier" "${fichier%.tsv}.rapport"
  if [[ "${TK_QUICKSCAN:-0}" != "1" ]]; then
    printf '\n  %s\n' "$1"
  fi
}

# tk_diagnostic_end <titre> [txt|none] : fin d'un module de diagnostic. Écrit le
# rapport texte (sauf none ou bilan rapide), mémorise son chemin pour le launcher
# (logs/resultats-<module>-<session>.rapport) et affiche le récapitulatif.
tk_diagnostic_end() {
  local titre="$1" format="${2:-txt}" fichier rapport
  fichier="$(tk_check_file)"
  if [[ "${TK_QUICKSCAN:-0}" == "1" ]]; then
    printf '  %s : %s\n' "$titre" "$(tk_check_summary "$fichier")"
    return 0
  fi
  # Lancé par le launcher (TK_LAUNCHER=1) : c'est lui qui affiche le récapitulatif.
  local seul=1
  [[ "${TK_LAUNCHER:-0}" == "1" ]] && seul=0
  [[ $seul -eq 1 ]] && printf '\n  Bilan : %s\n' "$(tk_check_summary "$fichier")"
  if [[ "$format" == "txt" ]] && rapport="$(tk_check_report "$titre" "$fichier")"; then
    printf '%s\n' "$rapport" > "${fichier%.tsv}.rapport"
    [[ $seul -eq 1 ]] && printf '  Rapport : %s\n' "$rapport"
  fi
  return 0
}

# tk_check_summary [fichier] : « 12 OK · 2 à surveiller · 1 critique · 1 non vérifiée ».
tk_check_summary() {
  local fichier="${1:-$(tk_check_file)}" ok=0 att=0 crit=0 nv=0 info=0 statut _
  if [[ -r "$fichier" ]]; then
    while IFS=$'\t' read -r _ statut _; do
      case "$statut" in
        OK) ok=$((ok + 1)) ;;
        Attention) att=$((att + 1)) ;;
        Critique) crit=$((crit + 1)) ;;
        NonVerifie) nv=$((nv + 1)) ;;
        Info) info=$((info + 1)) ;;
      esac
    done < "$fichier"
  fi
  local s_crit="critique" s_nv="vérifiée"
  [[ $crit -gt 1 ]] && s_crit="critiques"
  [[ $nv -gt 1 ]] && s_nv="vérifiées"
  printf '%d OK · %d à surveiller · %d %s · %d non %s' "$ok" "$att" "$crit" "$s_crit" "$nv" "$s_nv"
  if [[ $info -gt 0 ]]; then
    printf ' · %d info' "$info"
  fi
  printf '\n'
}

# _tk_executive_summary <total> <critiques> <à surveiller> <non vérifiées> : phrase pour le dirigeant.
_tk_executive_summary() {
  local total="$1" crit="$2" att="$3" nv="$4" phrase s
  if [[ $crit -eq 0 && $att -eq 0 ]]; then
    phrase="Sur ${total} points vérifiés, aucun point critique ni à surveiller."
  else
    local -a morceaux=()
    if [[ $crit -gt 0 ]]; then
      s=""; [[ $crit -gt 1 ]] && s="s"
      morceaux+=("${crit} point${s} critique${s}")
    fi
    if [[ $att -gt 0 ]]; then
      s=""; [[ $att -gt 1 ]] && s="s"
      morceaux+=("${att} point${s} à surveiller")
    fi
    if [[ ${#morceaux[@]} -eq 2 ]]; then
      phrase="Sur ${total} points vérifiés : ${morceaux[0]} et ${morceaux[1]}."
    else
      phrase="Sur ${total} points vérifiés : ${morceaux[0]}."
    fi
    [[ $crit -gt 0 ]] && phrase+=" Les points critiques demandent une action rapide."
  fi
  [[ $nv -gt 0 ]] && phrase+=" ${nv} point(s) n'ont pas pu être vérifiés."
  printf '%s\n' "$phrase"
}

# _tk_slug <titre> : nom de fichier FAT32 (minuscules, sans accents, tirets).
_tk_slug() {
  local t="${1,,}" a
  local -A accents=([à]=a [â]=a [ä]=a [é]=e [è]=e [ê]=e [ë]=e [î]=i [ï]=i [ô]=o [ö]=o [ù]=u [û]=u [ü]=u [ç]=c [œ]=oe [æ]=ae)
  for a in "${!accents[@]}"; do
    t="${t//"$a"/"${accents[$a]}"}"
  done
  t="$(printf '%s' "$t" | LC_ALL=C sed -e 's/[^a-z0-9]\{1,\}/-/g' -e 's/^-//' -e 's/-$//')"
  printf '%s\n' "${t:-rapport}"
}

# tk_check_report <titre> [fichier de résultats...] : rapport texte des vérifications
# (résumé pour le dirigeant, points critiques, points à surveiller, détail).
# Affiche le chemin du rapport. Plusieurs fichiers : un seul rapport (bilan rapide).
tk_check_report() {
  local titre="${1:?tk_check_report : titre requis}"
  shift
  local -a fichiers=("$@")
  [[ ${#fichiers[@]} -eq 0 ]] && fichiers=("$(tk_check_file)")
  local -a lignes=()
  local f l
  for f in "${fichiers[@]}"; do
    [[ -r "$f" ]] || continue
    while IFS= read -r l; do
      [[ -n "$l" ]] && lignes+=("$l")
    done < "$f"
  done
  local total=${#lignes[@]} crit=0 att=0 nv=0 id statut categorie constat explication conseils
  for l in "${lignes[@]}"; do
    IFS=$'\t' read -r id statut _ <<< "$l"
    case "$statut" in
      Critique) crit=$((crit + 1)) ;;
      Attention) att=$((att + 1)) ;;
      NonVerifie) nv=$((nv + 1)) ;;
    esac
  done
  local rapport
  rapport="${TK_REPORT_DIR}/rapport-$(_tk_slug "$titre")-${TK_SESSION_ID}.txt"
  {
    printf '%s\n' "$titre"
    printf '%*s\n' "${#titre}" '' | tr ' ' '='
    printf 'Machine : %s - Date : %s - TechKnife %s - Session : %s\n' "$(uname -n 2>/dev/null)" \
      "$(date '+%d/%m/%Y %H:%M')" "$TK_VERSION" "$TK_SESSION_ID"
    printf 'Bilan : %s.\n\n' "$(cat "${fichiers[@]}" 2>/dev/null | tk_check_summary /dev/stdin)"
    printf 'Résumé : %s\n' "$(_tk_executive_summary "$total" "$crit" "$att" "$nv")"
    local groupe titre_groupe
    for groupe in Critique Attention; do
      titre_groupe="POINTS CRITIQUES"
      [[ "$groupe" == "Attention" ]] && titre_groupe="POINTS À SURVEILLER"
      [[ "$groupe" == "Critique" && $crit -eq 0 ]] && continue
      [[ "$groupe" == "Attention" && $att -eq 0 ]] && continue
      printf '\n%s\n' "$titre_groupe"
      for l in "${lignes[@]}"; do
        _tk_champs "$l"
        statut="${TK_CHAMPS[1]:-}" categorie="${TK_CHAMPS[2]:-}" constat="${TK_CHAMPS[3]:-}"
        explication="${TK_CHAMPS[4]:-}" conseils="${TK_CHAMPS[5]:-}"
        [[ "$statut" == "$groupe" ]] || continue
        printf '\n%s (%s)\n' "$(NO_COLOR=1 tk_check_line "$statut" "$constat")" "$categorie"
        tk_check_detail "$explication" "$conseils" | sed 's/^     //'
      done
    done
    printf '\nDÉTAIL DES VÉRIFICATIONS\n'
    for l in "${lignes[@]}"; do
      _tk_champs "$l"
      statut="${TK_CHAMPS[1]:-}" categorie="${TK_CHAMPS[2]:-}" constat="${TK_CHAMPS[3]:-}"
      printf '  %s (%s)\n' "$(NO_COLOR=1 tk_check_line "$statut" "$constat")" "$categorie"
    done
    printf "\nJournal d'intervention : intervention-%s.jsonl (dossier logs).\n" "$TK_SESSION_ID"
  } > "$rapport" || return 1
  printf '%s\n' "$rapport"
}

# --- Corrections (modules « ModifiesSystem: true ») ----------------------------
# Déroulé commun (docs/decisions.md, DEC-021) : prérequis (tk_require_root), plan affiché
# avec l'impact de chaque étape (tk_plan), confirmation unique (tk_plan_confirm), chaque
# action par tk_run (journal d'intervention), mesure avant / après (tk_free_bytes, tk_size).

# tk_size <octets> : taille lisible en français (« 4,2 Go », « 512 Mo »).
tk_size() {
  LC_ALL=C awk -v o="${1:-0}" 'BEGIN {
    u = "Ko"; v = o / 1024
    if (o >= 1073741824) { u = "Go"; v = o / 1073741824 } else if (o >= 1048576) { u = "Mo"; v = o / 1048576 }
    s = sprintf("%.1f", v); sub(/\.0$/, "", s); sub(/\./, ",", s); print s " " u
  }'
}

# tk_free_bytes <chemin> : octets libres du système de fichiers qui contient ce chemin.
tk_free_bytes() {
  df -P -B1 -- "$1" 2>/dev/null | awk 'NR == 2 { print $4 }'
}

# tk_require_root : code 2 sans droits root ; en simulation, simple avertissement (code 0).
tk_require_root() {
  tk_is_root && return 0
  if [[ "${TK_DRY_RUN:-0}" == "1" ]]; then
    tk_log WARNING "Pour appliquer cette correction, il faudra la relancer avec sudo."
    return 0
  fi
  tk_log WARNING "Droits root requis : relancez avec « sudo bash launch.sh »."
  return 2
}

# tk_plan <titre> <retour en arrière> <étape[|impact]>... : affiche ce qui va être fait.
tk_plan() {
  local titre="$1" retour="$2" etape n=0
  shift 2
  [[ "${TK_DRY_RUN:-0}" == "1" ]] && titre+=" - SIMULATION, rien ne sera modifié"
  printf '\n  %s\n  Ce qui va être fait :\n' "$titre"
  for etape in "$@"; do
    n=$((n + 1))
    printf '    %d. %s\n' "$n" "${etape%%|*}"
    [[ "$etape" == *"|"* ]] && printf '       Impact : %s\n' "${etape#*|}"
  done
  [[ -n "$retour" ]] && printf '  Retour en arrière : %s\n' "$retour"
  printf '\n'
  return 0
}

# tk_plan_confirm <titre> : une seule confirmation pour tout le plan (aucune en simulation).
# Acceptée : TK_FORCE=1, pour que tk_run ne repose pas la question à chaque étape.
# Refusée : code 2, rien n'est modifié.
tk_plan_confirm() {
  [[ "${TK_DRY_RUN:-0}" == "1" ]] && return 0
  if tk_confirm "Appliquer « $1 » ?"; then
    TK_FORCE=1
    return 0
  fi
  tk_log INFO "Correction annulée : rien n'a été modifié."
  return 2
}

# tk_remediation_report <titre> <ligne>... : rapport texte d'une correction ; affiche son chemin.
tk_remediation_report() {
  local titre="$1" fichier
  shift
  [[ "${TK_DRY_RUN:-0}" == "1" ]] && titre="Simulation : ${titre}"
  fichier="${TK_REPORT_DIR}/rapport-$(_tk_slug "$titre")-${TK_SESSION_ID}.txt"
  {
    printf '%s\n' "$titre" "Machine : $(hostname 2>/dev/null) - $(date '+%d/%m/%Y %H:%M') - TechKnife $(tk_version) - session ${TK_SESSION_ID}" ""
    printf '%s\n' "$@"
    printf '\nJournal d'"'"'intervention : %s\n' "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
  } > "$fichier" && tk_log INFO "Rapport : ${fichier}"
}
