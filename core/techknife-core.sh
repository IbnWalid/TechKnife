#!/usr/bin/env bash
# TechKnife : cœur Bash (bibliothèque à charger avec « source »).
# Même logique que core/TechKnife.Core.psm1 : environnement, journaux, journal
# d'intervention (JSON Lines, sans jq), confirmation, simulation, en-tête .TOOLKIT.
# Bash 4+ (Debian/Ubuntu). Aucune commande n'est évaluée (pas d'eval).

TK_VERSION="0.1.0"
TK_SESSION_REGEX='^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$'
TK_ROOT_DIR="${TK_ROOT_DIR:-}"
TK_LOG_DIR="${TK_LOG_DIR:-}"
TK_REPORT_DIR="${TK_REPORT_DIR:-}"
TK_IS_FALLBACK="${TK_IS_FALLBACK:-0}"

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
tk_run() {
  local description="${1:?tk_run : description requise}"
  shift
  if [[ $# -eq 0 ]]; then
    printf '[X] tk_run : commande manquante.\n' >&2
    return 1
  fi
  local cible="${1##*/}"
  if [[ "${TK_DRY_RUN:-0}" == "1" ]]; then
    tk_log INFO "[SIMULATION] ${description} : rien n'est exécuté."
    tk_intervention "$description" "$cible" Simulation "Non exécuté (simulation)"
    return 0
  fi
  if ! tk_confirm "Confirmer : ${description} ?"; then
    tk_log INFO "Action annulée : ${description}"
    return 2
  fi
  local code=0
  "$@" || code=$?
  if [[ $code -eq 0 ]]; then
    tk_log SUCCESS "${description} : réussi."
    tk_intervention "$description" "$cible" Modification "Réussi"
  else
    tk_log ERROR "${description} : échec (code ${code})."
    tk_intervention "$description" "$cible" Modification "Échec (code ${code})"
  fi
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
