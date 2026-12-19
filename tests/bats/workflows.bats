#!/usr/bin/env bats
# Règles de sécurité des workflows GitHub Actions (CI et publication).

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  CI="${RACINE}/.github/workflows/ci.yml"
  RELEASE="${RACINE}/.github/workflows/release.yml"
}

@test "toutes les actions sont épinglées par SHA complet, avec la version en commentaire" {
  run grep -hE '^\s*(- )?uses: ' "$CI" "$RELEASE"
  [ "$status" -eq 0 ]
  local ligne
  for ligne in "${lines[@]}"; do
    # Exception : appel du workflow local (./.github/workflows/ci.yml).
    [[ "$ligne" == *"uses: ./"* ]] && continue
    [[ "$ligne" =~ uses:\ [a-z0-9._-]+/[a-z0-9._/-]+@[0-9a-f]{40}\ \#\ v[0-9]+ ]] || {
      echo "Action non épinglée : $ligne"
      return 1
    }
  done
}

@test "publication : aucun droit par défaut, écriture seulement dans le job publier" {
  grep -qE '^permissions: \{\}$' "$RELEASE"
  # Les droits d'écriture n'apparaissent qu'après la ligne du job « publier ».
  local debut_publier
  debut_publier="$(grep -nE '^  publier:$' "$RELEASE" | cut -d: -f1)"
  [ -n "$debut_publier" ]
  run awk -v debut="$debut_publier" 'NR < debut && /: write$/ { print NR": "$0 }' "$RELEASE"
  [ -z "$output" ]
  run grep -cE ': write$' "$RELEASE"
  [ "$output" -eq 3 ]
}

@test "publication : brouillon seulement, tag vérifié, attestation de provenance" {
  grep -q -- '--draft' "$RELEASE"
  grep -q -- '--verify-tag' "$RELEASE"
  grep -q 'actions/attest-build-provenance@' "$RELEASE"
  run grep -E -- '--draft=false|gh release edit|--latest' "$RELEASE"
  [ "$status" -ne 0 ]
}

@test "publication : refait toutes les vérifications de la CI avant le paquet" {
  grep -q 'uses: ./.github/workflows/ci.yml' "$RELEASE"
  grep -q 'workflow_call:' "$CI"
  grep -qE '^    needs: verifier$' "$RELEASE"
}

@test "CI : scan des secrets sur l'historique complet, avec le binaire épinglé de tools/secrets.sh" {
  run awk '/^  secrets:$/,/^  lint-shell:$/' "$CI"
  [[ "$output" == *"fetch-depth: 0"* ]]
  [[ "$output" == *"bash tools/secrets.sh --install"* ]]
  [[ "$output" == *"bash tools/check.sh secrets"* ]]
  [[ "$output" != *"gitleaks/gitleaks-action"* ]]
}

@test "aucun checkout ne conserve les identifiants" {
  local n_checkout n_persist
  n_checkout="$(grep -c 'actions/checkout@' "$CI" "$RELEASE" | awk -F: '{s += $2} END {print s}')"
  n_persist="$(grep -c 'persist-credentials: false' "$CI" "$RELEASE" | awk -F: '{s += $2} END {print s}')"
  [ "$n_checkout" -eq "$n_persist" ]
}

@test "publication : vérifie et publie le même commit (le ref lancé, qui doit être un tag)" {
  # Aucun tag saisi à la main : la CI appelée et le paquet utilisent le même ref.
  run grep -E 'inputs\.tag|ref: \$\{\{' "$RELEASE"
  [ "$status" -ne 0 ]
  grep -q 'GITHUB_REF_TYPE' "$RELEASE"
  run awk '/^  paquet:$/,/^  publier:$/' "$RELEASE"
  # shellcheck disable=SC2016 # texte littéral cherché dans le workflow, rien à développer ici
  [[ "$output" == *'"$GITHUB_REF_TYPE" != "tag"'* ]]
}
