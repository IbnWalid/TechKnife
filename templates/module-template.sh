#!/usr/bin/env bash
# .TOOLKIT
# Name: Modèle de module Linux
# Category: Exemples
# Level: N1
# Platform: Linux
# RequiresAdmin: false
# ModifiesSystem: true
# Description: Modèle commenté à copier pour créer un module TechKnife en Bash.
# .ENDTOOLKIT
#
# Pour créer un module :
#   1. Copiez ce fichier dans modules/<catégorie>/tk-<nom>.sh (UTF-8 sans BOM, LF).
#   2. Adaptez l'en-tête .TOOLKIT (Name, Category et Platform obligatoires ;
#      ModifiesSystem: true si le module change quoi que ce soit sur la machine).
#   3. Remplacez la logique d'exemple ; gardez le point d'entrée protégé en bas.
# Règles du contrat :
#   - options --dry-run, --force, --report txt|none, --help ;
#   - toute lecture est notée « Consultation » (tk_intervention) ;
#   - toute modification passe par tk_run (simulation, confirmation, journal), sans eval ;
#   - codes retour : 0 OK, 1 erreur, 2 annulé ou prérequis manquant.
# Lancement : bash modules/<catégorie>/tk-<nom>.sh --dry-run

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# Le module vit dans modules/<catégorie>/ : le socle est deux dossiers plus haut.
# shellcheck source=../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
# Nom écrit dans le journal d'intervention (identique au Name de l'en-tête).
TK_MODULE="Modèle de module Linux"

exemple_usage() {
  cat <<'AIDE'
Usage : bash module-template.sh [--dry-run] [--force] [--report txt|none] [--help]
Modèle de module TechKnife : une lecture, puis une action protégée (note d'exemple).
AIDE
}

# Exemple de lecture : aucune modification, journalisée en « Consultation ».
exemple_lire() {
  local noyau
  noyau="$(uname -r 2>/dev/null || printf 'inconnu')"
  tk_intervention "Lecture de la version du noyau" "uname" Consultation "$noyau"
  tk_log INFO "Noyau : ${noyau}"
}

# Exemple de modification : écrire une note dans le dossier des rapports.
exemple_ecrire_note() {
  local note="$1"
  printf 'Note écrite par le modèle de module TechKnife.\n' > "$note"
}

main() {
  local rapport="txt"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) export TK_DRY_RUN=1 ;;
      --force) export TK_FORCE=1 ;;
      --report)
        rapport="${2:-}"
        shift
        ;;
      -h | --help) exemple_usage; return 0 ;;
      *) exemple_usage >&2; return 2 ;;
    esac
    shift
  done

  # Reprend la session du launcher (TK_SESSION_ID) et son dossier (TK_ROOT) s'ils existent.
  tk_init_env "${TK_ROOT:-$(cd -- "${TK_MODULE_DIR}/../.." && pwd -P)}" || return 1
  exemple_lire

  # tk_run gère la simulation (TK_DRY_RUN), la confirmation (TK_FORCE) et le journal.
  local code=0
  tk_run "Écrire une note d'exemple" exemple_ecrire_note "${TK_REPORT_DIR}/note-${TK_SESSION_ID}.txt" || code=$?
  if [[ $code -ne 0 ]]; then
    return "$code"
  fi
  if [[ "$rapport" == "txt" ]]; then
    tk_log INFO "Rapport texte : à produire ici (voir modules/linux/tk-system-info.sh)."
  fi
  return 0
}

# Point d'entrée protégé : ne s'exécute pas quand le fichier est chargé par « source » (tests).
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
