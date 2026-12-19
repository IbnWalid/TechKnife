#!/usr/bin/env bats
# Tests de tools/check.sh : sélection des étapes (utilisée par la CI).

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  SCRIPT="${RACINE}/tools/check.sh"
}

@test "étape inconnue : message clair et code 2" {
  run bash "$SCRIPT" inconnue
  [ "$status" -eq 2 ]
  [[ "$output" == *"Étape inconnue : inconnue"* ]]
}

@test "--help liste les étapes disponibles" {
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"shellcheck"* ]]
  [[ "$output" == *"pester"* ]]
  [[ "$output" == *"secrets"* ]]
}

@test "une seule étape demandée : seule cette étape apparaît au résumé" {
  run bash "$SCRIPT" shellcheck
  [ "$status" -eq 0 ]
  [[ "$output" == *"shellcheck"*"OK"* ]]
  [[ "$output" != *"===== bats ====="* ]]
}

@test "bats lancé depuis bats : refusé pour éviter une récursion" {
  TK_CHECK_BATS_EN_COURS=1 run bash "$SCRIPT" bats
  [ "$status" -eq 1 ]
  [[ "$output" == *"récursion évitée"* ]]
}
