import CoreAudio
import SwiftUI

// Main window and shared pieces. Each card lives in its own file:
// DeviceCard, SettingsCards (sound + calls), EqualizerCard, Controls (slider, switch, ⓘ) and SettingsView (⌘,).

// MARK: - Formatting

func freqNumber(_ f: Double) -> String { f >= 1000 ? "\(Int(f / 1000))" : "\(Int(f))" }
func freqUnit(_ f: Double) -> String { f >= 1000 ? "kHz" : "Hz" }
func freqShort(_ f: Double) -> String { f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))" }

/// "+4.5" · "−3" · "0" — follows the system decimal separator and uses the typographic minus sign.
func dbLabel(_ v: Double) -> String {
    let r = (v * 10).rounded() / 10
    if abs(r) < 0.05 { return "0" }
    let s = abs(r).formatted(.number.precision(.fractionLength(0...1)))
    return (r > 0 ? "+" : "\u{2212}") + s
}

// MARK: - Glass with fallback

extension View {
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }

    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) }
        } else {
            if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
        }
    }

    /// Content surface: a subtle fill that follows light/dark mode, no border.
    func contentPanel() -> some View {
        background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

/// Image and description of the output device: an illustration for headphones;
/// for everything else, an SF Symbol chosen by name and connection type.
enum DeviceArtwork {
    /// Original illustration (scripts/make-artwork.swift) for any headphones; everything else uses SF Symbols.
    /// No manufacturer photos in the project.
    static func photo(for d: OutputDevice?) -> NSImage? {
        guard let d, isHeadphones(d) else { return nil }
        return NSImage(named: "Headphones")
    }

    /// Over-ear headphones: AirPods Max/headphones by name; Bluetooth in general, except speakers and earbuds.
    static func isHeadphones(_ d: OutputDevice) -> Bool {
        let n = d.name.lowercased()
        if n.contains("airpods max") || n.contains("headphone") || n.contains("headset") { return true }
        let notHeadphones = ["airpods", "buds", "speaker", "soundbar", "homepod", "boom", "flip", "charge", "caixa", "car", "tv"]
        guard d.transport == kAudioDeviceTransportTypeBluetooth || d.transport == kAudioDeviceTransportTypeBluetoothLE else { return false }
        return !notHeadphones.contains { n.contains($0) }
    }

    static func symbol(for d: OutputDevice?) -> String {
        guard let d else { return "hifispeaker" }
        let n = d.name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("beats") { return "beats.headphones" }
        if n.contains("homepod") { return "homepod.fill" }
        switch d.transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeBuiltIn:
            // the built-in device name includes the Mac model ("Speakers (MacBook Air)", "Alto-falantes (iMac)")
            if n.contains("macbook") { return "laptopcomputer" }
            if n.contains("imac") { return "desktopcomputer" }
            if n.contains("studio display") { return "display" }
            return "hifispeaker.fill"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        default: return "hifispeaker"
        }
    }

    static func kind(for d: OutputDevice?) -> LocalizedStringKey {
        switch d?.transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: "Bluetooth"
        case kAudioDeviceTransportTypeBuiltIn: "Built-in"
        case kAudioDeviceTransportTypeUSB: "USB"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "Display"
        case kAudioDeviceTransportTypeAirPlay: "AirPlay"
        default: "Audio output"
        }
    }
}

/// Section label in the style of peripheral apps: small, uppercase, tracked.
struct SectionLabel: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(1.1)
            .foregroundStyle(.secondary)
    }
}

// MARK: - Main window
//
// Accessory-app look: flat cards on a neutral background, settings as a list (name on the left,
// value/switch on the right), a single accent color, no glow or neon.
// Settings and the device on the left; the equalizer card on the right.

extension View {
    /// Flat card: theme fill and a hairline outline.
    func card() -> some View {
        background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 0.5))
    }
}

struct ContentView: View {
    @Environment(EQModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            TopBar()
            HStack(alignment: .top, spacing: 14) {
                // settings on top (scroll when short on height); the device stays pinned below, always visible
                VStack(spacing: 12) {
                    SettingsScroller()
                    DeviceCard().padding(.trailing, 10)
                }
                .frame(width: 310)
                .padding(.bottom, 16)
                EqualizerCard().padding(.bottom, 16)
            }
            .padding(.horizontal, 16)
        }
        .ignoresSafeArea(.container, edges: .top) // the title bar is ours (name + output picker)
        .frame(minWidth: 820, minHeight: 600)
        .background(Theme.window)
        .tint(Theme.accent(scheme))
    }
}

/// Custom top bar, aligned with the traffic lights: app name on the left, output on the right.
struct TopBar: View {
    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "Tono").font(.system(size: 13, weight: .semibold)) // app name: never translated
            Spacer()
            OutputPicker()
        }
        .padding(.leading, 84).padding(.trailing, 16)
        .frame(height: 44)
    }
}

struct OutputPicker: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        Menu {
            Button { model.selectedUID = nil } label: {
                let name = model.devices.first { $0.id == model.systemOutputID }?.name ?? "—"
                if model.followsSystemOutput { Label("System Output (\(name))", systemImage: "checkmark") }
                else { Text("System Output (\(name))") }
            }
            Divider()
            ForEach(model.devices) { d in
                Button { model.selectedUID = d.uid } label: {
                    if d.uid == model.selectedUID { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                }
            }
        } label: {
            Label(model.selectedDevice?.name ?? String(localized: "Choose Output"),
                  systemImage: DeviceArtwork.symbol(for: model.selectedDevice))
                .labelStyle(.titleAndIcon)
                .font(.callout)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .help("Output device to equalize")
    }
}

// MARK: Setting rows

/// A list row: label (with optional ⓘ) on the left, control or value on the right.
struct SettingRow<Trailing: View>: View {
    let title: LocalizedStringKey
    var info: String? = nil
    var caption: String? = nil // short explanation, always visible, under the title
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if let info { InfoLabel(title, help: info) } else { Text(title).lineLimit(2) }
                if let caption {
                    Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, caption == nil ? 0 : 9)
            .layoutPriority(1) // the label is never squeezed by the control
            Spacer(minLength: 8)
            trailing
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14).frame(minHeight: 44)
    }
}

/// Section title inside the settings card.
struct SectionHeader: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 2)
    }
}

struct RowDivider: View {
    var body: some View { Divider().padding(.leading, 14) }
}
