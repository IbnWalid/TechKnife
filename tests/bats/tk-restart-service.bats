#!/usr/bin/env bats
# Chaque test bats tourne dans son propre sous-shell : y modifier les variables des témoins est voulu.
# shellcheck disable=SC2030,SC2031
# Tests de la correction « Redémarrer un service en échec » (modules/linux/tk-restart-service.sh).

bats_require_minimum_version 1.5.0
load corrections-linux

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  MODULE="${RACINE}/modules/linux/tk-restart-service.sh"
  unset TK_SESSION_ID TK_DRY_RUN TK_FORCE TK_LAUNCHER
  export TK_ROOT="${BATS_TEST_TMPDIR}/racine"
  mkdir -p "$TK_ROOT"
  preparer_temoins
  export TEMOIN_ECHECS="apache2.service"
}

@test "un seul service en échec : journal avant, redémarrage, état après" {
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Journal de apache2.service (20 dernières lignes)"* ]]
  [[ "$output" == *"Avant : failed"* && "$output" == *"Après : active"* ]]
  [ "$(grep -n 'journalctl -u apache2.service -n 20' "$APPELS" | cut -d: -f1)" -lt "$(grep -n 'systemctl restart' "$APPELS" | cut -d: -f1)" ]
  grep -qx 'systemctl restart -- apache2.service' "$APPELS"
}

@test "le service ne repart pas : code 1, journal affiché à nouveau" {
  export TEMOIN_ETAT="failed"
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *"ne repart pas"* ]]
}

@test "--service : seulement un service de la liste des échecs" {
  export TEMOIN_ECHECS="apache2.service backup.service"
  run bash "$MODULE" --force --service backup < /dev/null
  [ "$status" -eq 0 ]
  grep -qx 'systemctl restart -- backup.service' "$APPELS"
  : > "$APPELS"
  run bash "$MODULE" --force --service ssh.service < /dev/null
  [ "$status" -eq 2 ]
  [[ "$output" == *"n'est pas dans la liste"* ]]
  run bash "$MODULE" --force --service '../x; reboot' < /dev/null
  [ "$status" -eq 2 ]
  [ -z "$(appels_modifiants)" ]
}

@test "plusieurs services sans terminal ni --service : code 2" {
  export TEMOIN_ECHECS="apache2.service backup.service"
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 2 ]
  [ -z "$(appels_modifiants)" ]
}

@test "rs_choisir : choix par numéro, numéro invalide refusé" {
  # shellcheck source=../../modules/linux/tk-restart-service.sh
  source "$MODULE"
  _tk_is_interactive() { return 0; }
  run --separate-stderr rs_choisir $'a.service\nb.service' "" <<< "2"
  [ "$output" = "b.service" ]
  run --separate-stderr rs_choisir $'a.service\nb.service' "" <<< "3"
  [ "$status" -eq 2 ]
  run --separate-stderr rs_choisir $'a.service\nb.service' "" <<< "08"
  [ "$status" -eq 2 ]
}

@test "aucun service en échec : rien à faire, code 0" {
  export TEMOIN_ECHECS=""
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Aucun service en échec"* ]]
  [ -z "$(appels_modifiants)" ]
}
