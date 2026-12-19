#!/usr/bin/env bash
# Scan des secrets avec gitleaks (MIT, https://github.com/gitleaks/gitleaks) sur TOUT
# l'historique git du dépôt. Utilisé tel quel en local (tools/check.sh secrets) et en CI.
#
#   bash tools/secrets.sh            scan (gitleaks du PATH à la bonne version, ou du cache)
#   bash tools/secrets.sh --install  télécharge la version épinglée dans le cache et vérifie
#                                    sa somme SHA-256 avant de l'utiliser (Linux x64)
#
# Le binaire n'est jamais installé sans cette commande explicite, et jamais copié dans le dépôt.
# Configuration : .gitleaks.toml (règles par défaut + faux positifs justifiés).
# Codes retour : 0 aucun secret, 1 secret trouvé ou erreur, 2 gitleaks absent ou usage invalide.
set -uo pipefail

readonly GITLEAKS_VERSION="8.30.1"
# Somme publiée dans gitleaks_8.30.1_checksums.txt de la version officielle.
readonly GITLEAKS_SHA256_LINUX_X64="551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb"
readonly GITLEAKS_URL="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz"

racine_depot() {
  if [[ -n "${TK_SECRETS_RACINE:-}" ]]; then
    printf '%s\n' "$TK_SECRETS_RACINE"
  else
    (cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
  fi
}

dossier_cache() {
  printf '%s\n' "${TK_GITLEAKS_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/techknife}/gitleaks-${GITLEAKS_VERSION}"
}

afficher_aide() {
  cat <<AIDE
Usage : bash tools/secrets.sh [--install]

Cherche des secrets (mots de passe, clés, jetons) dans tout l'historique git du dépôt,
avec gitleaks ${GITLEAKS_VERSION} et la configuration .gitleaks.toml.

  (sans option)  lance le scan ; les secrets trouvés sont masqués dans la sortie
  --install      télécharge gitleaks ${GITLEAKS_VERSION} (Linux x64) dans $(dossier_cache)
                 et vérifie sa somme SHA-256 épinglée avant de l'installer
  -h, --help     affiche cette aide
AIDE
}

# Vérifie la somme SHA-256 d'un fichier. Code 1 et message si elle diffère.
verifier_somme() {
  local fichier="$1" attendue="$2" obtenue
  obtenue="$(sha256sum "$fichier" | cut -d' ' -f1)"
  if [[ "$obtenue" != "$attendue" ]]; then
    printf '[X] Somme SHA-256 incorrecte pour %s : %s (attendue : %s). Fichier refusé.\n' \
      "$(basename "$fichier")" "$obtenue" "$attendue" >&2
    return 1
  fi
  return 0
}

# Chemin d'un gitleaks utilisable (bonne version) : cache d'abord, puis PATH.
trouver_gitleaks() {
  local candidat version
  for candidat in "$(dossier_cache)/gitleaks" "$(command -v gitleaks 2>/dev/null || true)"; do
    [[ -n "$candidat" && -x "$candidat" ]] || continue
    version="$("$candidat" version 2>/dev/null | tr -d '[:space:]v')"
    if [[ "$version" == "$GITLEAKS_VERSION" ]]; then
      printf '%s\n' "$candidat"
      return 0
    fi
  done
  return 1
}

installer_gitleaks() {
  if [[ "$(uname -s)" != "Linux" || "$(uname -m)" != "x86_64" ]]; then
    echo "[X] Installation automatique prévue pour Linux x64 seulement : installez gitleaks ${GITLEAKS_VERSION} vous-même." >&2
    return 2
  fi
  local cache temp
  cache="$(dossier_cache)"
  temp="$(mktemp -d)"
  # shellcheck disable=SC2064 # le chemin est connu ici et doit être figé dans le piège
  trap "rm -rf -- '${temp}'" RETURN
  echo "Téléchargement de gitleaks ${GITLEAKS_VERSION}…"
  if ! curl -fsSL --proto '=https' --tlsv1.2 -o "${temp}/gitleaks.tar.gz" "$GITLEAKS_URL"; then
    echo "[X] Téléchargement impossible : ${GITLEAKS_URL}" >&2
    return 1
  fi
  verifier_somme "${temp}/gitleaks.tar.gz" "$GITLEAKS_SHA256_LINUX_X64" || return 1
  tar -xzf "${temp}/gitleaks.tar.gz" -C "$temp" gitleaks LICENSE || return 1
  mkdir -p "$cache"
  install -m 0755 "${temp}/gitleaks" "${cache}/gitleaks"
  install -m 0644 "${temp}/LICENSE" "${cache}/LICENSE"
  echo "[OK] gitleaks ${GITLEAKS_VERSION} installé dans ${cache} (somme SHA-256 vérifiée)."
}

scanner() {
  local racine gitleaks
  racine="$(racine_depot)"
  if ! gitleaks="$(trouver_gitleaks)"; then
    echo "[X] gitleaks ${GITLEAKS_VERSION} introuvable. Installez-le avec : bash tools/secrets.sh --install" >&2
    return 2
  fi
  if [[ "$(git -C "$racine" rev-parse --is-shallow-repository 2>/dev/null)" == "true" ]]; then
    echo "[X] Clone partiel : l'historique doit être complet (en CI, actions/checkout avec fetch-depth: 0)." >&2
    return 1
  fi
  echo "Scan des secrets sur tout l'historique : $(git -C "$racine" rev-list --all --count 2>/dev/null || echo '?') commit(s)."
  if "$gitleaks" git --config "${racine}/.gitleaks.toml" --redact --no-banner --exit-code 1 "$racine"; then
    echo "[OK] Aucun secret trouvé."
    return 0
  fi
  echo "[X] gitleaks signale au moins un secret possible (voir ci-dessus, valeurs masquées)." >&2
  echo "    Un vrai secret : le révoquer d'abord, puis le retirer. Un faux positif : le justifier dans .gitleaks.toml." >&2
  return 1
}

main() {
  case "${1:-}" in
    "") scanner ;;
    --install) installer_gitleaks ;;
    -h | --help) afficher_aide ;;
    *)
      echo "Option inconnue : $1" >&2
      afficher_aide >&2
      return 2
      ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
  exit $?
fi
