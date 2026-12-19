#!/usr/bin/env bats
# Tests de tools/secrets.sh : choix de gitleaks, arguments du scan, historique complet,
# vérification de la somme SHA-256. gitleaks est remplacé par un témoin : aucun téléchargement.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  SCRIPT="${RACINE}/tools/secrets.sh"
  TEMOINS="${BATS_TEST_TMPDIR}/bin"
  TRACE="${BATS_TEST_TMPDIR}/trace"
  mkdir -p "$TEMOINS"
  # Cache vide : seul le témoin du PATH peut être trouvé.
  export TK_GITLEAKS_CACHE="${BATS_TEST_TMPDIR}/cache"
  # Dépôt de test, avec un historique complet.
  DEPOT="${BATS_TEST_TMPDIR}/depot"
  git init -q "$DEPOT"
  git -C "$DEPOT" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m un
  git -C "$DEPOT" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m deux
  export TK_SECRETS_RACINE="$DEPOT"
}

# Témoin gitleaks : affiche la version demandée, note ses arguments, sort avec le code demandé.
creer_temoin() {
  local version="$1" code="${2:-0}"
  cat > "${TEMOINS}/gitleaks" <<TEMOIN
#!/usr/bin/env bash
if [[ "\$1" == "version" ]]; then echo "${version}"; exit 0; fi
printf '%s\n' "\$@" > "${TRACE}"
exit ${code}
TEMOIN
  chmod +x "${TEMOINS}/gitleaks"
}

@test "--help décrit le scan et l'installation" {
  run bash "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--install"* ]]
  [[ "$output" == *"historique"* ]]
}

@test "gitleaks absent : code 2 et la commande d'installation est indiquée" {
  PATH="${TEMOINS}:/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"bash tools/secrets.sh --install"* ]]
}

@test "gitleaks d'une autre version : ignoré (code 2)" {
  creer_temoin "8.0.0"
  PATH="${TEMOINS}:/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"8.30.1"* ]]
  [ ! -e "$TRACE" ]
}

@test "scan de tout l'historique git avec la configuration du dépôt, secrets masqués" {
  creer_temoin "8.30.1" 0
  PATH="${TEMOINS}:/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Aucun secret"* ]]
  run cat "$TRACE"
  [[ "${lines[0]}" == "git" ]]
  [[ "$output" == *"--config"*"${DEPOT}/.gitleaks.toml"* ]]
  [[ "$output" == *"--redact"* ]]
  [[ "$output" == *"--exit-code"* ]]
  [[ "${lines[-1]}" == "$DEPOT" ]]
}

@test "secret trouvé : code 1 et message clair" {
  creer_temoin "8.30.1" 1
  PATH="${TEMOINS}:/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"secret"* ]]
}

@test "clone partiel (shallow) : refusé, l'historique doit être complet" {
  creer_temoin "8.30.1" 0
  git clone -q --depth 1 "file://${DEPOT}" "${BATS_TEST_TMPDIR}/partiel"
  TK_SECRETS_RACINE="${BATS_TEST_TMPDIR}/partiel" PATH="${TEMOINS}:/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"fetch-depth: 0"* ]]
  [ ! -e "$TRACE" ]
}

@test "verifier_somme : accepte la bonne somme, refuse une autre" {
  # shellcheck source=../../tools/secrets.sh
  source "$SCRIPT"
  printf 'contenu' > "${BATS_TEST_TMPDIR}/f"
  local bonne
  bonne="$(sha256sum "${BATS_TEST_TMPDIR}/f" | cut -d' ' -f1)"
  run verifier_somme "${BATS_TEST_TMPDIR}/f" "$bonne"
  [ "$status" -eq 0 ]
  run verifier_somme "${BATS_TEST_TMPDIR}/f" "0000000000000000000000000000000000000000000000000000000000000000"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Somme SHA-256 incorrecte"* ]]
}

@test "option inconnue : code 2" {
  run bash "$SCRIPT" --inconnue
  [ "$status" -eq 2 ]
}
