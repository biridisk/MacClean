#!/bin/bash
# Compila MacClean.app: la ventana y la herramienta de línea de órdenes son el mismo ejecutable.
# Uso: ./compilar.sh                → compila, firma e instala en /Applications
#      ./compilar.sh --sin-instalar → solo la deja en .build/MacClean.app
set -euo pipefail
cd "$(dirname "$0")"
VERSION="0.4.3"
APP=".build/MacClean.app"
INSTALADA="/Applications/MacClean.app"

echo "▸ Compilando…"
swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/es.lproj"  # menús del sistema en castellano
cp "$(swift build -c release --show-bin-path)/macclean" "$APP/Contents/MacOS/MacClean"
strip -S "$APP/Contents/MacOS/MacClean"  # sin las rutas de este Mac que deja el enlazador
ICONOS="$(mktemp -d)"
trap 'rm -rf "$ICONOS"' EXIT
mkdir "$ICONOS/MacClean.iconset"
swift icono.swift "$ICONOS/MacClean.iconset"
iconutil -c icns "$ICONOS/MacClean.iconset" -o "$APP/Contents/Resources/MacClean.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>MacClean</string>
  <key>CFBundleDisplayName</key><string>MacClean</string>
  <key>CFBundleIdentifier</key><string>eus.macclean.app</string>
  <key>CFBundleExecutable</key><string>MacClean</string>
  <key>CFBundleIconFile</key><string>MacClean</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>CFBundleLocalizations</key><array><string>es</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Firma: Apple Development, si no el autofirmado «MacClean», si no ad hoc. MACCLEAN_SIGN_IDENTITY fuerza otra.
FIRMA="${MACCLEAN_SIGN_IDENTITY:-}"
IDENTIDADES="$(security find-identity -v -p codesigning)"
[[ -z "$FIRMA" ]] && FIRMA="$(awk -F'"' '/Apple Development:/{print $2; exit}' <<<"$IDENTIDADES")"
[[ -z "$FIRMA" ]] && grep -q '"MacClean"' <<<"$IDENTIDADES" && FIRMA="MacClean"
if [[ -z "$FIRMA" ]]; then
  echo "  ⚠ Sin certificado: firma ad hoc; macOS volverá a pedir los permisos tras cada compilación"
  FIRMA="-"
fi
codesign --force --deep --options runtime -s "$FIRMA" "$APP" || { echo "✗ No se ha podido firmar con «$FIRMA»"; exit 1; }
codesign --verify --deep "$APP"

if [[ "${1:-}" == "--sin-instalar" ]]; then
  echo "✓ Compilada en $PWD/$APP (sin instalar)"
  exit 0
fi

if pgrep -f "^$INSTALADA/Contents/MacOS/MacClean" >/dev/null; then
  echo "✗ MacClean está abierta: ciérrala (⌘Q) y vuelve a ejecutarlo. No se ha instalado nada."
  exit 1
fi
# Primero la copia entera y comprobada: si algo falla, la instalada sigue ahí.
NUEVA="$INSTALADA.nueva"
trap 'rm -rf "$ICONOS" "$NUEVA"' EXIT
rm -rf "$NUEVA"
ditto "$APP" "$NUEVA"
codesign --verify --deep "$NUEVA"
rm -rf "$INSTALADA.vieja"
[[ -e "$INSTALADA" ]] && mv "$INSTALADA" "$INSTALADA.vieja"
mv "$NUEVA" "$INSTALADA" || { mv "$INSTALADA.vieja" "$INSTALADA"; echo "✗ No se ha podido instalar: sigue la anterior"; exit 1; }
rm -rf "$INSTALADA.vieja"
codesign --verify --deep "$INSTALADA"
echo "✓ Instalada en $INSTALADA"
