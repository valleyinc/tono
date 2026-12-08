<p align="center"><img src="docs/icon.png" width="128" alt="Tono icon"></p>

<h1 align="center">Tono</h1>

<p align="center"><b>A system-wide equalizer for your headphones — that doesn't fall apart on calls.</b><br>
Native on macOS: no virtual audio driver, no kernel extension, just a menu bar app.<br>
Also on <b>Linux</b> and <b>Windows</b> (preview).</p>

<p align="center"><a href="https://github.com/valleyinc/tono/releases"><b>Download</b></a> ·
<a href="#install">Install</a> · <a href="#how-it-works">How it works</a> · <a href="#development">Development</a></p>

<p align="center"><img src="docs/demo.gif" width="820" alt="Tono switching presets while the live spectrum plays"></p>

## Why Tono

Most Mac equalizers sound great until a WhatsApp, FaceTime or Zoom call starts. Then two things happen:

- **Your music gets ducked.** macOS lowers every other app during a call. Tono measures the ducking and
  compensates for it, so your audio stays at the level you set — and returns smoothly when the call ends.
- **Your headphones drop to phone quality.** When a Bluetooth headset's microphone becomes the input, it
  switches to the hands-free profile (16 kHz, mono). Tono can keep the headset mic out of the way and use your
  Mac's microphone instead, so the headphones stay in high-quality stereo.

## Features

On every platform:

- **10-band EQ** (31 Hz – 16 kHz, ±12 dB) with a draggable curve.
- **13 presets** plus your own, quick **bass / voice / treble** controls, A/B compare, preamp and automatic
  clipping protection.
- **Works with any output** and follows the system output by default.
- Keeps running from the menu bar / system tray when the window is closed.

On macOS, also:

- A **live spectrum** synced to what you hear (Bluetooth latency is compensated).
- **Call compensation** and the **stereo-headset** option described above.
- **Connect or disconnect** your Bluetooth headphones from the app; the Dock and menu bar icons follow the
  connected device.
- **9 languages:** English, Português (Brasil), Español, Français, Deutsch, Italiano, 日本語, 한국어, 简体中文.
  (Linux and Windows are in English for now.)

## Install

### macOS

Requires **macOS 14.2 or later**, on Apple silicon or Intel (universal binary).

**One-line install (recommended)** — paste in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/valleyinc/tono/main/install.sh | sh
```

It downloads the latest release, verifies its SHA-256 checksum, installs Tono in Applications and opens it.
Read [`install.sh`](install.sh) first if you like — it's short.

**Build from source** — needs Xcode or the Command Line Tools (`xcode-select --install`). With full Xcode the
build is universal; with only the Command Line Tools it targets your Mac's own architecture.

```sh
git clone https://github.com/valleyinc/tono.git && cd tono
./build.sh --install                           # builds and copies Tono.app to /Applications
build/Tono.app/Contents/MacOS/Tono --selftest  # optional: DSP tests + a real pipeline run
```

**Manual download** — get the zip from [Releases](https://github.com/valleyinc/tono/releases). Builds aren't
notarized yet, so the first time macOS says it can't verify the app: click **Done**, then **System Settings ›
Privacy & Security › Open Anyway**.

On first use macOS asks for permission to record system audio — that's how Tono reads the sound to equalize
it. Nothing is recorded or sent anywhere.

Release builds (Developer ID signing and notarization): see `scripts/release.sh`.

### Linux (preview)

Needs **PipeWire** — the default on Ubuntu 22.10+, Fedora 34+, Debian 12+ and most recent distros. Download
from [Releases](https://github.com/valleyinc/tono/releases) (x64):

- **Debian / Ubuntu:** `sudo apt install ./Tono_<version>_amd64.deb`
- **Fedora / openSUSE:** `sudo dnf install ./Tono-<version>-1.x86_64.rpm`
- **Any distro:** the `.AppImage` — `chmod +x Tono_*.AppImage` and run it.

While the EQ is on, Tono adds a **Tono Equalizer** output and makes it the default; turning it off restores
your previous output.

### Windows (preview)

Windows 10/11, x64. Tono uses [Equalizer APO](https://sourceforge.net/projects/equalizerapo/) to process the
system sound:

1. Install Equalizer APO, select your output device in its Configurator and restart Windows.
2. Run `Tono_<version>_x64-setup.exe` from [Releases](https://github.com/valleyinc/tono/releases). It isn't
   code-signed yet, so SmartScreen may warn: click **More info › Run anyway**.

Checksums for the Linux and Windows installers: `Tono-<version>-desktop.sha256`. These builds are new (x64
only) and haven't been tried on much hardware yet — [issues](https://github.com/valleyinc/tono/issues) are
welcome.

## How it works

### macOS

```
apps ──► process tap on the output device (muted) ──► private aggregate device
     ──► IOProc: preamp → 10 biquads → soft clip ──► headphones
```

The tap mutes the original audio while Tono reads it, and excludes Tono itself (no feedback). It is created
for the output device, so it runs at the device's own sample rate — no resampling, so "Original" sounds like
the source. The aggregate device only uses the output side, so the EQ never opens a Bluetooth microphone.

**Call compensation.** During a call the HAL ducks Tono's own output. A second, unmuted tap on Tono's process
measures how much is left, and the engine applies the inverse gain. It only runs while `CallDetector` sees
another process both capturing and playing audio, and fades out when the call ends. Measured with a simulated
call: −33 dB without compensation, −3 dB with it, and no overshoot when the call ends.

### Linux and Windows

A small [Tauri](https://tauri.app) app: the core is Rust (`desktop/src-tauri/`), the UI plain HTML/CSS/JS
(`desktop/ui/`). Same bands, Q, presets and headroom rule as the Mac app, so a preset sounds the same everywhere.

| | Engine | What Tono does |
|---|---|---|
| **Linux** | [PipeWire](https://pipewire.org) filter-chain | Runs a private filter (`pipewire -c`) that shows up as the **Tono Equalizer** output, makes it the default and sends the equalized sound to your real device. Gains change live with `pw-cli`. The filter dies with the app and the previous output is restored. |
| **Windows** | [Equalizer APO](https://sourceforge.net/projects/equalizerapo/) | Writes its filters to `tono.txt` in APO's config folder and adds `Include: tono.txt` to `config.txt` once; APO reloads them instantly. The devices it processes are chosen in APO's Configurator. |

Linux needs `pw-cli`, `pw-dump` and `pw-metadata` (package `pipewire-bin` on Debian/Ubuntu; the `.deb` depends
on it).

## Development

### Project layout

| Path | What |
|---|---|
| `Sources/Equalizer/TapEQEngine.swift` | process tap, aggregate device, latency |
| `Sources/Equalizer/EQProcessor.swift` | real-time DSP (biquads, preamp, limiter) |
| `Sources/Equalizer/EQModel.swift` | state, presets, persistence |
| `Sources/Equalizer/*Card.swift`, `Views.swift` | SwiftUI interface |
| `scripts/translations.py` | translation table → `Resources/Localization` |
| `scripts/make-artwork.swift` | draws the headphones illustration |
| `desktop/src-tauri/src/eq.rs` | Linux/Windows: bands, presets, tone controls, headroom (mirrors `EQModel.swift`) |
| `desktop/src-tauri/src/core.rs` | Linux/Windows: app state, persistence, command logic |
| `desktop/src-tauri/src/backend/` | `pipewire.rs` (Linux engine), `apo.rs` (Windows engine) |
| `desktop/src-tauri/src/lib.rs` | Tauri window, tray and commands |
| `desktop/ui/` | Linux/Windows interface (`curve.js` draws the graph; `mock.js` only for browser previews) |
| `desktop/docker/` | Linux test environment and the tone probe used by the live PipeWire test |

### Linux and Windows

```sh
# UI preview in any browser, with a mock core (no Rust needed)
python3 -m http.server -d desktop/ui 8765   # → http://127.0.0.1:8765

# Linux tests in Docker, capped at 2 GB RAM / 2 CPUs (includes a live PipeWire test that measures the output)
desktop/docker/test.sh

# Run the app (on Linux or Windows, with Rust and Node installed)
cd desktop && npx @tauri-apps/cli@2 dev
```

CI (`.github/workflows/desktop.yml`) tests on Ubuntu and Windows for every change under `desktop/`, and builds
the installers for releases (or by hand from the Actions tab).

### Notes

**Translations.** Keys are the English strings in the code. Edit `scripts/translations.py` and run
`python3 scripts/translations.py`. A new language also needs its code in `CFBundleLocalizations`
(`Resources/Info.plist`) and in `SettingsView.languages`.

**Upgrading.** Presets and settings from earlier builds (`com.vdeserto.equalizer`,
`com.vdeserto.qcyequalizer`) are imported on first launch.

## License

[MIT](LICENSE) © 2026 Valley Inc.
