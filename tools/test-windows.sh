#!/usr/bin/env bash
# Lance les tests Pester sous Windows PowerShell 5.1 depuis WSL.
# Copie le dépôt (sans .git) dans un dossier temporaire Windows, exécute
# tools/Invoke-Tests.ps1 avec powershell.exe, puis supprime la copie.
# Code retour : celui d'Invoke-Tests.ps1, ou 2 si un prérequis manque.
set -euo pipefail

RACINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COPIE=""

nettoyer() {
  if [[ -n "$COPIE" && -d "$COPIE" ]]; then
    rm -rf -- "$COPIE"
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
  verifier_interop || exit 2
  verifier_pester || exit 2

  local temp_win temp_wsl
  temp_win="$(powershell.exe -NoProfile -NonInteractive -Command '[System.IO.Path]::GetTempPath()' | tr -d '\r')"
  temp_wsl="$(wslpath -u "$temp_win")"
  COPIE="$(mktemp -d "${temp_wsl%/}/techknife-tests-XXXXXX")"
  trap nettoyer EXIT

  echo "Copie du dépôt vers $(wslpath -w "$COPIE")"
  tar -C "$RACINE" --exclude=.git -cf - . | tar -C "$COPIE" -xf -

  local statut=0
  local script_win
  script_win="$(wslpath -w "$COPIE/tools/Invoke-Tests.ps1")"
  # Sortie console en UTF-8 pour que les accents s'affichent correctement dans WSL.
  # Dossier courant Windows (et non le chemin UNC \\wsl.localhost\...) : Pester ne gère pas ce dernier.
  cd "$COPIE"
  powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \
    "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; & '${script_win}'; exit \$LASTEXITCODE" || statut=$?
  return "$statut"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
