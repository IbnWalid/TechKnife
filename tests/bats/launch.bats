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
  [[ "$output" == *"SIMULATION ACTIVE"* ]]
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

# Module de diagnostic factice (Diagnostic, N1, lecture seule : retenu par le bilan).
creer_diag() {
  cat > "${RACINE_TK}/modules/tests/diag.sh" <<MODULE
#!/usr/bin/env bash
# .TOOLKIT
# Name: Diagnostic factice
# Category: Diagnostic
# Level: N1
# Platform: Linux
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Diagnostic de test.
# .ENDTOOLKIT
source "${RACINE}/core/techknife-core.sh"
rapport=txt
[[ "\${1:-}" == "--report" ]] && rapport="\$2"
tk_init_env "\${TK_ROOT}" 2>/dev/null
tk_diagnostic_begin "Diagnostic factice"
tk_check d1 OK "Point correct." "" "" Test
tk_check d2 Critique "Point critique." "Grave." "Agir" Test
tk_diagnostic_end "Diagnostic factice" "\$rapport"
MODULE
}

@test "bannière encadrée : machine, système, utilisateur, domaine, droits, simulation, journaux, session" {
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  tk_init_env "$RACINE_TK" 2>/dev/null
  run tk_show_banner 1
  [[ "${lines[0]}" =~ ^\+-+\+$ ]]
  [[ "$output" == *"Machine"*"Système"*"Utilisateur"*"Domaine"*"Droits root"*"SIMULATION ACTIVE"*"Journaux"*"Session"* ]]
  [[ "$output" == *"$TK_SESSION_ID"* ]]
}

@test "menu : 0 Bilan rapide en tête, numéros alignés, [ADMIN] grisé sans root" {
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317 # remplace la détection de root
  tk_is_root() { return 1; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  run tk_show_menu_list
  [[ "${lines[0]}" == "    0. Bilan rapide"* ]]
  [[ "$output" == *"    1. [N1] Module admin [ADMIN] [MODIFIE] (droits requis)"* ]]
}

@test "--module sur un diagnostic affiche le récapitulatif sur une ligne" {
  creer_diag
  run bash "$LAUNCH" --root "$RACINE_TK" --module diag
  [ "$status" -eq 0 ]
  [[ "$output" == *"Bilan : 1 OK · 0 à surveiller · 1 critique · 0 non vérifiée"* ]]
  [[ "$output" != *$'\033'* ]]
}

@test "--quick-scan : seuls les diagnostics N1 en lecture seule, un seul rapport de bilan" {
  creer_diag
  run bash "$LAUNCH" --root "$RACINE_TK" --quick-scan
  [ "$status" -eq 0 ]
  [[ "$output" == *"Module"*"OK"*"À surveiller"* ]]
  [[ "$output" == *"Diagnostic factice"* ]]
  [[ "$output" != *"MODULE-OK"* ]]
  [ "$(find "$RACINE_TK/reports" -name 'rapport-bilan-rapide-*.txt' | wc -l)" -eq 1 ]
  [ "$(find "$RACINE_TK/reports" -name 'rapport-diagnostic-factice-*' | wc -l)" -eq 0 ]
}

@test "menu : après un diagnostic, D affiche le détail puis Entrée revient" {
  creer_diag
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317 # remplace la détection du terminal
  _tk_is_interactive() { return 0; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  run tk_menu "$RACINE_TK" 0 <<< $'1\nD\n\nQ\nn\n'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Voir le détail (D)"* ]]
  [[ "$output" == *"Pourquoi : Grave."* ]]
  [[ "$output" == *"1. Agir"* ]]
}

@test "menu : 0 lance le bilan rapide" {
  creer_diag
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  # shellcheck disable=SC2317
  _tk_is_interactive() { return 0; }
  tk_init_env "$RACINE_TK" 2>/dev/null
  tk_load_modules "$RACINE_TK"
  run tk_menu "$RACINE_TK" 0 <<< $'0\n\nQ\nn\n'
  [ "$status" -eq 0 ]
  [ "$(find "$RACINE_TK/reports" -name 'rapport-bilan-rapide-*.txt' | wc -l)" -eq 1 ]
}

# Prépare un diagnostic et sa correction factices. L'état « corrigé » est un fichier témoin.
preparer_correction() {
  local dossier="${RACINE_TK}/modules/tests"
  TEMOIN="${BATS_TEST_TMPDIR}/corrige"
  TRACE="${BATS_TEST_TMPDIR}/trace"
  export TEMOIN TRACE
  { printf '%s\n' '#!/usr/bin/env bash' '# .TOOLKIT' '# Name: Diagnostic bash' '# Category: Diagnostic' '# Level: N1' \
      '# Platform: Linux' '# RequiresAdmin: false' '# ModifiesSystem: false' '# .ENDTOOLKIT'
    printf 'source "%s/core/techknife-core.sh"\n' "$RACINE"
    cat <<'MODULE'
tk_init_env "$TK_ROOT"
tk_diagnostic_begin "Diagnostic bash"
tk_check point-sain OK "Point sain." "" "" Test
if [[ -e "$TEMOIN" ]]; then
  tk_check point-disque OK "Place suffisante." "" "" Test
else
  tk_check point-disque Critique "Disque plein." "Grave." "Agir" Test corr
fi
tk_diagnostic_end "Diagnostic bash" none
MODULE
  } > "$dossier/diag.sh"
  { entete "Correction bash" Linux false true
    cat <<'MODULE'
echo "${TK_DRY_RUN}" >> "$TRACE"
[[ "${TK_DRY_RUN}" == "1" ]] && exit "${CODE_SIMULATION:-0}"
touch "$TEMOIN"
MODULE
  } > "$dossier/corr.sh"
  # shellcheck source=../../launch.sh
  source "$LAUNCH"
  tk_init_env "$RACINE_TK"
  tk_load_modules "$RACINE_TK"
  _tk_is_interactive() { return 0; }
  tk_run_module "$(printf '%s\n' "${TK_MODULES[@]}" | grep '^diag')" "$RACINE_TK" 0 > /dev/null
  RESULTATS="${TK_LOG_DIR}/resultats-diag-${TK_SESSION_ID}.tsv"
}

@test "C Corriger : simulation, application, revérification avant/après, journal" {
  preparer_correction
  run tk_results_menu "$RESULTATS" 1 "$RACINE_TK" 0 <<< $'C\n1\no\n\n'
  [[ "$output" == *"Corriger (C)"* ]]
  [[ "$output" == *"Avant : [ X ]  Disque plein."* ]]
  [[ "$output" == *"Après : [ OK ] Place suffisante."* ]]
  [ "$(paste -sd ' ' "$TRACE")" = "1 0" ]
  grep -q 'État avant correction.*Critique - Disque plein' "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
  grep -q 'État après correction.*OK - Place suffisante' "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
  # Le récapitulatif est à jour et l'autre point est conservé.
  [ "$(cut -f1,2 "$RESULTATS" | paste -sd ' ')" = $'point-sain\tOK point-disque\tOK' ]
}

@test "C Corriger : simulation active dans le launcher, rien n'est appliqué" {
  preparer_correction
  run tk_results_menu "$RESULTATS" 1 "$RACINE_TK" 1 <<< $'C\n1\n\n'
  [ "$(paste -sd ' ' "$TRACE")" = "1" ]
  [ ! -e "$TEMOIN" ]
}

@test "C Corriger : simulation en échec, rien n'est appliqué" {
  preparer_correction
  export CODE_SIMULATION=2
  run tk_results_menu "$RESULTATS" 1 "$RACINE_TK" 0 <<< $'C\n1\n\n'
  [ "$(paste -sd ' ' "$TRACE")" = "1" ]
  [ ! -e "$TEMOIN" ]
}

@test "C Corriger : numéro invalide ou aucune correction, rien n'est lancé" {
  preparer_correction
  run tk_results_menu "$RESULTATS" 1 "$RACINE_TK" 0 <<< $'C\n08\nC\nabc\nC\n\n\n'
  [ ! -e "$TRACE" ]
  touch "$TEMOIN"
  tk_run_module "$(printf '%s\n' "${TK_MODULES[@]}" | grep '^diag')" "$RACINE_TK" 0 > /dev/null
  run tk_results_menu "$RESULTATS" 1 "$RACINE_TK" 0 <<< $'C\n\n'
  [[ "$output" != *"Corriger (C)"* ]]
  [[ "$output" == *"Aucune correction disponible"* ]]
}

@test "les corrections sont listées après les autres catégories" {
  { entete "Aaa" Linux false true | sed 's/Category: Tests/Category: Correction/'; } > "${RACINE_TK}/modules/tests/aaa.sh"
  run bash "$LAUNCH" --root "$RACINE_TK" --list
  [[ "$(grep -E '(Tests|Correction) : ' <<< "$output" | tail -n 1)" == *"Correction : "* ]]
}

@test "correction lancée seule (menu) : revérification des points qu'elle traite, état après au journal" {
  preparer_correction
  mkdir -p "${RACINE_TK}/core"
  printf 'corr\tdiag\tpoint-disque\tEspace disque\n# commentaire\nautre\tdiag\tpoint-sain\tAutre\n' > "${RACINE_TK}/core/liens-corrections.tsv"
  local numero
  numero="$(printf '%s\n' "${TK_MODULES[@]}" | grep -n '^corr' | cut -d: -f1)"
  run tk_menu "$RACINE_TK" 0 <<< "${numero}"$'\no\n\nQ\nn\n'
  [[ "$output" == *"Revérifier les points que traite « Correction bash » (Espace disque) ?"* ]]
  [[ "$output" == *"Après : [ OK ] Place suffisante."* ]]
  [[ "$output" != *"Point sain."* ]]
  grep -q 'État après correction : Espace disque.*OK - Place suffisante' "${TK_LOG_DIR}/intervention-${TK_SESSION_ID}.jsonl"
}

@test "correction lancée seule : rien en simulation, rien si annulée (code 2), rien sans lien" {
  preparer_correction
  mkdir -p "${RACINE_TK}/core"
  printf 'corr\tdiag\tpoint-disque\tEspace disque\n' > "${RACINE_TK}/core/liens-corrections.tsv"
  local ligne
  ligne="$(printf '%s\n' "${TK_MODULES[@]}" | grep '^corr')"
  run tk_reverify_after "$ligne" "$RACINE_TK" 1 0
  [ "$status" -eq 0 ]
  [[ "$output" != *"Revérifier"* ]]
  run tk_reverify_after "$ligne" "$RACINE_TK" 0 2
  [[ "$output" != *"Revérifier"* ]]
  run tk_reverify_after "$(printf '%s\n' "${TK_MODULES[@]}" | grep '^diag')" "$RACINE_TK" 0 0
  [[ "$output" != *"Revérifier"* ]]
  : > "${RACINE_TK}/core/liens-corrections.tsv"
  run tk_reverify_after "$ligne" "$RACINE_TK" 0 0 <<< $'o\n'
  [ "$status" -eq 0 ]
  [[ "$output" != *"Revérifier"* ]]
  [ ! -e "$TRACE" ]
}
