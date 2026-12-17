#!/usr/bin/env bats
# Contrat des corrections Linux : vérifié sur chaque module « ModifiesSystem: true » de
# modules/, présent ou futur. Les commandes système sont remplacées par des témoins.

load corrections-linux

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  # shellcheck source=../../core/techknife-core.sh
  source "${RACINE}/core/techknife-core.sh"
  mapfile -t MODULES < <(find "${RACINE}/modules" -name '*.sh' -type f | while IFS= read -r f; do
    ligne="$(tk_parse_header "$f" 2>/dev/null)" || continue
    IFS=$'\t' read -r _ _ _ _ _ _ modifie _ <<< "$ligne"
    [[ "$modifie" == "true" ]] && printf '%s\n' "$f"
  done)
  unset TK_SESSION_ID TK_DRY_RUN TK_FORCE TK_MODULE_ID TK_LAUNCHER
  export TK_ROOT="${BATS_TEST_TMPDIR}/racine"
  mkdir -p "$TK_ROOT"
  preparer_temoins
  export TEMOIN_ECHECS="apache2.service"
}

journal() { cat "${TK_ROOT}"/logs/intervention-*.jsonl 2>/dev/null; }

@test "il existe des corrections Linux à contrôler" {
  [ "${#MODULES[@]}" -ge 2 ]
}

@test "lecture du code : catégorie, aucune commande interdite, tk_run et plan" {
  local f
  for f in "${MODULES[@]}"; do
    IFS=$'\t' read -r _ _ categorie _ <<< "$(tk_parse_header "$f")"
    [ "$categorie" = "Correction" ] || { echo "catégorie : $f"; return 1; }
    # Textes entre guillemets retirés : seul le code compte, pas les conseils affichés.
    ! sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g" "$f" | grep -nE '^[^#]*\b(eval|reboot|shutdown|poweroff|rm -r|rm -f|bash -c|sh -c|autoremove|purge)\b' || { echo "interdit : $f"; return 1; }
    grep -q 'tk_run ' "$f" || { echo "sans tk_run : $f"; return 1; }
    grep -q 'tk_plan ' "$f" || { echo "sans tk_plan : $f"; return 1; }
    grep -q 'tk_plan_confirm ' "$f" || { echo "sans confirmation : $f"; return 1; }
    grep -q 'Impact\|[^|]|[A-Z]' "$f" || { echo "sans impact annoncé : $f"; return 1; }
  done
}

@test "--help : options du contrat, code 0 ; option inconnue : code 2" {
  local f
  for f in "${MODULES[@]}"; do
    run bash "$f" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--dry-run"* && "$output" == *"--force"* && "$output" == *"--report"* && "$output" == *"--help"* ]]
    run bash "$f" --inconnue
    [ "$status" -eq 2 ]
  done
}

@test "sans droits root : code 2, rien n'est exécuté" {
  export TEMOIN_UID=1000
  local f
  for f in "${MODULES[@]}"; do
    run bash "$f" --force < /dev/null
    [ "$status" -eq 2 ] || { echo "$f : $status"; return 1; }
  done
  [ -z "$(appels_modifiants)" ]
}

@test "simulation : code 0, plan affiché, aucune modification ni au système ni au journal" {
  local f
  for f in "${MODULES[@]}"; do
    run bash "$f" --dry-run < /dev/null
    [ "$status" -eq 0 ] || { echo "$f : $status $output"; return 1; }
    [[ "$output" == *"SIMULATION"* && "$output" == *"Ce qui va être fait"* ]]
  done
  [ -z "$(appels_modifiants)" ]
  [[ "$(journal)" == *'"type":"Simulation"'* ]]
  [[ "$(journal)" != *'"type":"Modification"'* ]]
}

@test "sans terminal ni --force : refus, code 2, rien n'est exécuté" {
  local f
  for f in "${MODULES[@]}"; do
    run bash "$f" < /dev/null
    [ "$status" -eq 2 ] || { echo "$f : $status"; return 1; }
  done
  [ -z "$(appels_modifiants)" ]
}

@test "appliquée (--force) : chaque action est inscrite « Modification » au journal" {
  local f
  for f in "${MODULES[@]}"; do
    run bash "$f" --force < /dev/null
    [ "$status" -eq 0 ] || { echo "$f : $status $output"; return 1; }
  done
  [ -n "$(appels_modifiants)" ]
  [[ "$(journal)" == *'"type":"Modification"'* ]]
}
