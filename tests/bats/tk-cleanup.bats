#!/usr/bin/env bats
# Tests de la correction « Nettoyage Linux » (modules/linux/tk-cleanup.sh), avec témoins.

bats_require_minimum_version 1.5.0
load corrections-linux

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  MODULE="${RACINE}/modules/linux/tk-cleanup.sh"
  unset TK_SESSION_ID TK_DRY_RUN TK_FORCE TK_LAUNCHER
  export TK_ROOT="${BATS_TEST_TMPDIR}/racine"
  mkdir -p "$TK_ROOT"
  preparer_temoins
}

@test "nettoie le cache et les journaux (durée de la config), affiche l'espace libéré" {
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 0 ]
  grep -qx 'apt-get clean' "$APPELS"
  grep -qx 'journalctl --vacuum-time=30d' "$APPELS"
  [[ "$output" == *"4,2 Go libérés"* ]]
  ls "${TK_ROOT}"/reports/rapport-nettoyage-linux-*.txt
}

@test "anciens noyaux : listés, jamais supprimés ; le noyau en cours et les plus récents ne sont pas cités" {
  TEMOIN_NOYAUX="linux-image-5.15.0-1-generic linux-image-$(uname -r) linux-image-99.0.0-1-generic"
  export TEMOIN_NOYAUX
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == *"Anciens noyaux installés (non supprimés) : linux-image-5.15.0-1-generic"* ]]
  [[ "$output" != *"99.0.0"* ]]
  run ! grep -qE 'autoremove|purge|remove' "$APPELS"
}

@test "nl_anciens_noyaux : tri par version, pas par ordre alphabétique" {
  # shellcheck source=../../modules/linux/tk-cleanup.sh
  source "$MODULE"
  run nl_anciens_noyaux "6.8.0-10-generic" $'linux-image-6.8.0-9-generic\nlinux-image-6.8.0-10-generic\nlinux-image-6.8.0-11-generic'
  [ "$output" = "linux-image-6.8.0-9-generic" ]
}

@test "échec d'une étape : code 1, l'autre étape est faite" {
  cat > "${TEMOINS}/apt-get" <<'TEMOIN'
#!/usr/bin/env bash
printf 'apt-get %s\n' "$*" >> "$APPELS"
exit 100
TEMOIN
  run bash "$MODULE" --force < /dev/null
  [ "$status" -eq 1 ]
  grep -q 'vacuum' "$APPELS"
}

@test "aucun gain : le dit sans afficher de chiffre trompeur" {
  export TEMOIN_LIBRE="1000000000 1000000000"
  run bash "$MODULE" --force < /dev/null
  [[ "$output" == *"pas de gain mesurable"* ]]
}

@test "ni apt-get ni journalctl : code 2" {
  # Les commandes restent des témoins : seule la détection est simulée comme absente.
  # shellcheck source=../../modules/linux/tk-cleanup.sh
  source "$MODULE"
  nl_a() { return 1; }
  run main --force < /dev/null
  [ "$status" -eq 2 ]
  [ -z "$(appels_modifiants)" ]
}
