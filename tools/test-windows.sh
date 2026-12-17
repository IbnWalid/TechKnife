#!/usr/bin/env bash
# Lance les tests Pester sous Windows PowerShell 5.1 depuis WSL, puis sous
# PowerShell 7 (pwsh.exe) s'il est installé côté Windows.
# Copie le dépôt (sans .git) dans un dossier temporaire Windows, exécute
# tools/Invoke-Tests.ps1 avec chaque moteur, puis supprime la copie.
# Code retour : 1 si un moteur échoue, sinon 0 ; 2 si un prérequis manque.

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

# moteurs_windows : moteurs PowerShell Windows à tester, un par ligne
# (powershell.exe toujours, pwsh.exe s'il est présent).
moteurs_windows() {
  printf 'powershell.exe\n'
  if command -v pwsh.exe >/dev/null 2>&1; then
    printf 'pwsh.exe\n'
  fi
}

# verifier_pester [moteur] : Pester 6 ou plus disponible pour ce moteur.
verifier_pester() {
  local moteur="${1:-powershell.exe}"
  if ! "$moteur" -NoProfile -NonInteractive -Command \
    "if (Get-Module -ListAvailable -Name Pester | Where-Object { \$_.Version -ge [version]'6.0' }) { exit 0 } else { exit 3 }" \
    < /dev/null >/dev/null 2>&1; then
    echo "Pester 6 ou plus est introuvable pour ${moteur}." >&2
    echo "Installez-le en portée utilisateur : Install-Module Pester -MinimumVersion 6.0 -Scope CurrentUser" >&2
    return 2
  fi
}

# chemin_pester_51 : dossier du Pester 6 installé pour Windows PowerShell 5.1 (vide si absent).
chemin_pester_51() {
  powershell.exe -NoProfile -NonInteractive -Command \
    "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; Get-Module -ListAvailable -Name Pester | Where-Object { \$_.Version -ge [version]'6.0' } | Sort-Object Version -Descending | Select-Object -First 1 -ExpandProperty ModuleBase" \
    < /dev/null 2>/dev/null | tr -d '\r' | head -n 1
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

  local script_win
  script_win="$(wslpath -w "$COPIE/tools/Invoke-Tests.ps1")"
  # Dossier courant Windows (et non le chemin UNC \\wsl.localhost\...) : Pester ne gère pas ce dernier.
  cd "$COPIE"
  lancer_moteurs "$script_win"
}

# lancer_moteurs <script_win> : lance Invoke-Tests.ps1 sous chaque moteur Windows.
# Renvoie 1 si un moteur échoue. Les moteurs sans Pester 6 sont signalés puis ignorés.
lancer_moteurs() {
  local script_win="$1" statut=0 moteur code pester option
  while IFS= read -r moteur; do
    option=""
    if [[ "$moteur" != "powershell.exe" ]] && ! verifier_pester "$moteur" 2>/dev/null; then
      # PowerShell 7 ne lit pas les modules de l'utilisateur de 5.1 : on lui indique le
      # dossier du Pester 6 déjà présent (lecture seule, rien n'est installé ni copié).
      pester="$(chemin_pester_51)"
      if [[ -z "$pester" ]]; then
        echo "${moteur} ignoré : Pester 6 absent pour ce moteur." >&2
        continue
      fi
      echo "${moteur} : Pester 6 pris dans ${pester}"
      option=" -PesterPath '${pester//\'/\'\'}'"
    fi
    printf '\n===== %s =====\n' "$moteur"
    code=0
    # Sortie console en UTF-8 pour que les accents s'affichent correctement dans WSL.
    # -ExecutionPolicy Bypass : nom officiel Microsoft, limité à ce processus.
    # < /dev/null : powershell.exe lit l'entrée standard ; sans cela il avale la liste des
    # moteurs de la boucle et les moteurs suivants (pwsh.exe) ne sont jamais lancés.
    "$moteur" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command \
      "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; & '${script_win}'${option}; exit \$LASTEXITCODE" \
      < /dev/null || code=$?
    if [[ $code -ne 0 ]]; then
      statut=1
    fi
  done < <(moteurs_windows)
  return "$statut"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
