#!/usr/bin/env bats
# Tests du modèle de module Bash (templates/module-template.sh), copié dans une
# arborescence TechKnife factice comme le ferait un contributeur.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  RACINE_TK="${BATS_TEST_TMPDIR}/tk"
  mkdir -p "${RACINE_TK}/modules/exemple"
  cp -r "${RACINE}/core" "${RACINE}/config" "${RACINE_TK}/"
  COPIE="${RACINE_TK}/modules/exemple/module-template.sh"
  cp "${RACINE}/templates/module-template.sh" "$COPIE"
  unset TK_ROOT TK_SESSION_ID TK_DRY_RUN TK_FORCE
}

@test "le modèle a un en-tête .TOOLKIT valide" {
  # shellcheck source=../../core/techknife-core.sh
  source "${RACINE}/core/techknife-core.sh"
  run tk_parse_header "${RACINE}/templates/module-template.sh"
  [ "$status" -eq 0 ]
}

@test "--help renvoie 0" {
  run bash "$COPIE" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
}

@test "--dry-run : rien n'est modifié, entrées Consultation et Simulation" {
  run bash "$COPIE" --dry-run < /dev/null
  [ "$status" -eq 0 ]
  [ -z "$(find "${RACINE_TK}/reports" -name 'note-*')" ]
  run cat "${RACINE_TK}"/logs/intervention-*.jsonl
  [[ "$output" == *'"type":"Consultation"'* ]]
  [[ "$output" == *'"type":"Simulation"'* ]]
  [[ "$output" != *'"type":"Modification"'* ]]
}

@test "sans terminal ni --force : action refusée (code 2)" {
  run bash "$COPIE" < /dev/null
  [ "$status" -eq 2 ]
  [ -z "$(find "${RACINE_TK}/reports" -name 'note-*')" ]
}

@test "--force : exécute l'action d'exemple" {
  run bash "$COPIE" --force < /dev/null
  [ "$status" -eq 0 ]
  [ -n "$(find "${RACINE_TK}/reports" -name 'note-*')" ]
}
