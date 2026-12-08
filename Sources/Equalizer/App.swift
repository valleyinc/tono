import SwiftUI

extension Notification.Name { static let showMainWindow = Notification.Name("equalizer.showMainWindow") }

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: EQModel?
    // App de barra de menus não reabre a janela sozinho: abrir o app (Finder/Dock/open) sempre mostra a janela.
    func applicationDidFinishLaunching(_: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NotificationCenter.default.post(name: .showMainWindow, object: nil) }
    }
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
        if !visible { NotificationCenter.default.post(name: .showMainWindow, object: nil) }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { false } // segue na barra de menus
    func applicationWillTerminate(_: Notification) { MainActor.assumeIsolated { model?.engine.stop() } }
}

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
        EqualizerApp.main()
    }
}

struct EqualizerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model: EQModel

    init() {
        let m = EQModel()
        _model = State(initialValue: m)
        delegate.model = m // garante o stop() do tap ao sair mesmo se a janela nunca abriu
    }

    var body: some Scene {
        Window("Tono", id: "main") {
            ContentView().environment(model)
        }
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)

        Settings { SettingsView().environment(model) }

        MenuBarExtra {
            MenuBarPanel().environment(model)
        } label: {
            MenuBarIcon(device: model.selectedDevice, isRunning: model.isRunning)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Ícone da barra de menus. Fica sempre renderizado, então é quem atende o pedido de reabrir a janela.
struct MenuBarIcon: View {
    let device: OutputDevice?
    let isRunning: Bool
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        // o símbolo é o do aparelho de saída; desligado, fica vazado
        Image(systemName: DeviceArtwork.symbol(for: device))
            .symbolVariant(isRunning ? .fill : .none)
            .onAppear { DockIcon.update(for: device, lit: isRunning) }
            .onChange(of: "\(device?.uid ?? "")|\(isRunning)") { DockIcon.update(for: device, lit: isRunning) }
            .onReceive(NotificationCenter.default.publisher(for: .showMainWindow)) { _ in
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

/// Painel da barra de menus: o essencial sem abrir a janela.
struct MenuBarPanel: View {
    @Environment(EQModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        let dev = model.selectedDevice
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if let img = DeviceArtwork.photo(for: dev) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) }
                    else { Image(systemName: DeviceArtwork.symbol(for: dev)).font(.system(size: 22, weight: .light)).foregroundStyle(.secondary) }
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(dev?.name ?? String(localized: "No output device")).font(.headline).lineLimit(1)
                    Text(dev == nil ? "Disconnected" : (model.isRunning ? "Equalizer on" : "Equalizer off"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Equalizer", isOn: Binding(get: { model.isRunning }, set: { $0 ? model.start() : model.stop() }))
                    .toggleStyle(.switch).labelsHidden().disabled(dev == nil)
            }

            Divider()

            LabeledContent {
                Picker("Preset", selection: Binding(get: { model.presetName ?? "" }, set: { name in
                    if let p = model.allPresets.first(where: { $0.name == name }) { model.apply(p) }
                })) {
                    if model.presetName == nil { Text("Custom").tag("") }
                    ForEach(model.allPresets) { Text($0.displayName).tag($0.name) }
                }
                .labelsHidden().fixedSize()
            } label: { SectionLabel("Preset") }

            VStack(spacing: 6) {
                ForEach(ToneControl.allCases) { t in
                    HStack(spacing: 10) {
                        Text(t.title).font(.callout).frame(width: 64, alignment: .leading)
                        Slider(value: Binding(get: { model.tone(t) }, set: { model.setTone(t, $0) }), in: EQModel.range)
                            .controlSize(.small)
                    }
                }
            }

            Divider()

            HStack {
                Button("Open Tono…") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Settings…") { openSettings(); NSApp.activate(ignoringOtherApps: true) }
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 320)
    }
}
