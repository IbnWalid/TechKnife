#!/usr/bin/env bats
# Tests de l'outillage qualité côté Bash : shellcheck et sa configuration.
# tests/fixtures/fautif.sh est volontairement fautif.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  FIXTURES="${RACINE}/tests/fixtures"
}

@test "shellcheck détecte une variable non quotée (SC2086)" {
  run shellcheck "${FIXTURES}/fautif.sh"
  [ "$status" -ne 0 ]
  [[ "$output" == *"SC2086"* ]]
}

@test "shellcheck accepte un script conforme" {
  propre="${BATS_TEST_TMPDIR}/propre.sh"
  cat > "$propre" <<'SCRIPT'
#!/usr/bin/env bash
dossier="$1"
ls -- "$dossier"
SCRIPT
  run shellcheck "$propre"
  [ "$status" -eq 0 ]
}

@test ".shellcheckrc existe et n'exclut aucune règle globalement" {
  [ -f "${RACINE}/.shellcheckrc" ]
  run grep -E '^[[:space:]]*disable=' "${RACINE}/.shellcheckrc"
  [ "$status" -ne 0 ]
}
