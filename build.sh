#!/bin/zsh
# Builds and packages "build/Tono.app".  Usage: ./build.sh [--install]
set -euo pipefail
cd "$(dirname "$0")"

# Universal binary (Apple silicon + Intel) needs full Xcode; with only the Command Line Tools, build for this Mac.
if [[ "$(xcode-select -p 2>/dev/null)" == *Xcode*.app* ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN=.build/apple/Products/Release/Tono
else
  swift build -c release
  BIN=.build/release/Tono
fi
APP="build/Tono.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"

if [[ ! -f Resources/AppIcon.icns ]]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/Artwork/ "$APP/Contents/Resources/"          # device artwork
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/" # translations

# Ad-hoc signature: TCC needs a stable identity to remember the audio permission.
codesign --force --deep --sign - --identifier com.valleyinc.tono "$APP"
echo "OK: $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/Tono.app"
  cp -R "$APP" /Applications/
  echo "Installed in /Applications/Tono.app"
fi
