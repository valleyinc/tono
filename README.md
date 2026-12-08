<p align="center"><img src="docs/icon.png" width="128" alt="Tono icon"></p>

<h1 align="center">Tono</h1>

<p align="center"><b>A system-wide equalizer for your headphones — that doesn't fall apart on calls.</b><br>
macOS · Linux · Windows</p>

<p align="center"><a href="https://github.com/valleyinc/tono/releases"><b>Download</b></a> ·
<a href="#install">Install</a> · <a href="#how-it-works">How it works</a> · <a href="#development">Development</a></p>

<p align="center"><img src="docs/demo.gif" width="820" alt="Tono switching presets while the live spectrum plays"></p>

## Features

- **10-band EQ** (31 Hz – 16 kHz, ±12 dB) with a draggable curve.
- **13 presets** plus your own, quick bass / voice / treble, A/B compare, preamp and clipping protection.
- Works with **any output**; runs from the menu bar / tray.

**macOS only:**

- **Calls stay loud** — Tono cancels the ducking macOS applies during WhatsApp, FaceTime or Zoom calls.
- **Headphones stay in stereo** — keeps a Bluetooth headset's mic from dropping it to phone quality.
- Live spectrum, Bluetooth connect/disconnect, 9 languages. No virtual driver, no kernel extension.

## Install

### macOS

macOS 14.2+, Apple silicon or Intel.

```sh
curl -fsSL https://raw.githubusercontent.com/valleyinc/tono/main/install.sh | sh
```

Or download the zip from [Releases](https://github.com/valleyinc/tono/releases) — it isn't notarized yet, so the first time click **Done**, then **System Settings › Privacy & Security › Open Anyway**.

macOS asks once for permission to record system audio: that's how Tono reads the sound. Nothing is recorded.

<br>

---

### Linux <sup>preview</sup>

> New and not yet tried on much hardware — [issues](https://github.com/valleyinc/tono/issues) welcome.

x64, with PipeWire (Ubuntu 22.10+, Fedora 34+, Debian 12+). From [Releases](https://github.com/valleyinc/tono/releases):

| Distro | Install |
|---|---|
| Debian / Ubuntu | `sudo apt install ./Tono_<version>_amd64.deb` |
| Fedora / openSUSE | `sudo dnf install ./Tono-<version>-1.x86_64.rpm` |
| Any | `chmod +x Tono_<version>_amd64.AppImage` and run it |

<br>

---

### Windows <sup>preview</sup>

> New and not yet tried on much hardware — [issues](https://github.com/valleyinc/tono/issues) welcome.

Windows 10/11, x64. Install [Equalizer APO](https://sourceforge.net/projects/equalizerapo/) first (select your output in its Configurator, then restart). Then run `Tono_<version>_x64-setup.exe` from [Releases](https://github.com/valleyinc/tono/releases) — if SmartScreen warns, **More info › Run anyway**.

## How it works

### macOS

```
apps ──► process tap on the output device (muted) ──► private aggregate device
     ──► IOProc: preamp → 10 biquads → soft clip ──► headphones
```

The tap runs at the device's own sample rate (no resampling) and never opens a Bluetooth microphone. During a call, a second tap measures how much macOS ducked Tono and the engine applies the inverse gain.

<br>

---

### Linux and Windows

A [Tauri](https://tauri.app) app (Rust core, HTML/CSS/JS UI) with the same bands and presets as the Mac app.

- **Linux:** a PipeWire filter-chain becomes the **Tono Equalizer** output and feeds your real device. Turning the EQ off restores your previous output.
- **Windows:** Tono writes its filters to Equalizer APO's config (`tono.txt`), which applies them instantly.

## Development

```sh
./build.sh --install                     # macOS: build and copy Tono.app to /Applications
build/Tono.app/Contents/MacOS/Tono --selftest

python3 -m http.server -d desktop/ui 8765  # Linux/Windows UI preview in a browser (mock core)
desktop/docker/test.sh                     # Linux tests in Docker, with a live PipeWire test
cd desktop && npx @tauri-apps/cli@2 dev    # run the Linux/Windows app (needs Rust + Node)
```

| Path | |
|---|---|
| `Sources/Equalizer/` | macOS app (SwiftUI, Core Audio tap, DSP) |
| `desktop/src-tauri/` | Linux/Windows core: EQ model, PipeWire and Equalizer APO engines |
| `desktop/ui/` | Linux/Windows interface |
| `scripts/` | icon, artwork, translations, signed release builds |

CI builds and tests Linux and Windows on every change and attaches the installers to releases. Translations live in `scripts/translations.py`.

## License

[MIT](LICENSE) © 2026 Valley Inc.
