#!/bin/sh
# Runs the Linux container with capped resources (2 GB RAM, 2 CPUs, 2 compiler jobs, no debug info) so
# building Tauri doesn't starve the host. Usage (from anywhere): desktop/docker/test.sh [test|build|shell]
set -eu
cd "$(dirname "$0")/.."
docker build -q -t tono-linux docker >/dev/null
exec docker run --rm --memory=2g --memory-swap=3g --cpus=2 \
  -e CARGO_BUILD_JOBS=2 -e CARGO_PROFILE_DEV_DEBUG=0 -e CARGO_INCREMENTAL=0 \
  -v "$PWD:/src" -v tono-cargo:/usr/local/cargo/registry -v tono-target:/src/src-tauri/target \
  tono-linux "${@:-test}"
