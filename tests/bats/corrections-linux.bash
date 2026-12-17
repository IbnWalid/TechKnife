# Outils communs aux tests des corrections Linux : commandes système remplacées par des
# témoins placés en tête du PATH. Chaque appel est noté dans « $APPELS » ; rien n'est exécuté.

# preparer_temoins : crée les témoins (id, systemctl, journalctl, apt-get, dpkg-query, df, sleep).
# Variables lues par les témoins : TEMOIN_UID, TEMOIN_ECHECS (services en échec),
# TEMOIN_ETAT (état après redémarrage), TEMOIN_NOYAUX, TEMOIN_LIBRE (octets libres, liste).
preparer_temoins() {
  TEMOINS="${BATS_TEST_TMPDIR}/temoins"
  APPELS="${BATS_TEST_TMPDIR}/appels"
  mkdir -p "$TEMOINS"
  : > "$APPELS"
  export APPELS TEMOIN_UID=0 TEMOIN_ECHECS="" TEMOIN_ETAT="active" TEMOIN_NOYAUX="" TEMOIN_LIBRE="1000000000 5500000000"
  local nom
  for nom in systemctl journalctl apt-get dpkg-query sleep; do
    cat > "${TEMOINS}/${nom}" <<TEMOIN
#!/usr/bin/env bash
printf '%s %s\n' "${nom}" "\$*" >> "\$APPELS"
case "${nom} \$1" in
  "systemctl --failed") [[ -n "\$TEMOIN_ECHECS" ]] && printf '%s loaded failed failed Service\n' \$TEMOIN_ECHECS ;;
  "systemctl is-active") printf '%s\n' "\$TEMOIN_ETAT" ;;
  "journalctl -u") printf 'ligne de journal du service\n' ;;
  "dpkg-query -W") [[ -n "\$TEMOIN_NOYAUX" ]] && printf '%s\tinstall ok installed\n' \$TEMOIN_NOYAUX ;;
esac
exit 0
TEMOIN
  done
  cat > "${TEMOINS}/id" <<'TEMOIN'
#!/usr/bin/env bash
printf '%s\n' "$TEMOIN_UID"
TEMOIN
  # df : première mesure, puis la suivante (fichier compteur).
  cat > "${TEMOINS}/df" <<'TEMOIN'
#!/usr/bin/env bash
read -r -a valeurs <<< "$TEMOIN_LIBRE"
n="$(cat "${APPELS}.df" 2>/dev/null || printf 0)"
printf '%s\n' "$((n + 1))" > "${APPELS}.df"
printf 'Filesystem 1B-blocks Used Available Capacity Mounted\n/dev/sda1 1 1 %s 50%% /\n' "${valeurs[$n]:-${valeurs[-1]}}"
TEMOIN
  chmod +x "${TEMOINS}"/*
  export PATH="${TEMOINS}:${PATH}"
  # Sécurité : chaque commande qui modifie le système doit être un témoin.
  for nom in systemctl journalctl apt-get; do
    [[ "$(command -v "$nom")" == "${TEMOINS}/${nom}" ]] || { printf 'témoin absent : %s\n' "$nom" >&2; return 1; }
  done
}

# appels_modifiants : appels qui auraient modifié le système.
appels_modifiants() {
  grep -E '^(systemctl (restart|start|stop|reset-failed)|apt-get (clean|autoremove|remove|purge)|journalctl .*--vacuum)' "$APPELS" || true
}
