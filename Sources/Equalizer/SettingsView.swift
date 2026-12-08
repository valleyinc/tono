import CoreAudio
import SwiftUI

// MARK: Settings (⌘,)

struct SettingsView: View {
    @Environment(EQModel.self) private var model

    /// Language code → name in that language (never translated).
    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("pt-BR", "Português (Brasil)"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"),
        ("it", "Italiano"), ("ja", "日本語"), ("ko", "한국어"), ("zh-Hans", "简体中文"),
    ]

    @State private var language = SettingsView.currentOverride()
    private let initial = SettingsView.currentOverride()

    var body: some View {
        @Bindable var m = model
        Form {
            Section("Calls") {
                Toggle(isOn: $m.keepVolumeDuringCalls) {
                    Text("Keep volume during calls")
                    Text("Calling apps won’t lower other audio.")
                }
                Toggle(isOn: $m.avoidHeadsetMic) {
                    Text("Don’t use the headset microphone")
                    if model.callMics.isEmpty {
                        Text("Connect another microphone to use this option.")
                    } else {
                        Text("Keeps Bluetooth headphones in high quality by using another microphone for calls.")
                    }
                }
                .disabled(model.callMics.isEmpty && !model.avoidHeadsetMic)
                if model.avoidHeadsetMic && !model.callMics.isEmpty {
                    Picker("Microphone for calls", selection: $m.callMicUID) {
                        Text("Automatic").tag(String?.none)
                        Divider()
                        ForEach(model.callMics) { Text($0.name).tag(Optional($0.uid)) }
                    }
                }
            }
            Section("General") {
                Picker("Language", selection: $language) {
                    Text("System Default").tag("")
                    Divider()
                    ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                .onChange(of: language) { _, code in
                    if code.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
                    else { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
                }
                if language != initial {
                    HStack {
                        Text("Restart Tono to apply the new language.").foregroundStyle(.secondary)
                        Spacer()
                        Button("Restart Now") { Self.relaunch() }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Language chosen in the app (empty = follow the system). Reads only the app domain, not the global one.
    static func currentOverride() -> String {
        let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        return (domain["AppleLanguages"] as? [String])?.first ?? ""
    }

    static func relaunch() {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: cfg) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
