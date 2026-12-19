#!/usr/bin/env bats
# Tests du cœur Bash de TechKnife (core/techknife-core.sh).

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  # shellcheck source=../../core/techknife-core.sh
  source "${RACINE}/core/techknife-core.sh"
  unset TK_SESSION_ID TK_FORCE TK_DRY_RUN TK_MODULE TK_DEBUG
  export TMPDIR="${BATS_TEST_TMPDIR}/tmp-sys"
  mkdir -p "$TMPDIR"
  TK_TEST_ROOT="${BATS_TEST_TMPDIR}/racine TK (test)"
  mkdir -p "$TK_TEST_ROOT"
}

# Chemin du journal d'intervention de la session courante.
journal_intervention() {
  printf '%s/intervention-%s.jsonl' "$TK_LOG_DIR" "$TK_SESSION_ID"
}

# Fixe la session (chaque test bats tourne dans son propre sous-shell).
definir_session() {
  TK_SESSION_ID="$1"
}

# --- tk_init_env -------------------------------------------------------------

@test "tk_init_env crée logs/ et reports/ et ne se replie pas" {
  tk_init_env "$TK_TEST_ROOT"
  [ -d "$TK_TEST_ROOT/logs" ]
  [ -d "$TK_TEST_ROOT/reports" ]
  [ "$TK_LOG_DIR" = "$TK_TEST_ROOT/logs" ]
  [ "$TK_REPORT_DIR" = "$TK_TEST_ROOT/reports" ]
  [ "$TK_IS_FALLBACK" = "0" ]
}

@test "tk_init_env ne laisse aucun fichier de test d'écriture" {
  tk_init_env "$TK_TEST_ROOT"
  [ -z "$(ls -A "$TK_TEST_ROOT/logs")" ]
  [ -z "$(ls -A "$TK_TEST_ROOT/reports")" ]
}

@test "tk_init_env génère un SessionId compatible FAT32" {
  tk_init_env "$TK_TEST_ROOT"
  [[ "$TK_SESSION_ID" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]]
}

@test "tk_init_env réutilise un TK_SESSION_ID bien formé et ignore un mal formé" {
  # Affectation séparée : « VAR=x fonction » restaure VAR au retour de la fonction.
  definir_session "20261213-101500-abc123"
  tk_init_env "$TK_TEST_ROOT"
  [ "$TK_SESSION_ID" = "20261213-101500-abc123" ]
  definir_session "../../etc"
  tk_init_env "$TK_TEST_ROOT"
  [[ "$TK_SESSION_ID" =~ ^[0-9]{8}-[0-9]{6}-[0-9a-f]{6}$ ]]
}

@test "tk_init_env se replie dans \${TMPDIR}/TechKnife si le dossier est sous un fichier" {
  printf 'occupé\n' > "${BATS_TEST_TMPDIR}/fichier"
  run tk_init_env "${BATS_TEST_TMPDIR}/fichier/TechKnife"
  [ "$status" -eq 0 ]
  [[ "$output" == *"repli"* ]]
  tk_init_env "${BATS_TEST_TMPDIR}/fichier/TechKnife" 2>/dev/null
  [ "$TK_IS_FALLBACK" = "1" ]
  [ "$TK_LOG_DIR" = "$TMPDIR/TechKnife-$(id -u)/logs" ]
  [ -d "$TK_LOG_DIR" ]
}

@test "tk_init_env : le repli est privé (700) et refuse un dossier piégé par un lien" {
  printf 'occupé\n' > "${BATS_TEST_TMPDIR}/fichier"
  tk_init_env "${BATS_TEST_TMPDIR}/fichier/TechKnife" 2>/dev/null
  [ "$(stat -c '%a' "$TMPDIR/TechKnife-$(id -u)")" = "700" ]
  rm -rf "$TMPDIR/TechKnife-$(id -u)"
  mkdir -p "${BATS_TEST_TMPDIR}/ailleurs"
  ln -s "${BATS_TEST_TMPDIR}/ailleurs" "$TMPDIR/TechKnife-$(id -u)"
  run tk_init_env "${BATS_TEST_TMPDIR}/fichier/TechKnife"
  [ "$status" -eq 1 ]
  [ -z "$(ls -A "${BATS_TEST_TMPDIR}/ailleurs")" ]
}

@test "tk_init_env se replie sur un vrai dossier en lecture seule (hors root)" {
  if [ "$(id -u)" -eq 0 ]; then skip "chmod sans effet pour root"; fi
  chmod 555 "$TK_TEST_ROOT"
  tk_init_env "$TK_TEST_ROOT" 2>/dev/null
  chmod 755 "$TK_TEST_ROOT"
  [ "$TK_IS_FALLBACK" = "1" ]
}

@test "tk_init_env échoue clairement si le repli est aussi impossible" {
  printf 'x\n' > "${BATS_TEST_TMPDIR}/bloque"
  TMPDIR="${BATS_TEST_TMPDIR}/bloque" run tk_init_env "${BATS_TEST_TMPDIR}/bloque/TK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"inscriptible"* ]]
}

# --- tk_log ------------------------------------------------------------------

@test "tk_log écrit dans logs/techknife-AAAAMMJJ.log avec un horodatage ISO 8601" {
  tk_init_env "$TK_TEST_ROOT"
  tk_log INFO "Démarrage du diagnostic" 2>/dev/null
  local fichier
  fichier="$TK_LOG_DIR/techknife-$(date +%Y%m%d).log"
  [ -f "$fichier" ]
  run tail -n 1 "$fichier"
  [[ "$output" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}[+-][0-9]{2}:[0-9]{2}\ \[INFO\]\ Démarrage\ du\ diagnostic$ ]]
}

@test "tk_log accepte les cinq niveaux et refuse un niveau inconnu" {
  tk_init_env "$TK_TEST_ROOT"
  for niveau in INFO WARNING ERROR SUCCESS DEBUG; do
    tk_log "$niveau" "niveau $niveau" 2>/dev/null
  done
  run grep -c 'niveau' "$TK_LOG_DIR/techknife-$(date +%Y%m%d).log"
  [ "$output" -eq 5 ]
  run tk_log BAVARD "x"
  [ "$status" -eq 1 ]
}

@test "tk_log n'affiche DEBUG que si TK_DEBUG=1" {
  tk_init_env "$TK_TEST_ROOT"
  run tk_log DEBUG "caché"
  [ -z "$output" ]
  TK_DEBUG=1 run tk_log DEBUG "visible"
  [[ "$output" == *"visible"* ]]
}

@test "tk_log ne plante pas si le fichier ne peut pas être écrit" {
  tk_init_env "$TK_TEST_ROOT"
  rm -rf "$TK_LOG_DIR"
  printf 'x\n' > "$TK_LOG_DIR"
  run tk_log ERROR "perdu"
  [ "$status" -eq 0 ]
}

# --- tk_intervention ---------------------------------------------------------

@test "tk_intervention ajoute une ligne JSON avec tous les champs, sans jq" {
  tk_init_env "$TK_TEST_ROOT"
  tk_intervention "Lecture du système" "OS" "Consultation" "OK" "Infos Linux"
  local fichier
  fichier="$(journal_intervention)"
  [ -f "$fichier" ]
  run cat "$fichier"
  [[ "$output" =~ ^\{\"horodatage\":\"[0-9]{4}-[0-9]{2}-[0-9]{2}T ]]
  [[ "$output" == *"\"machine\":\""* ]]
  [[ "$output" == *"\"utilisateur\":\""* ]]
  [[ "$output" == *'"module":"Infos Linux","action":"Lecture du système","cible":"OS","type":"Consultation","resultat":"OK"}' ]]
}

@test "tk_intervention échappe guillemets, antislash et retours à la ligne (JSON valide)" {
  tk_init_env "$TK_TEST_ROOT"
  tk_intervention $'Action "citée"\nligne 2' 'C:\Temp' "Simulation" "Non exécuté"
  run cat "$(journal_intervention)"
  [[ "$output" == *'"action":"Action \"citée\"\nligne 2","cible":"C:\\Temp"'* ]]
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1], encoding="utf-8")]' \
      "$(journal_intervention)"
  fi
}

@test "tk_intervention prend le module de TK_MODULE et refuse un type inconnu" {
  tk_init_env "$TK_TEST_ROOT"
  TK_MODULE="Module lancé" tk_intervention "a" "b" "Consultation" "c"
  run cat "$(journal_intervention)"
  [[ "$output" == *'"module":"Module lancé"'* ]]
  run tk_intervention "a" "b" "Attaque" "c"
  [ "$status" -eq 1 ]
}

# --- tk_is_root --------------------------------------------------------------

@test "tk_is_root suit l'identifiant utilisateur" {
  mkdir -p "${BATS_TEST_TMPDIR}/bin"
  printf '#!/usr/bin/env bash\necho 0\n' > "${BATS_TEST_TMPDIR}/bin/id"
  chmod +x "${BATS_TEST_TMPDIR}/bin/id"
  PATH="${BATS_TEST_TMPDIR}/bin:$PATH" run tk_is_root
  [ "$status" -eq 0 ]
  printf '#!/usr/bin/env bash\necho 1000\n' > "${BATS_TEST_TMPDIR}/bin/id"
  PATH="${BATS_TEST_TMPDIR}/bin:$PATH" run tk_is_root
  [ "$status" -eq 1 ]
}

# --- tk_confirm --------------------------------------------------------------

@test "tk_confirm accepte o, oui, y, yes (casse ignorée)" {
  # shellcheck disable=SC2317 # remplace la détection du terminal ; appelée par tk_confirm
  _tk_is_interactive() { return 0; }
  for reponse in o O oui OUI y Yes; do
    run tk_confirm "Continuer ?" <<< "$reponse"
    [ "$status" -eq 0 ]
  done
}

@test "tk_confirm refuse toute autre réponse" {
  # shellcheck disable=SC2317 # remplace la détection du terminal ; appelée par tk_confirm
  _tk_is_interactive() { return 0; }
  for reponse in n non "" ouais q; do
    run tk_confirm "Continuer ?" <<< "$reponse"
    [ "$status" -eq 1 ]
  done
}

@test "tk_confirm respecte TK_FORCE=1 et refuse en mode non interactif" {
  TK_FORCE=1 run tk_confirm "x" < /dev/null
  [ "$status" -eq 0 ]
  run tk_confirm "x" < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"non interactive"* ]]
}

# --- tk_run ------------------------------------------------------------------

@test "tk_run en simulation n'exécute rien et journalise « Simulation »" {
  tk_init_env "$TK_TEST_ROOT"
  local temoin="${BATS_TEST_TMPDIR}/temoin"
  TK_DRY_RUN=1 run tk_run "Créer le témoin" touch "$temoin"
  [ "$status" -eq 0 ]
  [ ! -e "$temoin" ]
  run cat "$(journal_intervention)"
  [[ "$output" == *'"action":"Créer le témoin"'*'"type":"Simulation"'* ]]
}

@test "tk_run exécute avec TK_FORCE=1, sans eval, et journalise « Modification »" {
  tk_init_env "$TK_TEST_ROOT"
  local temoin="${BATS_TEST_TMPDIR}/témoin ; echo piégé"
  TK_FORCE=1 run tk_run "Créer le témoin" touch "$temoin"
  [ "$status" -eq 0 ]
  [ -e "$temoin" ]
  [[ "$output" != *"piégé"$'\n'* ]]
  run cat "$(journal_intervention)"
  [[ "$output" == *'"type":"Modification","resultat":"Réussi"'* ]]
}

@test "tk_run refusé n'exécute rien (code 2)" {
  tk_init_env "$TK_TEST_ROOT"
  local temoin="${BATS_TEST_TMPDIR}/temoin"
  run tk_run "Créer le témoin" touch "$temoin" < /dev/null
  [ "$status" -eq 2 ]
  [ ! -e "$temoin" ]
}

@test "tk_run renvoie le code d'une commande en échec et le journalise" {
  tk_init_env "$TK_TEST_ROOT"
  TK_FORCE=1 run tk_run "Échec voulu" false
  [ "$status" -eq 1 ]
  run cat "$(journal_intervention)"
  [[ "$output" == *'"resultat":"Échec (code 1)"'* ]]
}

@test "tk_run : réussite partielle signalée par la fonction lancée (TK_RUN_PARTIEL), code 0, journal et résumé le disent" {
  tk_init_env "$TK_TEST_ROOT"
  reinitialiser_en_partie() { TK_RUN_PARTIEL="une clé protégée a été refusée"; return 0; }
  # Code 0 attendu : sinon bats arrête le test ici.
  TK_FORCE=1 tk_run "Réinitialiser" reinitialiser_en_partie > /dev/null 2>&1
  [ "$TK_RUN_STATUT" = "Partiel" ]
  run cat "$(journal_intervention)"
  [[ "$output" == *'"resultat":"Réussite partielle - non fait : une clé protégée a été refusée"'* ]]
  run tk_export_intervention
  run cat "$output"
  [[ "$output" == *"Attention : 1 action(s) n'ont réussi qu'en partie."* ]]
  [[ "$output" == *"Réussite partielle - non fait : une clé protégée a été refusée"* ]]
  # La variable est remise à zéro : l'action suivante n'hérite pas du statut.
  TK_FORCE=1 tk_run "Suivante" true > /dev/null 2>&1
  [ "$TK_RUN_STATUT" = "Réussi" ]
}

@test "tk_run : TK_RUN_STATUT vaut Simulé, Annulé, Réussi ou Échec" {
  tk_init_env "$TK_TEST_ROOT"
  TK_DRY_RUN=1 tk_run "a" true > /dev/null 2>&1; [ "$TK_RUN_STATUT" = "Simulé" ]
  tk_run "a" true < /dev/null > /dev/null 2>&1 || true; [ "$TK_RUN_STATUT" = "Annulé" ]
  TK_FORCE=1 tk_run "a" true > /dev/null 2>&1; [ "$TK_RUN_STATUT" = "Réussi" ]
  TK_FORCE=1 tk_run "a" false > /dev/null 2>&1 || true; [ "$TK_RUN_STATUT" = "Échec" ]
}

# --- tk_parse_header ---------------------------------------------------------

ecrire_module() {
  # ecrire_module <fichier> <fin de ligne> <lignes...>
  local fichier="$1" fin="$2"
  shift 2
  : > "$fichier"
  local ligne
  for ligne in "$@"; do
    printf '%s%s' "$ligne" "$fin" >> "$fichier"
  done
}

entete_valide() {
  printf '%s\n' '#!/usr/bin/env bash' '# .TOOLKIT' '# Name: Infos Linux' '# Category: Diagnostic' \
    '# Level: N1' '# Platform: Linux' '# RequiresAdmin: false' '# ModifiesSystem: false' \
    '# Description: Résumé du système.' '# .ENDTOOLKIT'
}

@test "tk_parse_header lit un en-tête valide (LF et CRLF)" {
  tk_init_env "$TK_TEST_ROOT"
  local -a lignes
  mapfile -t lignes < <(entete_valide)
  for fin in $'\n' $'\r\n'; do
    ecrire_module "${BATS_TEST_TMPDIR}/tk-infos.sh" "$fin" "${lignes[@]}"
    run tk_parse_header "${BATS_TEST_TMPDIR}/tk-infos.sh"
    [ "$status" -eq 0 ]
    [ "$output" = "tk-infos"$'\t'"Infos Linux"$'\t'"Diagnostic"$'\t'"N1"$'\t'"Linux"$'\t'"false"$'\t'"false"$'\t'"Résumé du système."$'\t'"${BATS_TEST_TMPDIR}/tk-infos.sh" ]
  done
}

@test "tk_parse_header refuse un en-tête incomplet, absent, tardif ou invalide" {
  tk_init_env "$TK_TEST_ROOT"
  local f="${BATS_TEST_TMPDIR}/m.sh"
  entete_valide | grep -v '^# Name' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  printf '#!/usr/bin/env bash\necho rien\n' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  { for i in $(seq 1 30); do printf '# ligne %s\n' "$i"; done; entete_valide; } > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  entete_valide | sed 's/Level: N1/Level: N9/' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  entete_valide | sed 's/Platform: Linux/Platform: MacOS/' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  entete_valide | sed 's/RequiresAdmin: false/RequiresAdmin: oui/' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 1 ]
  run tk_parse_header "${BATS_TEST_TMPDIR}/absent.sh"
  [ "$status" -eq 1 ]
}

@test "tk_parse_header : Description absente → champ « - » (les champs ne se décalent pas)" {
  tk_init_env "$TK_TEST_ROOT"
  local f="${BATS_TEST_TMPDIR}/m.sh"
  entete_valide | grep -v '^# Description' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 0 ]
  IFS=$'\t' read -r _ _ _ _ _ _ _ description chemin <<< "$output"
  [ "$description" = "-" ]
  [ "$chemin" = "$f" ]
}

@test "tk_parse_header lit un en-tête en ligne 1 d'un fichier avec BOM (.ps1)" {
  tk_init_env "$TK_TEST_ROOT"
  local f="${BATS_TEST_TMPDIR}/Module.ps1"
  { printf '\xef\xbb\xbf'; entete_valide | tail -n +2; } > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 0 ]
}

@test "tk_parse_header : par prudence, ModifiesSystem absent vaut true et Level absent N2" {
  tk_init_env "$TK_TEST_ROOT"
  local f="${BATS_TEST_TMPDIR}/m.sh"
  entete_valide | grep -v -e '^# ModifiesSystem' -e '^# Level' > "$f"
  run tk_parse_header "$f"
  [ "$status" -eq 0 ]
  IFS=$'\t' read -r _ _ _ niveau _ _ modifie _ <<< "$output"
  [ "$niveau" = "N2" ]
  [ "$modifie" = "true" ]
}

@test "tk_version lit la version dans le fichier VERSION (source unique)" {
  run tk_version
  [ "$status" -eq 0 ]
  [ "$output" = "$(tr -d '[:space:]' < "$BATS_TEST_DIRNAME/../../VERSION")" ]
}

@test "tk_read_version : fichier absent ou invalide → inconnue" {
  local racine="$BATS_TEST_TMPDIR/sans-version"
  mkdir -p "$racine"
  run tk_read_version "$racine"
  [ "$output" = "inconnue" ]
  printf 'pas une version\n' > "$racine/VERSION"
  run tk_read_version "$racine"
  [ "$output" = "inconnue" ]
  printf ' 2.3.4 \r\n' > "$racine/VERSION"
  run tk_read_version "$racine"
  [ "$output" = "2.3.4" ]
}

# --- tk_export_intervention --------------------------------------------------

@test "tk_export_intervention écrit un résumé texte en trois parties, valeurs déséchappées" {
  tk_init_env "$TK_TEST_ROOT"
  tk_intervention "Lecture" 'C:\Temp "test"' Consultation "OK" "Module A"
  tk_intervention "Écrire une note" "/tmp/note" Simulation "Simulé" "Module B"
  run tk_export_intervention
  [ "$status" -eq 0 ]
  local fichier="${TK_REPORT_DIR}/intervention-${TK_SESSION_ID}.txt"
  [ "$output" = "$fichier" ]
  run cat "$fichier"
  [[ "$output" == *"Journal d'intervention TechKnife"* ]]
  [[ "$output" == *"Ce qui a été consulté"* ]]
  [[ "$output" == *'Lecture - C:\Temp "test" - OK (Module A)'* ]]
  [[ "$output" == *"Ce qui a été modifié"*"Rien."* ]]
  [[ "$output" == *"Ce qui a été seulement simulé"*"Écrire une note - /tmp/note - Simulé (Module B)"* ]]
}

@test "tk_export_intervention sans journal : code 1 et message clair" {
  tk_init_env "$TK_TEST_ROOT"
  run tk_export_intervention
  [ "$status" -eq 1 ]
  [[ "$output" == *"introuvable"* ]]
}

# --- tk_cleanup_fallback -----------------------------------------------------

# Force un repli : le dossier TechKnife est placé sous un fichier.
initialiser_repli() {
  printf 'occupé\n' > "${BATS_TEST_TMPDIR}/fichier"
  tk_init_env "${BATS_TEST_TMPDIR}/fichier/TechKnife" 2>/dev/null
}

@test "tk_cleanup_fallback : rien à faire quand on travaille sur la clé" {
  tk_init_env "$TK_TEST_ROOT"
  TK_FORCE=1 run tk_cleanup_fallback
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -d "$TK_TEST_ROOT/logs" ]
}

@test "tk_cleanup_fallback : affiche le chemin, propose l'ouverture puis supprime après confirmation" {
  initialiser_repli
  local repli="$TK_ROOT_DIR"
  [ "$TK_IS_FALLBACK" = "1" ]
  # shellcheck disable=SC2317 # remplacements appelés par tk_cleanup_fallback
  _tk_is_interactive() { return 0; }
  # shellcheck disable=SC2317
  _tk_open_path() { printf 'OUVERT:%s\n' "$1"; }
  run tk_cleanup_fallback <<< $'o\no\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"$repli"* ]]
  [[ "$output" == *"OUVERT:${repli}"* ]]
  [ ! -e "$repli" ]
}

@test "tk_cleanup_fallback : rien n'est supprimé sans confirmation (session non interactive)" {
  initialiser_repli
  local repli="$TK_ROOT_DIR"
  run tk_cleanup_fallback < /dev/null
  [ "$status" -eq 0 ]
  [ -d "$repli/logs" ]
}

@test "tk_cleanup_fallback : refuse de supprimer un dossier qui n'est pas un repli TechKnife" {
  initialiser_repli
  mkdir -p "${BATS_TEST_TMPDIR}/autre"
  TK_ROOT_DIR="${BATS_TEST_TMPDIR}/autre"
  TK_FORCE=1 run tk_cleanup_fallback
  [ -d "${BATS_TEST_TMPDIR}/autre" ]
  [[ "$output" == *"refusée"* ]]
}
