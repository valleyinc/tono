import CoreAudio
import SwiftUI

struct PreampSlider: View {
    @Binding var value: Double
    private let range = EQModel.range
    @State private var dragging = false
    @State private var hover = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, mid: CGFloat = 10
            let frac = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            let x = CGFloat(frac) * (w - 16) + 8, zero = w / 2
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12)).frame(height: 4)
                Capsule().fill(Theme.accent)
                    .frame(width: abs(x - zero), height: 4)
                    .offset(x: min(x, zero))
                Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1, height: 9).offset(x: zero - 0.5)
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .frame(width: 16, height: 16)
                    .offset(x: x - 8)
            }
            .frame(width: w, height: 20)
            .position(x: w / 2, y: mid)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { g in
                    dragging = true
                    let f = Double(min(max((g.location.x - 8) / (w - 16), 0), 1))
                    value = ((range.lowerBound + f * (range.upperBound - range.lowerBound)) * 2).rounded() / 2
                }
                .onEnded { _ in dragging = false })
            .onTapGesture(count: 2) { value = 0 }
            .onHover { hover = $0 }

            // escala: extremos e o 0 de referência
            ForEach([(range.lowerBound, CGFloat(8)), (0, zero), (range.upperBound, w - 8)], id: \.0) { v, px in
                Text(dbLabel(v)).font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(v == 0 ? .secondary : .tertiary)
                    .fixedSize().position(x: px, y: 27)
            }
            // valor atual sobre o botão enquanto arrasta ou com o mouse em cima
            if dragging || hover {
                Text("\(dbLabel(value)) dB").font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.stroke))
                    .fixedSize().position(x: x, y: -12)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(height: 32)
        .animation(.easeOut(duration: 0.15), value: dragging || hover)
        .accessibilityElement()
        .accessibilityLabel("Preamp")
        .accessibilityValue(Text("\(dbLabel(value)) decibels"))
        .accessibilityAdjustableAction { dir in
            value = min(max(value + (dir == .increment ? 0.5 : -0.5), range.lowerBound), range.upperBound)
        }
    }
}

/// Rótulo com ⓘ: clique abre um balão com a explicação (a dica do sistema demora a aparecer).
struct InfoLabel: View {
    let title: LocalizedStringKey
    let help: String
    @State private var showing = false
    init(_ title: LocalizedStringKey, help: String) { self.title = title; self.help = help }

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(.primary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Image(systemName: "info.circle").font(.system(size: 11))
                    .foregroundStyle(showing ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .popover(isPresented: $showing, arrowEdge: .top) {
            Text(help).font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(width: 250, alignment: .leading).padding(14)
        }
    }
}

/// Chave desenhada aqui: a nativa às vezes perde a cor e parece desligada estando ligada.
/// É um Button, então aceita .keyboardShortcut.
struct AccentSwitch: View {
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.14)))
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1.5, y: 1).padding(2)
            }
            .frame(width: 32, height: 18)
            .contentShape(Capsule())
            .animation(.spring(duration: 0.25, bounce: 0.2), value: isOn)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
    }
}
