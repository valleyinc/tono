import CoreAudio
import SwiftUI

// MARK: Device card

struct DeviceCard: View {
    @Environment(EQModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    // last Bluetooth headphones seen: allows reconnecting after disconnecting
    @AppStorage("lastBluetoothUID") private var lastBTUID = ""
    @AppStorage("lastBluetoothName") private var lastBTName = ""
    @State private var linking = false
    @State private var linkFailed = false

    var body: some View {
        let dev = model.selectedDevice
        let lit = model.isRunning
        VStack(spacing: 10) {
            ZStack {
                // glow in the system color: lights up when the EQ is on
                RadialGradient(colors: [Theme.accent.opacity(lit ? 0.5 : 0), .clear], center: .center, startRadius: 2, endRadius: 66)
                    .scaleEffect(x: 1.4, y: 1)
                Ellipse().fill(.black.opacity(scheme == .dark ? 0.5 : 0.16))
                    .frame(width: 92, height: 10).blur(radius: 6).offset(y: 58)
                if let img = DeviceArtwork.photo(for: dev) {
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .frame(width: 118, height: 118)
                        .shadow(color: .black.opacity(0.3), radius: 10, y: 8)
                } else {
                    Image(systemName: DeviceArtwork.symbol(for: dev))
                        .font(.system(size: 76, weight: .ultraLight))
                        .foregroundStyle(dev == nil ? .tertiary : .secondary)
                }
            }
            .frame(height: 136)
            .animation(.easeInOut(duration: 0.5), value: lit)

            VStack(spacing: 4) {
                Text(dev?.name ?? String(localized: "No output device"))
                    .font(.system(size: 19, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    statusText.font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            bluetoothButton(dev)
            if model.isRunning && model.keepVolumeDuringCalls {
                // only shown while call compensation is active
                TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                    if model.callCompensationDB > 1 {
                        Label("Call detected · volume preserved", systemImage: "phone.fill")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(.green)
                    }
                }
            }
            if let warning {
                Text(warning).font(.system(size: 12)).foregroundStyle(.orange)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            actions

            VStack(spacing: 8) {
                PowerSwitch(isOn: lit, enabled: dev != nil) { model.toggle() }
                    .keyboardShortcut("e", modifiers: .command)
                // both labels take the same space (the larger one): the switch doesn't "move" when toggled
                ZStack {
                    powerLabel("Equalizer on").opacity(lit ? 1 : 0)
                    powerLabel("Equalizer off").opacity(lit ? 0 : 1)
                }
                .foregroundStyle(lit ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            }
            .padding(.top, 2)
            .help("Turn the equalizer on or off (⌘E)")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 14)
        .card()
        .onChange(of: dev?.uid, initial: true) {
            if let d = dev, d.isBluetooth, BluetoothLink.address(fromUID: d.uid) != nil { lastBTUID = d.uid; lastBTName = d.name }
        }
    }

    /// "Disconnect" for the current Bluetooth headphones; "Connect <name>" when the last ones are no longer listed.
    @ViewBuilder private func bluetoothButton(_ dev: OutputDevice?) -> some View {
        let canDisconnect = dev?.isBluetooth == true && BluetoothLink.address(fromUID: dev!.uid) != nil
        let canConnect = !canDisconnect && !lastBTUID.isEmpty && !model.devices.contains { $0.uid == lastBTUID }
        if canDisconnect || canConnect {
            VStack(spacing: 4) {
                Button {
                    linking = true; linkFailed = false
                    BluetoothLink.setConnected(canConnect, uid: canConnect ? lastBTUID : dev!.uid) { ok in
                        linking = false; linkFailed = !ok
                    }
                } label: {
                    Group {
                        if linking { Text("Connecting…") }
                        else if canConnect { Label("Connect \(lastBTName)", systemImage: "headphones") }
                        else { Label("Disconnect", systemImage: "xmark.circle") }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.accent.opacity(0.13)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain) // drawn here: the native button loses its color when the window is unfocused
                .disabled(linking)
                if linkFailed {
                    Text("Couldn’t reach the headphones. Turn them on and try again.")
                        .font(.system(size: 11)).foregroundStyle(.orange).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func powerLabel(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.system(size: 12, weight: .semibold)).fixedSize()
    }

    @ViewBuilder private var actions: some View {
        if model.errorMessage != nil, model.selectedDevice != nil {
            HStack(spacing: 8) {
                if model.needsPermission {
                    Button("Open Privacy Settings…") { open("x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") }
                }
                Button("Try Again") { model.start() }
            }
            .controlSize(.small).padding(.top, 4)
            .help(model.errorMessage ?? "")
        }
    }

    private var statusColor: Color {
        if model.selectedDevice == nil { return .secondary }
        if model.errorMessage != nil { return .orange }
        return .green
    }

    private var statusText: Text {
        guard let d = model.selectedDevice else {
            return model.wantsOn ? Text("Disconnected · turns on automatically when it reconnects") : Text("Disconnected")
        }
        let rate = ((model.isRunning ? model.sampleRate : d.sampleRate) / 1000).formatted(.number.precision(.fractionLength(0...1)))
        return d.isBluetooth ? Text("Connected via Bluetooth · \(rate) kHz") : Text("Connected · \(rate) kHz")
    }

    private var warning: LocalizedStringKey? {
        if model.errorMessage != nil, model.selectedDevice != nil {
            return model.needsPermission ? "macOS hasn’t allowed system audio capture yet." : "Couldn’t turn on the equalizer."
        }
        if model.isRunning, model.selectedDevice?.isBluetooth == true, model.sampleRate < 32_000 {
            return model.avoidHeadsetMic
                ? "An app selected the headset microphone in its own settings. Choose another microphone there."
                : "Headset microphone in use: Bluetooth lowers the sound quality until the call ends."
        }
        return nil
    }

    private func open(_ url: String) { if let u = URL(string: url) { NSWorkspace.shared.open(u) } }
}
