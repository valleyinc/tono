# Tono for Linux and Windows

The same equalizer as the macOS app — 10 bands (31 Hz – 16 kHz, ±12 dB), the same 13 presets, quick tone
controls, preamp and automatic headroom — in a small [Tauri](https://tauri.app) app. The UI is plain
HTML/CSS/JS (`ui/`); the core is Rust (`src-tauri/`).

> **Status: preview** (x64 only). Linux is tested end to end against a real PipeWire in CI; Windows is
> unit-tested in CI. Neither has been tried on much real hardware yet — [issues](https://github.com/valleyinc/tono/issues) welcome.

## How the sound gets equalized

| | Engine | What Tono does |
|---|---|---|
| **Linux** | [PipeWire](https://pipewire.org) filter-chain | Runs a private filter (`pipewire -c`) that shows up as the **Tono Equalizer** output, makes it the default, and sends the equalized sound to your real device. Gains change live with `pw-cli`. The filter dies with the app and the default output is restored. |
| **Windows** | [Equalizer APO](https://sourceforge.net/projects/equalizerapo/) | Writes its filters to `tono.txt` in APO's config folder and adds `Include: tono.txt` to `config.txt` once; APO reloads them instantly. Pick the devices APO processes in its Configurator. |

Requirements: **Linux** with PipeWire (most distros since 2022: Ubuntu 22.10+, Fedora 34+, Debian 12+) and
`pw-cli`/`pw-dump`/`pw-metadata` (package `pipewire-bin` on Debian/Ubuntu). **Windows 10/11** with Equalizer APO.

## Install

Download from [Releases](https://github.com/valleyinc/tono/releases) (since 1.0.1):

| | File | |
|---|---|---|
| Debian / Ubuntu | `Tono_<version>_amd64.deb` | `sudo apt install ./Tono_<version>_amd64.deb` |
| Fedora / openSUSE | `Tono-<version>-1.x86_64.rpm` | `sudo dnf install ./Tono-<version>-1.x86_64.rpm` |
| Any distro | `Tono_<version>_amd64.AppImage` | `chmod +x` it and run |
| Windows 10/11 | `Tono_<version>_x64-setup.exe` | install [Equalizer APO](https://sourceforge.net/projects/equalizerapo/) first |

Checksums: `Tono-<version>-desktop.sha256`. The Windows installer isn't code-signed yet, so SmartScreen may
warn: **More info › Run anyway**.

## Develop

```sh
# UI preview in any browser, with a mock core (no Rust needed)
python3 -m http.server -d desktop/ui 8765   # → http://127.0.0.1:8765

# Linux tests in Docker, capped at 2 GB RAM / 2 CPUs (includes a live PipeWire test that measures the output)
desktop/docker/test.sh

# Run the app (Linux or Windows, with Rust and Node installed)
cd desktop && npx @tauri-apps/cli@2 dev
```

CI (`.github/workflows/desktop.yml`) runs the tests on Ubuntu and Windows for every change under `desktop/`,
and builds the installers for releases (or by hand from the Actions tab).

| Path | |
|---|---|
| `src-tauri/src/eq.rs` | bands, presets, tone controls, headroom — mirrors `Sources/Equalizer/EQModel.swift` |
| `src-tauri/src/core.rs` | app state, persistence, commands' logic |
| `src-tauri/src/backend/pipewire.rs` | Linux engine |
| `src-tauri/src/backend/apo.rs` | Windows engine |
| `src-tauri/src/lib.rs` | Tauri window, tray and commands |
| `ui/` | interface (`curve.js` draws the graph; `mock.js` is only for browser previews) |
| `docker/` | Linux test environment and the tone probe used by the live test |
