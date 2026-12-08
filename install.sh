#!/bin/sh
# Installs the latest Tono release:
#   curl -fsSL https://raw.githubusercontent.com/valleyinc/tono/main/install.sh | sh
#
# Downloads the release zip, checks its SHA-256, installs Tono.app in /Applications (or ~/Applications when
# /Applications isn't writable) and opens it. Files fetched with curl aren't quarantined, so macOS opens the
# app without the "can't be verified" prompt.
#
# Options (environment): TONO_VERSION=v1.0.0 to pin a release, TONO_DIR=<folder> to choose where to install,
# TONO_NO_OPEN=1 to skip opening the app.
set -eu

REPO="valleyinc/tono"
say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf '\033[31mError:\033[0m %s\n' "$*" >&2; exit 1; }

# --- requirements ---------------------------------------------------------------------------------------
[ "$(uname -s)" = "Darwin" ] || die "Tono runs on macOS only."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ] || die "Tono currently requires a Mac with Apple silicon."
os=$(sw_vers -productVersion)
major=${os%%.*}; rest=${os#*.}; minor=${rest%%.*}
[ "$rest" = "$os" ] && minor=0
if [ "$major" -lt 14 ] || { [ "$major" -eq 14 ] && [ "$minor" -lt 2 ]; }; then
  die "Tono requires macOS 14.2 or later (this Mac has $os)."
fi

# --- find the release -----------------------------------------------------------------------------------
if [ -n "${TONO_VERSION:-}" ]; then
  api="https://api.github.com/repos/$REPO/releases/tags/$TONO_VERSION"
else
  api="https://api.github.com/repos/$REPO/releases?per_page=1" # newest release, pre-releases included
fi
urls=$(curl -fsSL "$api" | grep -o '"browser_download_url": *"[^"]*"' | sed 's/.*"\(https[^"]*\)"$/\1/') \
  || die "Couldn't reach GitHub."
zip_url=$(printf '%s\n' "$urls" | grep '\.zip$' | head -n 1)
sum_url=$(printf '%s\n' "$urls" | grep '\.zip\.sha256$' | head -n 1)
[ -n "$zip_url" ] || die "No release download found."
[ -n "$sum_url" ] || die "The release has no checksum file."

# --- download and verify --------------------------------------------------------------------------------
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
say "Downloading $(basename "$zip_url")"
curl -fL --progress-bar -o "$tmp/Tono.zip" "$zip_url"
expected=$(curl -fsSL "$sum_url" | awk '{print $1}')
actual=$(shasum -a 256 "$tmp/Tono.zip" | awk '{print $1}')
[ -n "$expected" ] && [ "$expected" = "$actual" ] || die "Checksum mismatch — the download may be corrupted."
say "Checksum verified"
ditto -x -k "$tmp/Tono.zip" "$tmp/unzipped"
[ -d "$tmp/unzipped/Tono.app" ] || die "Tono.app not found in the download."

# --- install --------------------------------------------------------------------------------------------
dest="${TONO_DIR:-/Applications}"
if [ -z "${TONO_DIR:-}" ] && [ ! -w "$dest" ]; then dest="$HOME/Applications"; fi
mkdir -p "$dest"
if pgrep -xq Tono; then
  say "Quitting the running Tono"
  osascript -e 'quit app "Tono"' >/dev/null 2>&1 || true
  sleep 1
fi
rm -rf "$dest/Tono.app"
ditto "$tmp/unzipped/Tono.app" "$dest/Tono.app"
xattr -dr com.apple.quarantine "$dest/Tono.app" 2>/dev/null || true
say "Installed in $dest/Tono.app"

[ -n "${TONO_NO_OPEN:-}" ] || open "$dest/Tono.app"
say "Done. Tono lives in the menu bar; macOS will ask once for permission to capture system audio."
