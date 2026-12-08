#!/bin/sh
# Starts a headless PipeWire session with a fake stereo speaker, then runs the requested task:
#   test   cargo test, including the PipeWire integration tests (default)
#   build  release build of the app (no bundle)
#   shell  interactive shell with PipeWire running
set -eu
export XDG_RUNTIME_DIR=/tmp/xdg && mkdir -p -m 700 "$XDG_RUNTIME_DIR"
mkdir -p ~/.config/pipewire/pipewire.conf.d
cat > ~/.config/pipewire/pipewire.conf.d/fake-speakers.conf <<'CONF'
context.objects = [
  { factory = adapter
    args = { factory.name = support.null-audio-sink node.name = fake_speakers node.description = "Fake Speakers"
             media.class = Audio/Sink audio.position = [ FL FR ] audio.rate = 48000 monitor.channel-volumes = true } }
]
CONF
export DBUS_SESSION_BUS_ADDRESS="$(dbus-daemon --session --fork --print-address)"
pipewire >/tmp/pipewire.log 2>&1 &
sleep 1
wireplumber >/tmp/wireplumber.log 2>&1 &
sleep 2

cd "${TONO_SRC:-/src}/src-tauri" # TONO_SRC: the desktop folder (CI runs this script without Docker)
case "${1:-test}" in
  test)  cargo test -- --include-ignored --test-threads=1 ;;
  build) cargo build --release ;;
  shell) exec bash ;;
  *)     exec "$@" ;;
esac
