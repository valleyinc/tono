<p align="center"><img src="docs/icon.png" width="128" alt="Tono icon"></p>

<h1 align="center">Tono</h1>

<p align="center"><b>A native macOS equalizer for your headphones — that doesn't fall apart on calls.</b><br>
No virtual audio driver. No kernel extension. Just a menu bar app.</p>

<p align="center"><img src="docs/demo.gif" width="820" alt="Tono switching presets while the live spectrum plays"></p>

## Why Tono

Most Mac equalizers sound great until a WhatsApp, FaceTime or Zoom call starts. Then two things happen:

- **Your music gets ducked.** macOS lowers every other app during a call. Tono measures the ducking and
  compensates for it, so your audio stays at the level you set — and returns smoothly when the call ends.
- **Your headphones drop to phone quality.** When a Bluetooth headset's microphone becomes the input, it
  switches to the hands-free profile (16 kHz, mono). Tono can keep the headset mic out of the way and use your
  Mac's microphone instead, so the headphones stay in high-quality stereo.

## Features

- **10-band EQ** (31 Hz – 16 kHz, ±12 dB) with a draggable curve and a **live spectrum** synced to what you hear
  (Bluetooth latency is compensated).
- **13 presets** plus your own, with A/B compare (⌘B), preamp and automatic clipping protection.
- **Works with any output** — Bluetooth headphones, AirPods, USB interfaces, HDMI, built-in speakers — and
  follows the system output by default.
- **Connect or disconnect** your Bluetooth headphones from the app.
- **Menu bar panel** with on/off, preset and quick bass / voice / treble controls. The Dock and menu bar icons
  follow the connected device.
- **9 languages:** English, Português (Brasil), Español, Français, Deutsch, Italiano, 日本語, 한국어, 简体中文.

## Install

Requires **macOS 14.2 or later**. Runs natively on both Apple silicon and Intel Macs (universal binary).

> **Linux and Windows:** a preview of Tono for both lives in [`desktop/`](desktop/) (PipeWire on Linux,
> Equalizer APO on Windows).

**One-line install (recommended)** — paste in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/valleyinc/tono/main/install.sh | sh
```

It downloads the latest release, verifies its SHA-256 checksum, installs Tono in Applications and opens it.
Read [`install.sh`](install.sh) first if you like — it's short.

**Build from source** — needs the Xcode Command Line Tools (`xcode-select --install`):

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

## How it works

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

## Project layout

| Path | What |
|---|---|
| `Sources/Equalizer/TapEQEngine.swift` | process tap, aggregate device, latency |
| `Sources/Equalizer/EQProcessor.swift` | real-time DSP (biquads, preamp, limiter) |
| `Sources/Equalizer/EQModel.swift` | state, presets, persistence |
| `Sources/Equalizer/*Card.swift`, `Views.swift` | SwiftUI interface |
| `scripts/translations.py` | translation table → `Resources/Localization` |
| `scripts/make-artwork.swift` | draws the headphones illustration |
| `desktop/` | Tono for Linux and Windows (Tauri + Rust) — see its [README](desktop/README.md) |

**Translations.** Keys are the English strings in the code. Edit `scripts/translations.py` and run
`python3 scripts/translations.py`. A new language also needs its code in `CFBundleLocalizations`
(`Resources/Info.plist`) and in `SettingsView.languages`.

**Upgrading.** Presets and settings from earlier builds (`com.vdeserto.equalizer`,
`com.vdeserto.qcyequalizer`) are imported on first launch.

## License

[MIT](LICENSE) © 2026 Valley Inc.
