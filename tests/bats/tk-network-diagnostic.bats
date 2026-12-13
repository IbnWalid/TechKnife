#!/usr/bin/env bats
# Tests du module Linux « Réseau approfondi Linux » (modules/linux/tk-network-diagnostic.sh).
# Données factices (adresses RFC 5737) : aucune connexion réseau pendant les tests.
# Les fonctions de remplacement (lectures simulées) sont appelées par le module.
# shellcheck disable=SC2317

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  MODULE="${RACINE}/modules/linux/tk-network-diagnostic.sh"
  unset TK_SESSION_ID TK_DRY_RUN TK_MODULE_ID TK_QUICKSCAN TK_LAUNCHER NO_COLOR
  export TMPDIR="${BATS_TEST_TMPDIR}/tmp-sys"
  mkdir -p "$TMPDIR"
  RACINE_TK="${BATS_TEST_TMPDIR}/racine TK"
  mkdir -p "$RACINE_TK"
  # shellcheck source=../../modules/linux/tk-network-diagnostic.sh
  source "$MODULE"
  tk_init_env "$RACINE_TK"
}

resultat() {
  tail -n 1 "$(tk_check_file)" | awk -F'\t' '{ print $1 " " $2 " " $4 }'
}

statut() {
  tail -n 1 "$(tk_check_file)" | cut -f2
}

@test "l'en-tête déclare un diagnostic Linux N1 en lecture seule" {
  run tk_parse_header "$MODULE"
  IFS=$'\t' read -r _ _ categorie niveau plateforme admin modifie _ <<< "$output"
  [ "$categorie" = "Diagnostic" ]
  [ "$niveau" = "N1" ]
  [ "$plateforme" = "Linux" ]
  [ "$admin" = "false" ]
  [ "$modifie" = "false" ]
}

@test "--help annonce les connexions ouvertes ; option inconnue : code 2" {
  run bash "$MODULE" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"example.com:443"* ]]
  run bash "$MODULE" --inconnue
  [ "$status" -eq 2 ]
}

@test "adresses : carte active OK, aucune Critique, APIPA Critique" {
  nd_eval_adresses 0 "eth0 UP 192.0.2.10/24" > /dev/null
  [[ "$(resultat)" == "linux-reseau-adresses OK 1 carte(s) active(s) : eth0 192.0.2.10/24." ]]
  nd_eval_adresses 0 "" > /dev/null
  [ "$(statut)" = "Critique" ]
  nd_eval_adresses 0 "eth0 UP 169.254.3.4/16" > /dev/null
  [[ "$(resultat)" == *"169.254.x.x sur : eth0." ]]
  nd_eval_adresses 1 "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "passerelle : absente Critique, muette Attention, répond OK" {
  nd_eval_passerelle 0 "" 1 "" > /dev/null
  [ "$(statut)" = "Critique" ]
  nd_eval_passerelle 0 "192.0.2.1" 1 "" > /dev/null
  [ "$(statut)" = "Attention" ]
  nd_eval_passerelle 0 "192.0.2.1" 0 3 > /dev/null
  [[ "$(resultat)" == "linux-reseau-passerelle OK La passerelle 192.0.2.1 répond au ping en 3 ms." ]]
}

@test "nd_lire_passerelle extrait l'adresse de la route par défaut" {
  ip() { printf 'default via 198.51.100.1 dev eth0 proto dhcp metric 100\n'; }
  nd_a() { return 0; }
  run nd_lire_passerelle
  [ "$output" = "198.51.100.1" ]
}

@test "DNS : liste OK, aucun Critique ; lecture de resolv.conf sans systemd-resolved" {
  nd_eval_dns 0 $'192.0.2.53\n198.51.100.53' > /dev/null
  [[ "$(resultat)" == "linux-reseau-dns OK Serveur(s) DNS configuré(s) : 192.0.2.53, 198.51.100.53." ]]
  nd_eval_dns 0 "" > /dev/null
  [ "$(statut)" = "Critique" ]
  ND_RESOLV_CONF="${BATS_TEST_TMPDIR}/resolv.conf"
  printf '# exemple\nnameserver 192.0.2.53\nsearch example.com\n' > "$ND_RESOLV_CONF"
  nd_a() { [[ "$1" != "resolvectl" ]]; }
  run nd_lire_dns
  [ "$output" = "192.0.2.53" ]
}

@test "résolution et HTTPS : succès OK, échec Critique" {
  nd_eval_resolution 0 "203.0.113.5" > /dev/null
  [ "$(statut)" = "OK" ]
  nd_eval_resolution 1 "" > /dev/null
  [ "$(statut)" = "Critique" ]
  nd_eval_https 0 3 > /dev/null
  [ "$(statut)" = "OK" ]
  nd_eval_https 124 3 > /dev/null
  [[ "$(resultat)" == "linux-reseau-https Critique Connexion TCP vers example.com port 443 impossible en 3 s." ]]
}

@test "vérifications complètes avec lectures simulées : cinq résultats, sans réseau" {
  nd_lire_adresses() { printf 'eth0 UP 192.0.2.10/24\n'; }
  nd_lire_passerelle() { printf '192.0.2.1\n'; }
  nd_lire_ping() { printf '2\n'; }
  nd_lire_dns() { printf '192.0.2.53\n'; }
  nd_lire_resolution() { printf '203.0.113.5\n'; }
  nd_lire_tcp() { return 0; }
  nd_verifications > /dev/null
  [ "$(wc -l < "$(tk_check_file)")" -eq 5 ]
  [ "$(cut -f2 "$(tk_check_file)" | sort -u)" = "OK" ]
}
