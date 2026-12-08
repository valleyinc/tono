import CoreAudio
import SwiftUI

// Janela principal e peças comuns. Cada cartão mora no próprio arquivo:
// DeviceCard, SettingsCards (som + chamadas), EqualizerCard, Controls (slider, chave, ⓘ) e SettingsView (⌘,).

// MARK: - Formatação

func freqNumber(_ f: Double) -> String { f >= 1000 ? "\(Int(f / 1000))" : "\(Int(f))" }
func freqUnit(_ f: Double) -> String { f >= 1000 ? "kHz" : "Hz" }
func freqShort(_ f: Double) -> String { f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))" }

/// "+4,5" · "−3" · "0" — respeita o separador decimal do sistema e usa o sinal de menos tipográfico.
func dbLabel(_ v: Double) -> String {
    let r = (v * 10).rounded() / 10
    if abs(r) < 0.05 { return "0" }
    let s = abs(r).formatted(.number.precision(.fractionLength(0...1)))
    return (r > 0 ? "+" : "\u{2212}") + s
}

// MARK: - Glass com fallback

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

    /// Superfície de conteúdo: preenchimento discreto que acompanha claro/escuro, sem borda.
    func contentPanel() -> some View {
        background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.045)))
    }
}

/// Imagem e descrição do aparelho de saída. Fotos opcionais em Resources/Artwork para modelos conhecidos;
/// para o resto, um SF Symbol escolhido pelo nome e pelo tipo de conexão.
enum DeviceArtwork {
    /// Ilustração própria (scripts/make-artwork.swift) para qualquer fone de ouvido; o resto usa SF Symbols.
    /// Nenhuma foto de fabricante no projeto.
    static func photo(for d: OutputDevice?) -> NSImage? {
        guard let d, isHeadphones(d) else { return nil }
        return NSImage(named: "Headphones")
    }

    /// Fone de cabeça: AirPods Max/Beats pelo nome; Bluetooth em geral, exceto caixas de som e fones intra-auriculares.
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
            // o nome do aparelho embutido traz o modelo do Mac ("Speakers (MacBook Air)", "Alto-falantes (iMac)")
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

/// Rótulo de seção no estilo de apps de periféricos: pequeno, caixa alta, espaçado.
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

// MARK: - Janela principal
//
// Linguagem de app de acessório (referência: Logi Tune): cartões lisos sobre fundo neutro, ajustes em
// lista (nome à esquerda, valor/chave à direita), uma única cor de destaque, nada de brilho ou neon.
// À esquerda o aparelho e os ajustes; à direita o cartão do equalizador.

extension View {
    /// Cartão liso: preenchimento do tema e contorno finíssimo.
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
                // configurações em cima (rolam se faltar altura); o aparelho fica fixo embaixo, sempre visível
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
        .ignoresSafeArea(.container, edges: .top) // a barra de título é nossa (nome + seletor de saída)
        .frame(minWidth: 820, minHeight: 600)
        .background(Theme.window)
        .tint(Theme.accent(scheme))
    }
}

/// Barra superior própria, alinhada aos botões de semáforo: nome do app à esquerda, saída à direita.
struct TopBar: View {
    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "Tono").font(.system(size: 13, weight: .semibold)) // nome do app: não se traduz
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

// MARK: Linhas de ajuste

/// Uma linha da lista: rótulo (com ⓘ opcional) à esquerda, controle ou valor à direita.
struct SettingRow<Trailing: View>: View {
    let title: LocalizedStringKey
    var info: String? = nil
    var caption: String? = nil // explicação curta, sempre visível, embaixo do título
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
            .layoutPriority(1) // o rótulo nunca é espremido pelo controle
            Spacer(minLength: 8)
            trailing
        }
        .font(.system(size: 13))
        .padding(.horizontal, 14).frame(minHeight: 44)
    }
}

/// Título de seção dentro do cartão de configurações.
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
