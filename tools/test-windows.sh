#!/usr/bin/env bash
# Lance les tests Pester sous Windows PowerShell 5.1 depuis WSL.
# Copie le dépôt (sans .git) dans un dossier temporaire Windows, exécute
# tools/Invoke-Tests.ps1 avec powershell.exe, puis supprime la copie.
# Code retour : celui d'Invoke-Tests.ps1, ou 2 si un prérequis manque.

RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COPIE=""
TEMP_WSL=""

# Supprime un dossier temporaire, seulement s'il est strictement sous le TEMP
# Windows et que son nom contient « techknife ». Refuse tout le reste.
supprimer_copie() {
  local chemin="${1:-}" racine="${2:-}"
  if [[ -z "$chemin" || -z "$racine" ]]; then
    echo "Suppression refusée : chemin ou TEMP vide." >&2
    return 1
  fi
  local chemin_norm racine_norm
  chemin_norm="$(realpath -m -- "$chemin")"
  racine_norm="$(realpath -m -- "$racine")"
  if [[ "$chemin_norm" != "$racine_norm"/* ]]; then
    echo "Suppression refusée : $chemin_norm n'est pas sous $racine_norm." >&2
    return 1
  fi
  if [[ "$(basename -- "$chemin_norm")" != *techknife* ]]; then
    echo "Suppression refusée : $chemin_norm ne contient pas « techknife »." >&2
    return 1
  fi
  rm -rf -- "${chemin_norm:?}"
}

nettoyer() {
  if [[ -n "$COPIE" && -d "$COPIE" ]]; then
    supprimer_copie "$COPIE" "$TEMP_WSL" || true
  fi
}

verifier_interop() {
  if ! command -v powershell.exe >/dev/null 2>&1 || ! command -v wslpath >/dev/null 2>&1; then
    echo "Interop WSL indisponible : powershell.exe ou wslpath introuvable." >&2
    echo "Ce script doit être lancé depuis WSL avec l'interop Windows activée." >&2
    return 2
  fi
}

verifier_pester() {
  if ! powershell.exe -NoProfile -NonInteractive -Command \
    "if (Get-Module -ListAvailable -Name Pester | Where-Object { \$_.Version -ge [version]'6.0' }) { exit 0 } else { exit 3 }" \
    >/dev/null 2>&1; then
    echo "Pester 6 ou plus est introuvable dans Windows PowerShell 5.1." >&2
    echo "Installez-le en portée utilisateur : Install-Module Pester -MinimumVersion 6.0 -Scope CurrentUser" >&2
    return 2
  fi
}

main() {
  set -euo pipefail
  verifier_interop || exit 2
  verifier_pester || exit 2

  local temp_win
  temp_win="$(powershell.exe -NoProfile -NonInteractive -Command '[System.IO.Path]::GetTempPath()' | tr -d '\r')"
  TEMP_WSL="$(wslpath -u "$temp_win")"
  COPIE="$(mktemp -d "${TEMP_WSL%/}/techknife-tests-XXXXXX")"
  trap nettoyer EXIT

  echo "Copie du dépôt vers $(wslpath -w "$COPIE")"
  tar -C "$RACINE" --exclude=.git -cf - . | tar -C "$COPIE" -xf -

  local statut=0 script_win
  script_win="$(wslpath -w "$COPIE/tools/Invoke-Tests.ps1")"
  # Dossier courant Windows (et non le chemin UNC \\wsl.localhost\...) : Pester ne gère pas ce dernier.
  cd "$COPIE"
  # Sortie console en UTF-8 pour que les accents s'affichent correctement dans WSL.
  powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \
    "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; & '${script_win}'; exit \$LASTEXITCODE" || statut=$?
  return "$statut"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
