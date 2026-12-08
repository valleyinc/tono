import CoreAudio
import SwiftUI

// MARK: Cartão de som (preset, comparação, volume)

struct SoundCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var m = model
        VStack(spacing: 0) {
            SectionHeader("Sound")
            SettingRow(title: "Compare Without EQ", info: String(localized: "Hear the original sound without turning the equalizer off (⌘B)")) {
                AccentSwitch(isOn: model.bypass) { model.bypass.toggle() }
                    .keyboardShortcut("b", modifiers: .command)
                    .disabled(!model.isRunning)
            }
            RowDivider()
            VStack(spacing: 2) {
                SettingRow(title: "Preamp", info: String(localized: "Raises or lowers the volume before the equalizer. Double-click to return to 0 dB.")) {
                    Text("\(dbLabel(model.preamp)) dB").monospacedDigit().foregroundStyle(Theme.accent)
                }
                PreampSlider(value: $m.preamp).padding(.horizontal, 14).padding(.bottom, 10)
            }
            RowDivider()
            SettingRow(title: "Prevent Distortion", info: String(localized: "Lowers the digital volume by the curve’s largest boost")) {
                AccentSwitch(isOn: model.autoHeadroom) { model.autoHeadroom.toggle() }
            }
            RowDivider()
            SettingRow(title: "Output Gain", info: String(localized: "Final volume sent to the headphones: preamp \(dbLabel(model.preamp)) dB, minus \(dbLabel(abs(model.preamp - model.effectivePreamp))) dB from Prevent Distortion.")) {
                Text("\(dbLabel(model.effectivePreamp)) dB").monospacedDigit().foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: model.effectivePreamp))
            }
        }
    }
}

// MARK: Rolagem explícita das configurações

/// Área rolável com trilho próprio sempre visível quando há mais conteúdo (o do macOS só aparece ao rolar).
struct SettingsScroller: View {
    @State private var content = CGRect.zero // posição do conteúdo dentro da área visível
    @State private var viewport: CGFloat = 0

    var body: some View {
        let overflow = content.height > viewport + 1
        let moreBelow = overflow && content.maxY > viewport + 4
        let moreAbove = overflow && content.minY < -4
        ScrollView {
                SettingsCard()
                .padding(.trailing, 12)
                .background(GeometryReader { g in
                    let f = g.frame(in: .named("settings"))
                    Color.clear.onAppear { content = f }.onChange(of: f) { _, new in content = new }
                })
            }
            .coordinateSpace(name: "settings")
            .scrollIndicators(.never)
            .background(GeometryReader { g in
                Color.clear.onAppear { viewport = g.size.height }.onChange(of: g.size.height) { _, h in viewport = h }
            })
            .overlay(alignment: .trailing) { if overflow { track } }
            // sombra forte nas bordas com conteúdo escondido: indica a rolagem sem precisar de botão
            .overlay(alignment: .bottom) { edgeShade(top: false).opacity(moreBelow ? 1 : 0) }
            .overlay(alignment: .top) { edgeShade(top: true).opacity(moreAbove ? 1 : 0) }
            .animation(.easeOut(duration: 0.2), value: moreBelow)
            .animation(.easeOut(duration: 0.2), value: moreAbove)
    }

    private func edgeShade(top: Bool) -> some View {
        LinearGradient(colors: [Theme.window.opacity(0), Theme.window.opacity(0.85), Theme.window],
                       startPoint: top ? .bottom : .top, endPoint: top ? .top : .bottom)
            .frame(height: top ? 28 : 56)
            .padding(.trailing, 8) // não cobre o trilho
            .allowsHitTesting(false)
    }

    /// Trilho fino à direita: o polegar mostra quanto do conteúdo está visível e onde.
    private var track: some View {
        let h = max(viewport, 1), total = max(content.height, 1)
        let thumb = max(h * h / total, 28)
        let progress = min(max(-content.minY / max(total - h, 1), 0), 1)
        return ZStack(alignment: .top) {
            Capsule().fill(Color.primary.opacity(0.08)).frame(width: 4)
            Capsule().fill(Color.primary.opacity(0.35)).frame(width: 4, height: thumb)
                .offset(y: progress * (h - thumb))
        }
        .frame(width: 4, height: h)
        .allowsHitTesting(false)
    }
}

// MARK: Cartão único de configurações (som + chamadas)

struct SettingsCard: View {
    var body: some View {
        VStack(spacing: 0) {
            SoundCard()
            Divider()
            CallsCard()
        }
        .card()
    }
}

// MARK: Seção de chamadas

struct CallsCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var m = model
        VStack(spacing: 0) {
            SectionHeader("Calls")
            VStack(spacing: 0) {
                SettingRow(title: "Keep volume during calls", caption: String(localized: "Calling apps won’t lower other audio.")) {
                    AccentSwitch(isOn: model.keepVolumeDuringCalls) { model.keepVolumeDuringCalls.toggle() }
                }
                RowDivider()
                SettingRow(title: "Don’t use the headset microphone",
                           caption: model.callMics.isEmpty
                               ? String(localized: "Connect another microphone to use this option.")
                               : String(localized: "Keeps Bluetooth headphones in high quality by using another microphone for calls.")) {
                    AccentSwitch(isOn: model.avoidHeadsetMic) { model.avoidHeadsetMic.toggle() }
                        .disabled(model.callMics.isEmpty && !model.avoidHeadsetMic)
                }
                if model.avoidHeadsetMic && !model.callMics.isEmpty {
                    RowDivider()
                    SettingRow(title: "Microphone for calls") {
                        Menu {
                            Picker("", selection: $m.callMicUID) {
                                Text("Automatic").tag(String?.none)
                                Divider()
                                ForEach(model.callMics) { Text($0.name).tag(Optional($0.uid)) }
                            }
                            .pickerStyle(.inline).labelsHidden()
                        } label: {
                            (Text(model.callMics.first { $0.uid == model.callMicUID }?.name ?? String(localized: "Automatic")) + Text(" ") +
                             Text(Image(systemName: "chevron.up.chevron.down")).font(.system(size: 9, weight: .semibold)))
                                .foregroundStyle(Theme.accent).lineLimit(1)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden)
                        .frame(maxWidth: 130, alignment: .trailing).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}
