#!/usr/bin/env bats
# Tests du launcher Linux (launch.sh) sur des modules de test.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  LAUNCH="${RACINE}/launch.sh"
  RACINE_TK="${BATS_TEST_TMPDIR}/racine TK (test)"
  local dossier="${RACINE_TK}/modules/tests"
  mkdir -p "$dossier"
  unset TK_SESSION_ID TK_DRY_RUN TK_FORCE

  entete() {
    # entete <nom> <plateforme> <admin> <modifie>
    printf '%s\n' '#!/usr/bin/env bash' '# .TOOLKIT' "# Name: $1" '# Category: Tests' '# Level: N1' \
      "# Platform: $2" "# RequiresAdmin: $3" "# ModifiesSystem: $4" '# Description: Module de test.' '# .ENDTOOLKIT'
  }
  { entete "Module OK" Linux false false
    cat <<'MODULE'
echo "MODULE-OK ARGS=$* SESSION=${TK_SESSION_ID} ENVDRY=${TK_DRY_RUN} MODULE=${TK_MODULE}"
exit 0
MODULE
  } > "$dossier/ok.sh"
  { entete "Module qui plante" All false false; printf '%s\n' 'set -e' 'false' 'echo jamais'; } > "$dossier/plante.sh"
  { entete "Module code 3" Linux false false; printf '%s\n' 'exit 3'; } > "$dossier/sortie.sh"
  { entete "Module admin" Linux true true; printf '%s\n' 'echo MODULE-ADMIN'; } > "$dossier/admin.sh"
  { entete "Module Windows" Windows false false; printf '%s\n' 'echo WINDOWS'; } > "$dossier/windows.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'echo sans en-tete' > "$dossier/sans-entete.sh"
}

@test "--help décrit l'usage avec « bash launch.sh »" {
  run bash "$LAUNCH" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"bash launch.sh"* ]]
  [[ "$output" == *"--dry-run"* ]]
}

@test "une option inconnue donne le code 2" {
  run bash "$LAUNCH" --inconnue
  [ "$status" -eq 2 ]
}

@test "--list affiche les modules Linux par catégorie, avec niveau et marqueurs" {
  run bash "$LAUNCH" --root "$RACINE_TK" --list
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tests : [N1] Module OK (ok)"* ]]
  [[ "$output" == *"Module admin [ADMIN] [MODIFIE]"* ]]
  [[ "$output" == *"Module qui plante"* ]]
  [[ "$output" != *"Module Windows"* ]]
  [[ "$output" != *"sans-entete"* ]]
}

@test "--module lance le module dans un sous-processus bash avec la session" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module ok
  [ "$status" -eq 0 ]
  [[ "$output" =~ MODULE-OK\ ARGS=\ SESSION=[0-9]{8}-[0-9]{6}-[0-9a-f]{6}\ ENVDRY=0\ MODULE=Module\ OK ]]
}

@test "--module accepte le nom affiché" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module "Module OK"
  [[ "$output" == *"MODULE-OK"* ]]
}

@test "--dry-run transmet --dry-run et TK_DRY_RUN=1" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module ok --dry-run
  [[ "$output" == *"MODULE-OK ARGS=--dry-run"*"ENVDRY=1"* ]]
}

@test "un module qui plante ne fait pas tomber le launcher, qui affiche le code retour" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module plante
  [ "$status" -eq 1 ]
  [[ "$output" == *"Module qui plante"*"code retour 1"* ]]
  [[ "$output" != *"jamais"* ]]
}

@test "un module qui fait exit 3 : code retour 3" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module sortie
  [ "$status" -eq 3 ]
  [[ "$output" == *"code retour 3"* ]]
}

@test "un module inconnu donne un message clair et le code 1" {
  run bash "$LAUNCH" --root "$RACINE_TK" --module inexistant
  [ "$status" -eq 1 ]
  [[ "$output" == *"introuvable"* ]]
}

@test "un module [ADMIN] est refusé sans root (code 2), accepté en simulation" {
  if [ "$(id -u)" -eq 0 ]; then skip "exécuté en root"; fi
  run bash "$LAUNCH" --root "$RACINE_TK" --module admin
  [ "$status" -eq 2 ]
  [[ "$output" != *"MODULE-ADMIN"* ]]
  run bash "$LAUNCH" --root "$RACINE_TK" --module admin --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"MODULE-ADMIN"* ]]
}

@test "sans terminal et sans --list/--module : code 2" {
  run bash "$LAUNCH" --root "$RACINE_TK" < /dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"non interactive"* ]]
}

@test "menu : S active la simulation, 1 lance un module, le launcher continue, Q quitte" {
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317 # remplace la détection du terminal ; appelée par le menu
  _tk_is_interactive() { return 0; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  run tk_menu "$RACINE_TK" 0 <<< $'S\n4\n\n3\n\nQ\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Simulation : ACTIVE"* ]]
  [[ "$output" == *"code retour 1"* ]]
  [[ "$output" == *"MODULE-OK ARGS=--dry-run"* ]]
}

@test "menu : un numéro avec un zéro devant est lu en base 10" {
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317 # remplace la détection du terminal ; appelée par le menu
  _tk_is_interactive() { return 0; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  run tk_menu "$RACINE_TK" 0 <<< $'03\n\n08\nQ\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"MODULE-OK"* ]]
  [[ "$output" == *"Choix inconnu : 08"* ]]
}

@test "un module sans Description se lance quand même" {
  printf '%s\n' '#!/usr/bin/env bash' '# .TOOLKIT' '# Name: Sans description' '# Category: Tests' \
    '# Level: N1' '# Platform: Linux' '# RequiresAdmin: false' '# ModifiesSystem: false' '# .ENDTOOLKIT' \
    'echo SANS-DESCRIPTION' > "${RACINE_TK}/modules/tests/sans-description.sh"
  run bash "$LAUNCH" --root "$RACINE_TK" --module sans-description
  [ "$status" -eq 0 ]
  [[ "$output" == *"SANS-DESCRIPTION"* ]]
}

@test "menu : Q propose l'export lisible du journal d'intervention puis le nettoyage du repli" {
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317 # remplacements appelés par le menu
  _tk_is_interactive() { return 0; }
  # shellcheck disable=SC2317
  tk_cleanup_fallback() { echo "NETTOYAGE-APPELE"; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  tk_intervention "Lecture" "test" Consultation "OK"
  run tk_menu "$RACINE_TK" 0 <<< $'Q\no\n'
  [ "$status" -eq 0 ]
  [ -f "${TK_REPORT_DIR}/intervention-${TK_SESSION_ID}.txt" ]
  [[ "$output" == *"NETTOYAGE-APPELE"* ]]
}
