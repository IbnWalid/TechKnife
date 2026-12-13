#!/usr/bin/env bats
# Tests du module Linux « Fiche système » (modules/linux/tk-system-info.sh).

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  MODULE="${RACINE}/modules/linux/tk-system-info.sh"
  RACINE_TK="${BATS_TEST_TMPDIR}/racine TK"
  mkdir -p "$RACINE_TK"
  export TK_ROOT="$RACINE_TK"
  unset TK_SESSION_ID TK_DRY_RUN
}

journal() {
  ls "$RACINE_TK"/logs/intervention-*.jsonl
}

@test "l'en-tête déclare un module Linux N1 en lecture seule" {
  # shellcheck source=../../core/techknife-core.sh
  source "${RACINE}/core/techknife-core.sh"
  run tk_parse_header "$MODULE"
  [ "$status" -eq 0 ]
  IFS=$'\t' read -r _ nom categorie niveau plateforme admin modifie _ <<< "$output"
  [ "$nom" = "Fiche système Linux" ]
  [ "$categorie" = "Diagnostic" ]
  [ "$niveau" = "N1" ]
  [ "$plateforme" = "Linux" ]
  [ "$admin" = "false" ]
  [ "$modifie" = "false" ]
}

@test "--help décrit les options et renvoie 0" {
  run bash "$MODULE" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--report"* ]]
}

@test "une option inconnue donne le code 2" {
  run bash "$MODULE" --inconnue
  [ "$status" -eq 2 ]
}

@test "produit un rapport texte avec les sections et des entrées « Consultation »" {
  run bash "$MODULE"
  [ "$status" -eq 0 ]
  local rapport
  rapport="$(ls "$RACINE_TK"/reports/rapport-fiche-systeme-linux-*.txt)"
  [ -f "$rapport" ]
  run cat "$rapport"
  for section in Système Processeur Mémoire Démarrage Disques Réseau; do
    [[ "$output" == *"] ${section}"* ]]
  done
  run cat "$(journal)"
  [[ "$output" == *'"type":"Consultation"'* ]]
  [[ "$output" != *'"type":"Modification"'* ]]
  [[ "$output" == *'"module":"Fiche système Linux"'* ]]
}

@test "--report none ne crée aucun rapport" {
  run bash "$MODULE" --report none
  [ "$status" -eq 0 ]
  [ -z "$(ls -A "$RACINE_TK/reports")" ]
}

@test "--dry-run lit quand même (module en lecture seule)" {
  run bash "$MODULE" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"Simulation"* ]]
  ls "$RACINE_TK"/reports/rapport-fiche-systeme-linux-*.txt
}

@test "se dégrade proprement sans free, ip ni lscpu" {
  # Blocage (règle des 3 échecs) : la construction d'un PATH sans ces trois commandes
  # bute sur les liens de /usr/bin (liens cassés, /usr/bin/X11 -> dossier).
  # Piste : « ln -sfn » en ignorant les dossiers. Le code de repli reste relu à la main.
  skip "blocage : PATH de test sans free/ip/lscpu (voir le rapport de mission 02)"
  local bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "$bin"
  # Toutes les commandes du système, sauf free, ip et lscpu.
  local chemin nom
  for chemin in /usr/bin/* /bin/*; do
    nom="${chemin##*/}"
    case "$nom" in free | ip | lscpu) continue ;; esac
    ln -sf "$chemin" "$bin/$nom"
  done
  PATH="$bin" run bash "$MODULE"
  [ "$status" -eq 0 ]
  run cat "$RACINE_TK"/reports/rapport-fiche-systeme-linux-*.txt
  [[ "$output" == *"Réseau"* ]]
  [[ "$output" == *"Mémoire"* ]]
}

@test "ignore les volumes snap (/dev/loop, toujours pleins) dans l'état des disques" {
  # shellcheck source=../../modules/linux/tk-system-info.sh
  source "$MODULE"
  # shellcheck disable=SC2317 # remplace la lecture de df ; appelée par si_disques
  si_df() {
    printf '%s\n' 'Filesystem 1024-blocks Used Available Capacity Mounted on' \
      '/dev/sda1 100000000 40000000 60000000 40% /' \
      '/dev/loop0 56832 56832 0 100% /snap/core18/2829'
  }
  tk_init_env "$RACINE_TK" 2>/dev/null
  si_disques 2>/dev/null
  [ "$SI_NB_CRITIQUE" -eq 0 ]
  [[ "${SI_LIGNES[*]}" != *"/snap/"* ]]
}
