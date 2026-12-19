#!/usr/bin/env bats
# Tests du moteur de vérifications Bash (tk_check, tk_seuil, rendu, rapport).

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  # shellcheck source=../../core/techknife-core.sh
  source "${RACINE}/core/techknife-core.sh"
  unset TK_SESSION_ID TK_FORCE TK_DRY_RUN TK_MODULE TK_MODULE_ID NO_COLOR
  export TMPDIR="${BATS_TEST_TMPDIR}/tmp-sys"
  mkdir -p "$TMPDIR"
  TK_TEST_ROOT="${BATS_TEST_TMPDIR}/racine"
  mkdir -p "$TK_TEST_ROOT"
  tk_init_env "$TK_TEST_ROOT"
  TK_MODULE_ID="tk-test"
}

@test "tk_seuil lit un seuil de config/seuils.conf" {
  run tk_seuil DisqueLibreCritiquePct
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^[0-9]+$ ]]
}

@test "tk_seuil : seuil inconnu sans défaut → code 1, avec défaut → la valeur" {
  run tk_seuil SeuilInexistant
  [ "$status" -eq 1 ]
  [[ "$output" == *"SeuilInexistant"* ]]
  run tk_seuil SeuilInexistant 7
  [ "$status" -eq 0 ]
  [ "$output" = "7" ]
}

@test "tk_check affiche la pastille et le constat, sans couleur hors terminal" {
  run tk_check disque-racine Attention "Le disque / est plein à 85 %." "Peu de place." "Faire du tri|Escalader en N2" Stockage
  [ "$status" -eq 0 ]
  [ "$output" = "  [ ! ]  Le disque / est plein à 85 %." ]
}

@test "tk_check : pastilles des cinq statuts" {
  [ "$(tk_check_line OK 'a')" = "[ OK ] a" ]
  [ "$(tk_check_line Info 'a')" = "[ i ]  a" ]
  [ "$(tk_check_line Attention 'a')" = "[ ! ]  a" ]
  [ "$(tk_check_line Critique 'a')" = "[ X ]  a" ]
  [ "$(tk_check_line NonVerifie 'a')" = "[ ? ]  a" ]
}

@test "tk_check refuse un statut inconnu" {
  run tk_check x Bof "c" "e" "a"
  [ "$status" -eq 1 ]
}

@test "tk_check enregistre le résultat (TSV) et une entrée « Consultation »" {
  tk_check disque-racine Critique "Plein à 97 %" "Bloquant" "Vider" Stockage > /dev/null
  local fichier
  fichier="$(tk_check_file)"
  [ "$fichier" = "${TK_LOG_DIR}/resultats-tk-test-${TK_SESSION_ID}.tsv" ]
  run cat "$fichier"
  [ "$(cut -f1-6 <<< "$output")" = $'disque-racine\tCritique\tStockage\tPlein à 97 %\tBloquant\tVider' ]
  run cat "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
  [[ "$output" == *'"type":"Consultation"'* ]]
  [[ "$output" == *'Critique - Plein à 97 %'* ]]
}

@test "tk_check neutralise tabulations et retours à la ligne dans le TSV" {
  tk_check x OK $'a\tb\nc' "e" "a" > /dev/null
  run cat "$(tk_check_file)"
  [ "$(cut -f1-6 <<< "$output")" = $'x\tOK\tGénéral\ta b c\te\ta' ]
}

@test "tk_check_detail : explication et conseils numérotés" {
  run tk_check_detail "Peu de place." "Faire du tri|Escalader en N2"
  [ "${lines[0]}" = "       Pourquoi : Peu de place." ]
  [ "${lines[1]}" = "       1. Faire du tri" ]
  [ "${lines[2]}" = "       2. Escalader en N2" ]
}

@test "tk_check_summary résume sur une ligne" {
  { tk_check a OK "a" "" ""; tk_check b Attention "b" "" ""; tk_check c Critique "c" "" ""
    tk_check d NonVerifie "d" "" ""; tk_check e Info "e" "" ""; } > /dev/null
  run tk_check_summary
  [ "$output" = "1 OK · 1 à surveiller · 1 critique · 1 non vérifiée · 1 info" ]
}

@test "tk_check_report : résumé pour le dirigeant, critiques, à surveiller puis détail" {
  { tk_check a OK "Tout va bien" "" "" Système
    tk_check b Attention "Disque à 85 %" "Peu de place" "Faire du tri" Stockage
    tk_check c Critique "Service en échec" "Le service est arrêté" "Redémarrer|Escalader" Services; } > /dev/null
  run tk_check_report "Santé du serveur"
  [ "$status" -eq 0 ]
  local rapport="$output"
  [ -f "$rapport" ]
  [[ "$rapport" == *"/reports/rapport-sante-du-serveur-${TK_SESSION_ID}.txt" ]]
  run cat "$rapport"
  [[ "$output" == *"Résumé : Sur 3 points vérifiés : 1 point critique et 1 point à surveiller."* ]]
  [[ "$output" == *"POINTS CRITIQUES"*"POINTS À SURVEILLER"*"DÉTAIL DES VÉRIFICATIONS"* ]]
  [[ "$output" == *"  1. Redémarrer"* ]]
}

@test "tk_color : désactivée avec NO_COLOR" {
  NO_COLOR=1 run tk_color_enabled
  [ "$status" -eq 1 ]
}

@test "tk_diagnostic_begin puis tk_diagnostic_end : rapport texte, chemin enregistré, récapitulatif" {
  tk_diagnostic_begin "Santé du serveur" > /dev/null
  tk_check a Attention "Disque à 85 %" "Peu de place" "Faire du tri" Stockage > /dev/null
  run tk_diagnostic_end "Santé du serveur" txt
  [ "$status" -eq 0 ]
  [[ "$output" == *"Bilan : 0 OK · 1 à surveiller · 0 critique · 0 non vérifiée"* ]]
  local sidecar="${TK_LOG_DIR}/resultats-tk-test-${TK_SESSION_ID}.rapport"
  [ -f "$sidecar" ]
  [ -f "$(cat "$sidecar")" ]
}

@test "lancé par le launcher (TK_LAUNCHER=1) : rapport écrit, récapitulatif laissé au launcher" {
  export TK_LAUNCHER=1
  tk_diagnostic_begin "Test" > /dev/null
  tk_check a OK "Bien" "" "" > /dev/null
  run tk_diagnostic_end "Test" txt
  [[ "$output" != *"Bilan :"* ]]
  [ -f "${TK_LOG_DIR}/resultats-tk-test-${TK_SESSION_ID}.rapport" ]
}

@test "tk_diagnostic_begin efface les résultats d'un lancement précédent" {
  tk_check a OK "ancien" "" "" > /dev/null
  tk_diagnostic_begin "Test" > /dev/null
  [ ! -e "$(tk_check_file)" ]
}

@test "pendant un bilan rapide (TK_QUICKSCAN=1) : pas de ligne par vérification, pas de rapport" {
  export TK_QUICKSCAN=1
  tk_diagnostic_begin "Réseau Linux" > /dev/null
  run tk_check a Critique "Passerelle injoignable" "" ""
  [ -z "$output" ]
  run tk_diagnostic_end "Réseau Linux" txt
  [[ "$output" == "  Réseau Linux : 0 OK · 0 à surveiller · 1 critique · 0 non vérifiée" ]]
  [ -z "$(ls "$TK_REPORT_DIR")" ]
}

@test "tk_progress : silencieux hors terminal" {
  run tk_progress 2 9 "Événements"
  [ -z "$output" ]
}

@test "tk_check : 7e argument = module de correction (colonnes 7 et 8 du TSV), sans décalage" {
  TK_MODULE_ID="tk-diag"
  tk_check "x" "Critique" "Constat" "" "" "Cat" "tk-test" > /dev/null
  run awk -F'\t' '{ print NF "/" $1 "/" $4 "/" $5 "/" $6 "/" $7 "/" $8 }' "$(tk_check_file)"
  [ "$output" = "8/x/Constat///tk-test/tk-diag" ]
  # La correction n'apparaît jamais dans les conseils du rapport.
  run cat "$(tk_check_report "Titre" "$(tk_check_file)")"
  [[ "$output" == *"Constat"* ]]
  [[ "$output" != *"tk-test"* ]]
}

@test "TK_ONLY_CHECK : seule la vérification demandée est enregistrée et affichée" {
  TK_ONLY_CHECK="b"
  run tk_check "a" "OK" "Constat A" "" ""
  [ -z "$output" ]
  run tk_check "b" "OK" "Constat B" "" ""
  [[ "$output" == *"Constat B"* ]]
  [ "$(wc -l < "$(tk_check_file)")" -eq 1 ]
}

@test "TK_ONLY_CHECK : liste séparée par des virgules" {
  TK_ONLY_CHECK="a,c"
  tk_check "a" "OK" "Constat A" "" "" > /dev/null
  tk_check "b" "OK" "Constat B" "" "" > /dev/null
  tk_check "c" "OK" "Constat C" "" "" > /dev/null
  [ "$(cut -f1 "$(tk_check_file)" | paste -sd, -)" = "a,c" ]
}

@test "tk_size : tailles lisibles en français" {
  [ "$(tk_size 4509715661)" = "4,2 Go" ]
  [ "$(tk_size 5242880)" = "5 Mo" ]
  [ "$(tk_size 2048)" = "2 Ko" ]
}
