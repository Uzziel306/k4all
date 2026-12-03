#!/bin/bash
# Instala Kindle 4 All desde el último release de GitHub:
#   curl -fsSL https://raw.githubusercontent.com/Uzziel306/k4all/main/instalar.sh | bash
# Baja el .dmg con curl (sin la marca de "descargado de internet", así macOS no
# pide permiso), verifica su huella SHA-256 contra la publicada en el release,
# lo copia a Aplicaciones y abre la app. No usa sudo ni Homebrew.
set -euo pipefail

base="https://github.com/Uzziel306/k4all/releases/latest/download"
app_name="Kindle 4 All.app"

say() { printf '\033[1m%s\033[0m\n' "$*"; }
fail() {
  printf '\033[31mNo se pudo instalar: %s\033[0m\n' "$*" >&2
  exit 1
}

[ "$(uname -s)" = Darwin ] || fail "esta app es solo para Mac."
[ "$(uname -m)" = arm64 ] || fail "necesita una Mac con chip Apple (M1 o más nuevo)."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || fail "necesita macOS 14 o más nuevo (tienes $(sw_vers -productVersion))."

work="$(mktemp -d)"
mnt="$work/volumen"
cleanup() {
  hdiutil detach "$mnt" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

say "Descargando Kindle 4 All..."
curl -fL --progress-bar -o "$work/Kindle-4-All.dmg" "$base/Kindle-4-All.dmg" || fail "no pude descargar el instalador."
curl -fsSL -o "$work/Kindle-4-All.dmg.sha256" "$base/Kindle-4-All.dmg.sha256" || fail "no pude descargar la huella del instalador."

say "Verificando que el instalador no esté alterado..."
expected="$(awk '{print $1}' "$work/Kindle-4-All.dmg.sha256")"
actual="$(shasum -a 256 "$work/Kindle-4-All.dmg" | awk '{print $1}')"
[ -n "$expected" ] && [ "$expected" = "$actual" ] || fail "la huella SHA-256 no coincide; no se instaló nada."

mkdir -p "$mnt"
hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$work/Kindle-4-All.dmg" >/dev/null 2>&1 || fail "el instalador está dañado."

dest=/Applications
[ -w "$dest" ] || dest="$HOME/Applications"
mkdir -p "$dest"

# Si está abierta, se cierra para reemplazarla (los datos y el historial se conservan).
osascript -e 'tell application id "local.kindle-send" to quit' >/dev/null 2>&1 || true
sleep 1

say "Instalando en $dest..."
rm -rf "$dest/$app_name.nuevo"
ditto "$mnt/$app_name" "$dest/$app_name.nuevo"
rm -rf "${dest:?}/$app_name"
mv "$dest/$app_name.nuevo" "$dest/$app_name"
xattr -dr com.apple.quarantine "$dest/$app_name" 2>/dev/null || true

say "Listo. Abriendo Kindle 4 All; la primera vez un asistente prepara el antivirus y Calibre."
open "$dest/$app_name"
