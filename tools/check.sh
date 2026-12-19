#!/usr/bin/env bash
# Vérification du dépôt : shellcheck, bats, lint PowerShell, Pester, scan des secrets.
# Sans argument : toutes les étapes. Avec arguments : seulement celles nommées
# (c'est ainsi que la CI appelle chaque étape dans son propre job).
# Toutes les étapes demandées sont lancées, même si l'une échoue ; résumé à la fin.
# Code retour : 0 si tout est vert, 1 si une étape échoue, 2 si usage invalide ou prérequis manquant.
set -uo pipefail

RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ETAPES_CONNUES=(shellcheck bats lint pester secrets)
declare -a ETAPES=()
declare -a STATUTS=()

afficher_aide() {
  cat <<AIDE
Usage : bash tools/check.sh [étape...]

Étapes disponibles (toutes par défaut) :
  shellcheck   analyse des scripts .sh et .bats
  bats         tests Bash (tests/bats)
  lint         PSScriptAnalyzer via tools/Invoke-Lint.ps1
  pester       tests Pester via tools/Invoke-Tests.ps1
  secrets      gitleaks sur tout l'historique git via tools/secrets.sh
               (première fois : bash tools/secrets.sh --install)
AIDE
}

etape_connue() {
  local candidate="$1" connue
  for connue in "${ETAPES_CONNUES[@]}"; do
    [[ "$candidate" == "$connue" ]] && return 0
  done
  return 1
}

prerequis_etape() {
  case "$1" in
    shellcheck) echo "shellcheck" ;;
    bats) echo "bats" ;;
    lint | pester) echo "pwsh" ;;
    secrets) echo "git" ;;
  esac
}

lancer_etape() {
  local nom="$1"
  printf '\n===== %s =====\n' "$nom"
  if "etape_${nom}"; then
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
  # Garde-fou : un test bats qui relancerait check.sh ne doit jamais relancer bats.
  if [[ -n "${TK_CHECK_BATS_EN_COURS:-}" ]]; then
    echo "Étape bats refusée : déjà lancée depuis bats (récursion évitée)." >&2
    return 1
  fi
  TK_CHECK_BATS_EN_COURS=1 bats "$RACINE/tests/bats"
}

etape_lint() {
  pwsh -NoProfile -File "$RACINE/tools/Invoke-Lint.ps1"
}

etape_pester() {
  pwsh -NoProfile -File "$RACINE/tools/Invoke-Tests.ps1"
}

etape_secrets() {
  bash "$RACINE/tools/secrets.sh"
}

main() {
  local -a demandees=()
  local arg
  for arg in "$@"; do
    case "$arg" in
      -h | --help)
        afficher_aide
        return 0
        ;;
      *)
        if ! etape_connue "$arg"; then
          echo "Étape inconnue : $arg" >&2
          afficher_aide >&2
          return 2
        fi
        demandees+=("$arg")
        ;;
    esac
  done
  if [[ ${#demandees[@]} -eq 0 ]]; then
    demandees=("${ETAPES_CONNUES[@]}")
  fi

  local etape outil
  for etape in "${demandees[@]}"; do
    outil="$(prerequis_etape "$etape")"
    if ! command -v "$outil" >/dev/null 2>&1; then
      echo "Prérequis manquant pour l'étape $etape : $outil" >&2
      return 2
    fi
  done

  for etape in "${demandees[@]}"; do
    lancer_etape "$etape"
  done

  local echec=0 i
  printf '\n===== Résumé =====\n'
  for i in "${!ETAPES[@]}"; do
    printf '  %-12s %s\n' "${ETAPES[$i]}" "${STATUTS[$i]}"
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
  exit $?
fi
