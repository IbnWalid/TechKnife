#!/usr/bin/env bash
# .TOOLKIT
# Name: Réseau approfondi Linux
# Category: Diagnostic
# Level: N1
# Platform: Linux
# RequiresAdmin: false
# ModifiesSystem: false
# Description: Adresses, route par défaut, passerelle, serveurs DNS, résolution de noms et connexion HTTPS sortante.
# .ENDTOOLKIT
#
# Vérifications (catalogue : id | catégorie | ce qui est vérifié | droits administrateur) :
# .CHECK linux-reseau-adresses | Adressage | Cartes actives et adresse APIPA | non
# .CHECK linux-reseau-passerelle | Passerelle | Route par défaut et réponse de la passerelle | non
# .CHECK linux-reseau-dns | DNS | Serveurs DNS configurés | non
# .CHECK linux-reseau-resolution | DNS | Résolution de example.com | non
# .CHECK linux-reseau-https | Internet | Connexion HTTPS sortante (TCP 443) | non
#
# Module en lecture seule. Seules connexions ouvertes : un ping vers la passerelle, une
# résolution DNS de example.com et une connexion TCP vers example.com:443, fermée aussitôt.
# Chaque lecture passe par une fonction « nd_lire_* » (remplaçable dans les tests).
# Lancement : bash modules/linux/tk-network-diagnostic.sh [--report txt|none]

set -uo pipefail

TK_MODULE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=../../core/techknife-core.sh
source "${TK_MODULE_DIR}/../../core/techknife-core.sh"
TK_MODULE="Réseau approfondi Linux"
TK_CHECK_MODULE_ID="tk-network-diagnostic"
ND_TITRE="Réseau approfondi Linux"
# Nom testé : domaine réservé aux exemples (RFC 2606).
ND_CIBLE="example.com"

nd_usage() {
  cat <<'AIDE'
Usage : bash tk-network-diagnostic.sh [options]

Réseau approfondi Linux (lecture seule) : adresses des cartes actives, adresse
automatique 169.254 (APIPA), route par défaut, réponse de la passerelle, serveurs DNS
(resolvectl ou /etc/resolv.conf), résolution de example.com, connexion HTTPS sortante.
Connexions ouvertes : un ping vers la passerelle, une requête DNS et une connexion TCP
vers example.com:443, fermée aussitôt. Rien n'est modifié.

Options :
  --dry-run          simulation (sans effet : le module ne fait que lire)
  --force            sans effet (aucune confirmation nécessaire)
  --report txt|none  rapport texte (par défaut) ou aucun rapport
  -h, --help         affiche cette aide
AIDE
}

# --- Lectures (lecture seule ; remplacées par des données factices dans les tests) ---

nd_a() { command -v "$1" > /dev/null 2>&1; }

# Cartes actives et leurs adresses (ip -br addr), hors boucle locale.
nd_lire_adresses() {
  nd_a ip || return 1
  ip -br addr show up 2>/dev/null | awk '$1 != "lo"'
}

# Passerelle par défaut (adresse), vide s'il n'y en a pas.
nd_lire_passerelle() {
  nd_a ip || return 1
  ip route show default 2>/dev/null | awk '$1 == "default" { for (i = 1; i < NF; i++) if ($i == "via") { print $(i + 1); exit } }'
}

# Temps de réponse au ping (ms, entier), code 1 sans réponse.
nd_lire_ping() {
  local cible="$1" delai="$2" sortie
  nd_a ping || return 2
  sortie="$(ping -c 1 -W "$delai" -- "$cible" 2>/dev/null)" || return 1
  sed -n 's/.*time[=<]\([0-9.]*\).*/\1/p' <<< "$sortie" | head -n 1 | cut -d. -f1
}

# Serveurs DNS, un par ligne : resolvectl si systemd-resolved, sinon /etc/resolv.conf.
nd_lire_dns() {
  local fichier="${ND_RESOLV_CONF:-/etc/resolv.conf}"
  if nd_a resolvectl && resolvectl dns > /dev/null 2>&1; then
    resolvectl dns 2>/dev/null | sed 's/^[^:]*://' | tr ' ' '\n' | grep -v '^$' | sort -u
    return 0
  fi
  [[ -r "$fichier" ]] || return 1
  awk '$1 == "nameserver" { print $2 }' "$fichier"
}

# Adresses d'un nom (getent, comme les applications).
nd_lire_resolution() {
  nd_a getent || return 2
  getent ahosts "$1" 2>/dev/null | awk '{ print $1 }' | sort -u
}

# Connexion TCP ouverte puis fermée aussitôt (redirection Bash, sans outil externe).
nd_lire_tcp() {
  local hote="$1" port="$2" delai="$3"
  nd_a timeout || return 2
  # Hôte et port passés en arguments ($1, $2), jamais insérés dans le code exécuté.
  # shellcheck disable=SC2016 # les $ sont voulus : développés par le bash enfant
  timeout "$delai" bash -c 'exec 3<>"/dev/tcp/$1/$2" && exec 3>&-' _ "$hote" "$port" 2>/dev/null
}

# --- Évaluations (reçoivent les données, appellent tk_check) ---------------------------

nd_eval_adresses() {
  local statut="$1" sortie="$2" ligne carte _etat adresses resume="" n=0
  local -a apipa=()
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-reseau-adresses NonVerifie "Commande ip absente : adresses non lues." "" "" "Adressage"
    return
  fi
  while IFS= read -r ligne; do
    [[ -n "$ligne" ]] || continue
    read -r carte _etat adresses <<< "$ligne"
    n=$((n + 1))
    [[ -n "$resume" ]] && resume+=", "
    resume+="${carte} ${adresses:-sans adresse}"
    [[ " ${adresses:-} " == *" 169.254."* ]] && apipa+=("$carte")
  done <<< "$sortie"
  if [[ "$n" -eq 0 ]]; then
    tk_check linux-reseau-adresses Critique "Aucune carte réseau active (hors boucle locale)." \
      "Sans carte active (câble branché ou Wi-Fi associé), la machine n'a aucun accès au réseau." \
      "Vérifier le câble ou la connexion Wi-Fi|Voir l'état des cartes avec « ip link »" "Adressage"
    return
  fi
  if [[ ${#apipa[@]} -gt 0 ]]; then
    tk_check linux-reseau-adresses Critique "Adresse automatique 169.254.x.x sur : ${apipa[*]}." \
      "Aucun serveur DHCP n'a attribué d'adresse : la carte s'en est donné une elle-même et ne peut joindre ni Internet ni les serveurs." \
      "Débrancher puis rebrancher le câble, ou se reconnecter au Wi-Fi|Vérifier que d'autres machines obtiennent une adresse|Escalader en N2 si le serveur DHCP est en cause" "Adressage"
    return
  fi
  tk_check linux-reseau-adresses OK "${n} carte(s) active(s) : ${resume}." "" "" "Adressage"
}

nd_eval_passerelle() {
  local statut="$1" passerelle="$2" ping_statut="$3" delai_ms="$4"
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-reseau-passerelle NonVerifie "Commande ip absente : route par défaut non lue." "" "" "Passerelle"
    return
  fi
  if [[ -z "$passerelle" ]]; then
    tk_check linux-reseau-passerelle Critique "Aucune route par défaut (pas de passerelle)." \
      "La passerelle est la porte de sortie vers Internet et les autres réseaux. Sans elle, seul le réseau local est joignable." \
      "Vérifier que la carte obtient sa configuration par DHCP|Si l'adresse est fixe, vérifier la configuration réseau (netplan, /etc/network/interfaces) avec le N2" "Passerelle"
    return
  fi
  case "$ping_statut" in
    0) tk_check linux-reseau-passerelle OK "La passerelle ${passerelle} répond au ping en ${delai_ms:-?} ms." "" "" "Passerelle" ;;
    2) tk_check linux-reseau-passerelle NonVerifie "Passerelle ${passerelle} ; ping absent, réponse non testée." "" "" "Passerelle" ;;
    *) tk_check linux-reseau-passerelle Attention "La passerelle ${passerelle} ne répond pas au ping." \
         "Soit la passerelle est injoignable, soit elle ignore les pings (certains pare-feu). Les tests DNS et HTTPS ci-dessous permettent de trancher." \
         "Si la résolution et le test HTTPS réussissent, la passerelle filtre seulement le ping : rien à faire|Sinon, vérifier le routeur et le câble ou le Wi-Fi" "Passerelle" ;;
  esac
}

nd_eval_dns() {
  local statut="$1" serveurs="$2" liste
  if [[ "$statut" -ne 0 ]]; then
    tk_check linux-reseau-dns NonVerifie "Serveurs DNS illisibles (resolvectl absent et /etc/resolv.conf illisible)." "" "" "DNS"
    return
  fi
  liste="$(grep -v '^$' <<< "$serveurs" | paste -sd ',' - | sed 's/,/, /g' || true)"
  if [[ -z "$liste" ]]; then
    tk_check linux-reseau-dns Critique "Aucun serveur DNS configuré." \
      "Le DNS traduit les noms en adresses. Sans serveur DNS, presque rien ne fonctionne, même si le réseau est connecté." \
      "Vérifier la configuration DHCP ou la configuration réseau avec le N2" "DNS"
    return
  fi
  tk_check linux-reseau-dns OK "Serveur(s) DNS configuré(s) : ${liste}." "" "" "DNS"
}

nd_eval_resolution() {
  local statut="$1" adresses="$2" premiere
  if [[ "$statut" -eq 2 ]]; then
    tk_check linux-reseau-resolution NonVerifie "getent absent : résolution non testée." "" "" "DNS"
    return
  fi
  premiere="$(grep -v '^$' <<< "$adresses" | head -n 1 || true)"
  if [[ -n "$premiere" ]]; then
    tk_check linux-reseau-resolution OK "${ND_CIBLE} se résout en ${premiere}." "" "" "DNS"
    return
  fi
  tk_check linux-reseau-resolution Critique "Le nom ${ND_CIBLE} ne se résout pas." \
    "Les serveurs DNS n'ont pas répondu ou ne connaissent pas le nom : les sites et services désignés par un nom sont injoignables." \
    "Tester un serveur DNS précis avec « resolvectl query example.com » ou « getent hosts example.com »|Comparer avec une autre machine du même réseau|Escalader en N2 si le problème persiste" "DNS"
}

nd_eval_https() {
  local statut="$1" delai="$2"
  case "$statut" in
    0) tk_check linux-reseau-https OK "Connexion TCP vers ${ND_CIBLE} port 443 établie." "" "" "Internet" ;;
    2) tk_check linux-reseau-https NonVerifie "Commande timeout absente : connexion HTTPS non testée." "" "" "Internet" ;;
    *) tk_check linux-reseau-https Critique "Connexion TCP vers ${ND_CIBLE} port 443 impossible en ${delai} s." \
         "La machine ne peut pas ouvrir de connexion vers un site web sécurisé : pas d'accès Internet, pare-feu qui bloque la sortie, ou proxy obligatoire." \
         "Vérifier si un proxy est imposé (variables https_proxy, /etc/environment)|Comparer avec une autre machine du même réseau|Escalader en N2 (pare-feu ou proxy)" "Internet" ;;
  esac
}

# --- Point d'entrée ----------------------------------------------------------------------

nd_verifications() {
  local sortie statut passerelle ping_statut=1 delai_ms="" delai_ping delai_tcp
  delai_ping=$(( ($(tk_seuil PingDelaiMs) + 999) / 1000 ))
  delai_tcp=$(( ($(tk_seuil ConnexionDelaiMs) + 999) / 1000 ))
  sortie="$(nd_lire_adresses)"; statut=$?
  nd_eval_adresses "$statut" "$sortie"
  tk_progress 2 5 "Passerelle"
  passerelle="$(nd_lire_passerelle)"; statut=$?
  if [[ "$statut" -eq 0 && -n "$passerelle" ]]; then
    delai_ms="$(nd_lire_ping "$passerelle" "$delai_ping")"; ping_statut=$?
  fi
  nd_eval_passerelle "$statut" "$passerelle" "$ping_statut" "$delai_ms"
  sortie="$(nd_lire_dns)"; statut=$?
  nd_eval_dns "$statut" "$sortie"
  tk_progress 4 5 "Résolution et HTTPS"
  sortie="$(nd_lire_resolution "$ND_CIBLE")"; statut=$?
  nd_eval_resolution "$statut" "$sortie"
  nd_lire_tcp "$ND_CIBLE" 443 "$delai_tcp"; statut=$?
  nd_eval_https "$statut" "$delai_tcp"
}

main() {
  local rapport="txt" simulation="${TK_DRY_RUN:-0}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) simulation=1 ;;
      --force) ;;
      --report)
        rapport="${2:-}"
        shift
        ;;
      -h | --help) nd_usage; return 0 ;;
      *)
        printf 'Option inconnue : %s\n\n' "$1" >&2
        nd_usage >&2
        return 2
        ;;
    esac
    shift
  done
  case "$rapport" in
    txt | none) ;;
    *) printf 'Format de rapport inconnu : %s (txt ou none)\n' "$rapport" >&2; return 2 ;;
  esac
  if [[ "$(uname -s 2>/dev/null)" != "Linux" ]]; then
    printf '[X] Ce module est réservé à Linux.\n' >&2
    return 2
  fi
  local racine="${TK_ROOT:-$(cd -- "${TK_MODULE_DIR}/../.." && pwd -P)}"
  tk_init_env "$racine" || return 1
  if [[ "$simulation" == "1" ]]; then
    tk_log INFO "Simulation : ce module ne fait que lire, la lecture a lieu normalement."
  fi
  tk_diagnostic_begin "$ND_TITRE"
  nd_verifications
  tk_diagnostic_end "$ND_TITRE" "$rapport"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
