import CoreAudio
import SwiftUI

private let presetSpring = Animation.spring(duration: 0.45, bounce: 0.18)

// MARK: Cartão do equalizador

struct EqualizerCard: View {
    @Environment(EQModel.self) private var model
    @State private var selectedBand: Int?
    @State private var naming = false
    @State private var newName = ""

    private var saveCard: some View {
        Button { newName = ""; naming = true } label: {
            VStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 14, weight: .medium)).frame(height: 22)
                Text("Save Preset").font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(.secondary)
            .frame(width: PresetCard.width, height: 58)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Equalizer").font(.system(size: 15, weight: .semibold))
                Text(model.allPresets.first { $0.name == model.presetName }?.displayName ?? String(localized: "Custom"))
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                Spacer()
                Button {
                    withAnimation(presetSpring) { model.apply(EQModel.builtInPresets[0]); model.preamp = 0 }
                } label: { Label("Reset", systemImage: "arrow.counterclockwise") }
                .buttonStyle(.borderless)
                .help("Back to the original sound")
            }
            // sempre 2 fileiras em ordem de leitura; janela estreita → rola para o lado (até o selecionado)
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    let all = model.allPresets
                    let half = (all.count + 2) / 2 // +1 do cartão "Salvar preset"
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { ForEach(all.prefix(half)) { PresetCard(preset: $0).id($0.name) } }
                        HStack(spacing: 8) {
                            ForEach(all.dropFirst(half)) { PresetCard(preset: $0).id($0.name) }
                            saveCard
                        }
                    }
                    .padding(1) // o contorno do selecionado não é cortado pela rolagem
                }
                .onAppear { // espera a grade ganhar tamanho antes de rolar
                    if let p = model.presetName { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { proxy.scrollTo(p, anchor: .center) } }
                }
                .onChange(of: model.presetName) { _, p in
                    if let p { withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(p, anchor: .center) } }
                }
            }
            .scrollIndicators(.never)
            .alert("Save Preset", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Save") { model.saveCustomPreset(named: newName) }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: { Text("Saves the current equalizer settings.") }

            EQCanvas(selectedBand: $selectedBand)
                .frame(minHeight: 200, maxHeight: .infinity)
                .help("Drag a point to adjust · ↑/↓ for fine steps · double-click resets")
            BandStrip(selectedBand: $selectedBand)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .card()
    }
}

/// Cartão de preset: miniatura da curva + nome. Clique aplica; clique direito apaga os criados pelo usuário.
struct PresetCard: View {
    static let width: CGFloat = 78 // 7 por fileira na janela padrão
    @Environment(EQModel.self) private var model
    let preset: Preset
    @State private var hover = false

    var body: some View {
        let sel = model.presetName == preset.name
        Button {
            withAnimation(presetSpring) { model.apply(preset) }
        } label: {
            VStack(spacing: 5) {
                PresetThumb(gains: preset.gains, tint: sel ? Theme.accent : Color.secondary.opacity(hover ? 0.9 : 0.6))
                    .frame(height: 22).padding(.horizontal, 6)
                Text(preset.displayName)
                    .font(.system(size: 11, weight: sel ? .semibold : .regular))
                    .foregroundStyle(sel ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(width: Self.width, height: 58)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(sel ? Theme.accent.opacity(0.14) : Color.primary.opacity(hover ? 0.07 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(sel ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            if preset.isCustom { Button("Delete Preset", role: .destructive) { model.deleteCustomPreset(preset) } }
        }
        .accessibilityAddTraits(sel ? [.isSelected] : [])
    }
}
