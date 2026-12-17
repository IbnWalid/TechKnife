#!/usr/bin/env bats
# Tests de tools/test-windows.sh, sans Windows : prérequis absents et
# protection de la suppression du dossier temporaire.

setup() {
  RACINE="$(cd "${BATS_TEST_DIRNAME}/../.." && pwd)"
  SCRIPT="${RACINE}/tools/test-windows.sh"
  TEMP_FACTICE="${BATS_TEST_TMPDIR}/Temp"
  mkdir -p "$TEMP_FACTICE"
  # Charge les fonctions sans lancer main (point d'entrée protégé).
  # shellcheck source=../../tools/test-windows.sh
  source "$SCRIPT"
}

@test "powershell.exe introuvable : message clair et code 2" {
  # PATH réduit aux outils système : powershell.exe (sous /mnt/c) n'y est pas.
  PATH="/usr/bin:/bin" run bash "$SCRIPT"
  [ "$status" -eq 2 ]
  [[ "$output" == *"powershell.exe ou wslpath introuvable"* ]]
}

@test "suppression : supprime un dossier techknife sous le TEMP" {
  cible="${TEMP_FACTICE}/techknife-tests-abc123"
  mkdir -p "$cible/sous"
  run supprimer_copie "$cible" "$TEMP_FACTICE"
  [ "$status" -eq 0 ]
  [ ! -e "$cible" ]
}

@test "suppression : refuse un chemin vide" {
  run supprimer_copie "" "$TEMP_FACTICE"
  [ "$status" -ne 0 ]
  [ -d "$TEMP_FACTICE" ]
}

@test "suppression : refuse un TEMP vide" {
  cible="${TEMP_FACTICE}/techknife-tests-abc123"
  mkdir -p "$cible"
  run supprimer_copie "$cible" ""
  [ "$status" -ne 0 ]
  [ -d "$cible" ]
}

@test "suppression : refuse un dossier hors du TEMP" {
  cible="${BATS_TEST_TMPDIR}/ailleurs/techknife-tests-abc123"
  mkdir -p "$cible"
  run supprimer_copie "$cible" "$TEMP_FACTICE"
  [ "$status" -ne 0 ]
  [ -d "$cible" ]
}

@test "suppression : refuse une remontée '..' hors du TEMP" {
  cible="${BATS_TEST_TMPDIR}/ailleurs/techknife-tests-abc123"
  mkdir -p "$cible"
  run supprimer_copie "${TEMP_FACTICE}/../ailleurs/techknife-tests-abc123" "$TEMP_FACTICE"
  [ "$status" -ne 0 ]
  [ -d "$cible" ]
}

@test "suppression : refuse un dossier sans 'techknife' dans son nom" {
  cible="${TEMP_FACTICE}/autre-dossier"
  mkdir -p "$cible"
  run supprimer_copie "$cible" "$TEMP_FACTICE"
  [ "$status" -ne 0 ]
  [ -d "$cible" ]
}

@test "suppression : refuse le TEMP lui-même" {
  run supprimer_copie "$TEMP_FACTICE" "$TEMP_FACTICE"
  [ "$status" -ne 0 ]
  [ -d "$TEMP_FACTICE" ]
}

@test "moteurs : powershell.exe seul quand pwsh.exe est absent" {
  local bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "$bin"
  printf '#!/bin/sh\nexit 0\n' > "${bin}/powershell.exe"
  chmod +x "${bin}/powershell.exe"
  PATH="$bin" run moteurs_windows
  [ "$status" -eq 0 ]
  [ "$output" = "powershell.exe" ]
}

@test "moteurs : pwsh.exe ajouté quand il est présent" {
  local bin="${BATS_TEST_TMPDIR}/bin"
  mkdir -p "$bin"
  printf '#!/bin/sh\nexit 0\n' > "${bin}/powershell.exe"
  printf '#!/bin/sh\nexit 0\n' > "${bin}/pwsh.exe"
  chmod +x "${bin}/powershell.exe" "${bin}/pwsh.exe"
  PATH="$bin" run moteurs_windows
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "powershell.exe" ]
  [ "${lines[1]}" = "pwsh.exe" ]
}

@test "moteurs : chaque moteur est lancé, même s'il lit l'entrée standard" {
  local bin="${BATS_TEST_TMPDIR}/bin" trace="${BATS_TEST_TMPDIR}/lances"
  mkdir -p "$bin"
  # Moteurs factices : vident l'entrée standard (comme powershell.exe) et notent leur nom.
  for m in powershell.exe pwsh.exe; do
    printf '#!/bin/sh\ncat > /dev/null\necho %s >> "%s"\nexit 0\n' "$m" "$trace" > "${bin}/${m}"
    chmod +x "${bin}/${m}"
  done
  PATH="$bin:/usr/bin:/bin" run lancer_moteurs 'C:\factice\Invoke-Tests.ps1'
  [ "$status" -eq 0 ]
  grep -qx 'powershell.exe' "$trace"
  grep -qx 'pwsh.exe' "$trace"
}

@test "moteurs : pwsh.exe sans Pester 6 utilise celui de Windows PowerShell, sans rien installer" {
  local bin="${BATS_TEST_TMPDIR}/bin" trace="${BATS_TEST_TMPDIR}/lances"
  mkdir -p "$bin"
  # powershell.exe : donne le dossier de son Pester 6 quand on le demande.
  cat > "${bin}/powershell.exe" <<'FACTICE'
#!/usr/bin/env bash
[[ "$*" == *ModuleBase* ]] && printf '%s\r\n' 'C:\Modules\Pester\6.3.0'
exit 0
FACTICE
  # pwsh.exe : n'a pas Pester 6 (code 3 à la question), note ses autres lancements.
  printf '#!/bin/sh\ncase "$*" in *ListAvailable*) exit 3;; esac\nprintf "%%s\\n" "$*" >> "%s"\nexit 0\n' "$trace" > "${bin}/pwsh.exe"
  chmod +x "${bin}/powershell.exe" "${bin}/pwsh.exe"
  PATH="$bin:/usr/bin:/bin" run lancer_moteurs 'C:\factice\Invoke-Tests.ps1'
  [ "$status" -eq 0 ]
  grep -qF -- "-PesterPath 'C:\Modules\Pester\6.3.0'" "$trace"
}

@test "moteurs : pwsh.exe signalé et ignoré si aucun Pester 6 n'est trouvé" {
  local bin="${BATS_TEST_TMPDIR}/bin" trace="${BATS_TEST_TMPDIR}/lances"
  mkdir -p "$bin"
  printf '#!/bin/sh\nexit 0\n' > "${bin}/powershell.exe"
  printf '#!/bin/sh\ncase "$*" in *ListAvailable*) exit 3;; esac\necho x >> "%s"\nexit 0\n' "$trace" > "${bin}/pwsh.exe"
  chmod +x "${bin}/powershell.exe" "${bin}/pwsh.exe"
  PATH="$bin:/usr/bin:/bin" run lancer_moteurs 'C:\factice\Invoke-Tests.ps1'
  [ "$status" -eq 0 ]
  [[ "$output" == *"pwsh.exe ignoré"* ]]
  [ ! -e "$trace" ]
}
