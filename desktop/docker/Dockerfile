# Linux build and test environment for Tono Desktop: Rust, Tauri's system libraries and a headless PipeWire.
# Usage (from the repository root):
#   docker build -t tono-linux desktop/docker
#   desktop/docker/test.sh   (runs it with capped RAM/CPU)
FROM rust:1-bookworm

RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev librsvg2-dev libssl-dev \
      pipewire pipewire-bin wireplumber dbus xvfb python3 \
    && rm -rf /var/lib/apt/lists/*

COPY run.sh /usr/local/bin/tono-run
RUN chmod +x /usr/local/bin/tono-run
WORKDIR /src
ENTRYPOINT ["tono-run"]
