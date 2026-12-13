#!/usr/bin/env bash
# Vérification complète du dépôt : shellcheck, bats, lint PowerShell, Pester.
# Toutes les étapes sont lancées, même si l'une échoue ; résumé à la fin.
# Code retour : 0 si tout est vert, 1 sinon.
set -uo pipefail

RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
declare -a ETAPES=()
declare -a STATUTS=()

lancer_etape() {
  local nom="$1"
  shift
  printf '\n===== %s =====\n' "$nom"
  if "$@"; then
    STATUTS+=("OK")
  else
    STATUTS+=("ÉCHEC")
  fi
  ETAPES+=("$nom")
}

etape_shellcheck() {
  local -a fichiers=()
  mapfile -t fichiers < <(find "$RACINE" \( -path "$RACINE/.git" -o -path "$RACINE/tests/fixtures" \) -prune \
    -o -type f \( -name '*.sh' -o -name '*.bats' \) -print | sort)
  if [[ ${#fichiers[@]} -eq 0 ]]; then
    echo "Aucun script à analyser."
    return 0
  fi
  printf '%s\n' "${fichiers[@]#"$RACINE"/}"
  shellcheck "${fichiers[@]}"
}

etape_bats() {
  bats "$RACINE/tests/bats"
}

etape_lint() {
  pwsh -NoProfile -File "$RACINE/tools/Invoke-Lint.ps1"
}

etape_pester() {
  pwsh -NoProfile -File "$RACINE/tools/Invoke-Tests.ps1"
}

main() {
  local outil
  for outil in shellcheck bats pwsh; do
    if ! command -v "$outil" >/dev/null 2>&1; then
      echo "Prérequis manquant : $outil" >&2
      exit 2
    fi
  done

  lancer_etape "shellcheck" etape_shellcheck
  lancer_etape "bats" etape_bats
  lancer_etape "Lint PowerShell" etape_lint
  lancer_etape "Pester" etape_pester

  local echec=0 i
  printf '\n===== Résumé =====\n'
  for i in "${!ETAPES[@]}"; do
    printf '  %-18s %s\n' "${ETAPES[$i]}" "${STATUTS[$i]}"
    [[ "${STATUTS[$i]}" == "OK" ]] || echec=1
  done
  if [[ $echec -eq 0 ]]; then
    echo "Tout est vert."
  else
    echo "Au moins une étape a échoué."
  fi
  return "$echec"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
