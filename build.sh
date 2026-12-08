#!/bin/zsh
# Compila e empacota "build/Tono.app".  Uso: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="build/Tono.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Tono "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"

if [[ ! -f Resources/AppIcon.icns ]]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Artwork/ "$APP/Contents/Resources/"          # fotos de aparelhos conhecidos (opcional)
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/" # textos traduzidos

# Assinatura ad-hoc: o TCC precisa de uma identidade estável para lembrar a permissão de áudio.
codesign --force --deep --sign - --identifier com.valleyinc.tono "$APP"
echo "OK: $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/Tono.app"
  cp -R "$APP" /Applications/
  echo "Instalado em /Applications/Tono.app"
fi
