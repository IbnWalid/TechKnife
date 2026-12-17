#!/usr/bin/env bats
# Tests du module Linux « Santé d'un serveur Linux » (modules/linux/tk-server-health.sh).
# Les évaluations reçoivent des données factices : aucune lecture du système testé.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  MODULE="${RACINE}/modules/linux/tk-server-health.sh"
  unset TK_SESSION_ID TK_DRY_RUN TK_MODULE_ID TK_QUICKSCAN TK_LAUNCHER NO_COLOR
  export TMPDIR="${BATS_TEST_TMPDIR}/tmp-sys"
  mkdir -p "$TMPDIR"
  RACINE_TK="${BATS_TEST_TMPDIR}/racine TK"
  mkdir -p "$RACINE_TK"
  # shellcheck source=../../modules/linux/tk-server-health.sh
  source "$MODULE"
  tk_init_env "$RACINE_TK"
}

# resultat : « id statut constat » de la dernière vérification enregistrée.
resultat() {
  tail -n 1 "$(tk_check_file)" | awk -F'\t' '{ print $1 " " $2 " " $4 }'
}

statut() {
  tail -n 1 "$(tk_check_file)" | cut -f2
}

@test "l'en-tête déclare un diagnostic Linux N1 en lecture seule (bilan rapide)" {
  run tk_parse_header "$MODULE"
  [ "$status" -eq 0 ]
  IFS=$'\t' read -r _ _ categorie niveau plateforme admin modifie _ <<< "$output"
  [ "$categorie" = "Diagnostic" ]
  [ "$niveau" = "N1" ]
  [ "$plateforme" = "Linux" ]
  [ "$admin" = "false" ]
  [ "$modifie" = "false" ]
}

@test "--help décrit le module et renvoie 0 ; option inconnue : code 2" {
  run bash "$MODULE" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rien n'est modifié"* ]]
  run bash "$MODULE" --inconnue
  [ "$status" -eq 2 ]
}

@test "services systemd : aucun OK, en échec Attention avec les noms, systemd absent non vérifié" {
  sh_eval_units 0 "" > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_units 0 $'apache2.service\nbackup.service' > /dev/null
  [[ "$(resultat)" == "linux-services-echec Attention 2 service(s) systemd en échec : apache2.service, backup.service." ]]
  sh_eval_units 1 "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "charge par processeur : OK, Attention, Critique, illisible" {
  sh_eval_charge "0.50 0.40 0.30 1/100 42" 4 > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_charge "5.00 4.00 3.00 1/100 42" 4 > /dev/null
  [ "$(statut)" = "Attention" ]
  [[ "$(resultat)" == *"soit 100 % sur 5 min."* ]]
  sh_eval_charge "9.00 8.00 7.00 1/100 42" 4 > /dev/null
  [ "$(statut)" = "Critique" ]
  sh_eval_charge "" "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "mémoire et échange d'après /proc/meminfo" {
  local mi=$'MemTotal:       8000000 kB\nMemAvailable:   4000000 kB\nSwapTotal:      2000000 kB\nSwapFree:       1900000 kB'
  sh_eval_memoire "$mi" > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_echange "$mi" > /dev/null
  [ "$(statut)" = "OK" ]
  mi=$'MemTotal:       8000000 kB\nMemAvailable:    200000 kB\nSwapTotal:      2000000 kB\nSwapFree:        100000 kB'
  sh_eval_memoire "$mi" > /dev/null
  [ "$(statut)" = "Critique" ]
  sh_eval_echange "$mi" > /dev/null
  [ "$(statut)" = "Attention" ]
  sh_eval_echange $'SwapTotal:       0 kB\nSwapFree:        0 kB' > /dev/null
  [ "$(statut)" = "Info" ]
  sh_eval_memoire "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "espace disque : seuls les points en alerte sont cités" {
  local df=$'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 100 50 50 50% /\n/dev/sdb1 100 95 5 95% /srv/donnees'
  sh_eval_df linux-disques "Espace disque" "$df" 20 10 "plus de place" > /dev/null
  [[ "$(resultat)" == "linux-disques Critique Espace disque faible : /srv/donnees 5 % libres." ]]
  df=$'Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 100 85 15 85% /'
  sh_eval_df linux-disques "Espace disque" "$df" 20 10 "plus de place" > /dev/null
  [ "$(statut)" = "Attention" ]
  sh_eval_df linux-inodes "Inodes" "" 20 10 "x" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "journal : vide OK, quelques erreurs Info, beaucoup Attention, droits insuffisants non vérifié" {
  sh_eval_journal 0 "" > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_journal 0 $'erreur A\nerreur A\nerreur B' > /dev/null
  [ "$(statut)" = "Info" ]
  [[ "$(resultat)" == *"2 × erreur A"* ]]
  local beaucoup
  beaucoup="$(for _ in $(seq 1 "$(tk_seuil JournalErreursAttention)"); do printf 'disque lent\n'; done)"
  sh_eval_journal 0 "$beaucoup" > /dev/null
  [ "$(statut)" = "Attention" ]
  sh_eval_journal 0 "Hint: You are currently not seeing messages from other users and the system." > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "OOM : aucun OK, processus arrêtés Attention avec leur nom" {
  sh_eval_oom 0 "rien" > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_oom 0 "Out of memory: Killed process 1234 (mysqld) total-vm:100kB" > /dev/null
  [[ "$(resultat)" == "linux-oom Attention 1 processus arrêté(s) faute de mémoire (OOM) depuis le démarrage : mysqld." ]]
}

@test "heure : synchronisée OK, non synchronisée Attention, illisible non vérifié" {
  sh_eval_heure 0 yes > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_heure 0 no > /dev/null
  [ "$(statut)" = "Attention" ]
  sh_eval_heure 1 "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "mises à jour : aucune OK, sans sécurité Info, avec sécurité Attention, apt absent non vérifié" {
  sh_eval_maj 0 "" "01/12/2026" > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_maj 0 "vim/stable 2:9.0 amd64 [upgradable from: 2:8.0]" "" > /dev/null
  [ "$(statut)" = "Info" ]
  sh_eval_maj 0 $'openssl/stable-security 3.0 amd64\nvim/stable 9.0 amd64' "01/12/2026" > /dev/null
  [[ "$(resultat)" == "linux-mises-a-jour Attention 2 mise(s) à jour en attente, dont 1 de sécurité (liste des paquets du 01/12/2026)." ]]
  sh_eval_maj 1 "" "" > /dev/null
  [ "$(statut)" = "NonVerifie" ]
}

@test "redémarrage requis : fichier présent Attention avec les paquets" {
  SH_REBOOT_FILE="${BATS_TEST_TMPDIR}/reboot-required"
  printf '*** System restart required ***\n' > "$SH_REBOOT_FILE"
  printf 'linux-image-6.1\nlibc6\n' > "${SH_REBOOT_FILE}.pkgs"
  local paquets
  paquets="$(sh_lire_reboot_required)"
  sh_eval_reboot 0 "$paquets" > /dev/null
  [[ "$(resultat)" == "linux-redemarrage Attention Redémarrage requis (paquets : linux-image-6.1, libc6)." ]]
  rm -f "$SH_REBOOT_FILE"
  run sh_lire_reboot_required
  [ "$status" -ne 0 ]
}

@test "ports en écoute : inventaire local avec le processus quand il est connu" {
  local ss=$'LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1,fd=3))\nLISTEN 0 80 127.0.0.1:3306 0.0.0.0:*'
  sh_eval_ports 0 "$ss" > /dev/null
  [[ "$(resultat)" == "linux-ports-ecoute Info 2 port(s) TCP en écoute sur cette machine : 0.0.0.0:22 (sshd), 127.0.0.1:3306." ]]
}

@test "SSH : root + mot de passe Critique, root seul Attention, mot de passe seul Info, sûr OK" {
  sh_eval_ssh 0 $'permitrootlogin yes\npasswordauthentication yes' > /dev/null
  [ "$(statut)" = "Critique" ]
  sh_eval_ssh 0 $'permitrootlogin yes\npasswordauthentication no' > /dev/null
  [ "$(statut)" = "Attention" ]
  sh_eval_ssh 0 "" > /dev/null
  [[ "$(resultat)" == "linux-ssh Info Connexion root : prohibit-password ; authentification par mot de passe : yes." ]]
  sh_eval_ssh 0 $'permitrootlogin no\npasswordauthentication no' > /dev/null
  [ "$(statut)" = "OK" ]
  sh_eval_ssh 2 "" > /dev/null
  [[ "$(resultat)" == *"Pas de serveur SSH"* ]]
}

@test "lecture SSH : première valeur gagnante, Include développé, arrêt au bloc Match" {
  local d="${BATS_TEST_TMPDIR}/ssh"
  mkdir -p "${d}/sshd_config.d"
  printf 'PasswordAuthentication no\n' > "${d}/sshd_config.d/50-local.conf"
  printf '# commentaire\nInclude %s/sshd_config.d/*.conf\nPasswordAuthentication yes\nPermitRootLogin no\nMatch User invite\n  PermitRootLogin yes\n' "$d" > "${d}/sshd_config"
  SH_SSHD_CONFIG="${d}/sshd_config"
  tk_is_root() { return 1; }
  run sh_lire_ssh
  [ "$status" -eq 0 ]
  [ "$(awk '$1 == "passwordauthentication" { print $2; exit }' <<< "$output")" = "no" ]
  [[ "$output" == *"permitrootlogin no"* ]]
  [[ "$output" != *"permitrootlogin yes"* ]]
  SH_SSHD_CONFIG="${d}/absent"
  run sh_lire_ssh
  [ "$status" -eq 2 ]
}

@test "lancement complet : code 0, résultats TSV et rapport texte, rien d'autre écrit" {
  run env TK_ROOT="$RACINE_TK" NO_COLOR=1 bash "$MODULE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Bilan :"* ]]
  ls "$RACINE_TK"/logs/resultats-tk-server-health-*.tsv
  ls "$RACINE_TK"/reports/rapport-sante-d-un-serveur-linux-*.txt
  [ "$(cut -f1 "$RACINE_TK"/logs/resultats-tk-server-health-*.tsv | sort -u | wc -l)" -eq 13 ]
}

@test "liens vers les corrections : services en échec, disque système ou /var plein ; pas pour /data" {
  sh_eval_units 0 "apache2.service" > /dev/null
  [ "$(tail -n 1 "$(tk_check_file)" | cut -f7)" = "tk-restart-service" ]
  local entete='Sys. de fichiers Taille Utilisé Dispo Uti% Monté sur'
  sh_eval_df linux-disques "Espace disque" "$entete"$'\n/dev/sda1 100 99 1 99% /' 15 5 "x" > /dev/null
  [ "$(tail -n 1 "$(tk_check_file)" | cut -f7)" = "tk-cleanup" ]
  sh_eval_df linux-disques "Espace disque" "$entete"$'\n/dev/sdb1 100 99 1 99% /data' 15 5 "x" > /dev/null
  [ -z "$(tail -n 1 "$(tk_check_file)" | cut -f7)" ]
  sh_eval_df linux-inodes "Inodes" "$entete"$'\n/dev/sda1 100 99 1 99% /' 15 5 "x" > /dev/null
  [ -z "$(tail -n 1 "$(tk_check_file)" | cut -f7)" ]
}
