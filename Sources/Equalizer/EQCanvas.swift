import AppKit
import SwiftUI

// Um único gráfico como protagonista: espectro ao vivo ao fundo, a curva de EQ por cima e os 10 pontos
// arrastáveis direto nela. Precisão fica com a régua de bandas logo abaixo (clique + ↑/↓).

// MARK: - Tema

enum Theme {
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    /// Cor de destaque do sistema (Ajustes do Sistema › Aparência), convertida para um valor fixo: a cor
    /// dinâmica do sistema fica cinza quando a janela perde o foco, e o laranja "sumia".
    static var accent: Color { Color(nsColor: NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemOrange) }
    static func accent(_ scheme: ColorScheme) -> Color { accent }
    static let window = dynamic(dark: rgb(0.105, 0.105, 0.115), light: rgb(0.945, 0.945, 0.955))
    static let card = dynamic(dark: rgb(0.165, 0.165, 0.178), light: rgb(1, 1, 1))
    static let hairline = dynamic(dark: rgb(1, 1, 1, 0.055), light: rgb(0, 0, 0, 0.07))
    static let stroke = dynamic(dark: rgb(1, 1, 1, 0.08), light: rgb(0, 0, 0, 0.09))
}

// MARK: - Geometria compartilhada (gráfico e régua usam as mesmas margens)

enum EQLayout {
    static let leading: CGFloat = 34   // rótulos de dB
    static let trailing: CGFloat = 14
    static let top: CGFloat = 14
    static let bottom: CGFloat = 18    // as frequências ficam na régua de bandas, logo abaixo
    static let maxDB = 15.0            // a curva vai de −15 a +15 dB na altura do gráfico
    static let spectrumRange: ClosedRange<Float> = -96 ... 0
    static let spectrumHeight: CGFloat = 0.62 // fração da altura: o espectro fica "abaixo" da curva

    static func plot(in size: CGSize) -> CGRect {
        CGRect(x: leading, y: top, width: max(size.width - leading - trailing, 1), height: max(size.height - top - bottom, 1))
    }
    static func x(_ f: Double, in r: CGRect) -> CGFloat { r.minX + r.width * CGFloat(log10(f / 20) / 3) }
    static func y(_ db: Double, in r: CGRect) -> CGFloat { r.midY - CGFloat(db / maxDB) * r.height / 2 }
    static func db(atY y: CGFloat, in r: CGRect) -> Double { Double((r.midY - y) / (r.height / 2)) * maxDB }
}

// MARK: - Curva animável

/// Vetor de ganhos interpolável, para a curva "escorregar" ao trocar de preset.
struct GainVector: VectorArithmetic {
    var values: [Double]

    static var zero: GainVector { GainVector(values: []) }
    static func + (a: GainVector, b: GainVector) -> GainVector { combine(a, b, +) }
    static func - (a: GainVector, b: GainVector) -> GainVector { combine(a, b, -) }
    mutating func scale(by rhs: Double) { values = values.map { $0 * rhs } }
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    private static func combine(_ a: GainVector, _ b: GainVector, _ op: (Double, Double) -> Double) -> GainVector {
        let n = max(a.values.count, b.values.count)
        return GainVector(values: (0..<n).map { i in
            op(i < a.values.count ? a.values[i] : 0, i < b.values.count ? b.values[i] : 0)
        })
    }
}

/// Resposta somada das bandas, desenhada no retângulo do gráfico (a Shape ocupa o gráfico inteiro).
struct CurveShape: Shape {
    var gains: GainVector
    let sampleRate: Double
    var closed = false
    var maxDB = EQLayout.maxDB // escala vertical (as miniaturas ampliam)

    var animatableData: GainVector {
        get { gains }
        set { gains = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let filters = zip(EQModel.frequencies, gains.values).compactMap { f, g in
            abs(g) < 0.001 ? nil : Biquad.peaking(freq: f, gainDB: g, q: EQModel.q, sampleRate: sampleRate)
        }
        let n = 200
        var p = Path()
        for i in 0..<n {
            let f = 20 * pow(1000, Double(i) / Double(n - 1))
            let db = filters.reduce(0) { $0 + $1.magnitudeDB(at: min(f, sampleRate * 0.49), sampleRate: sampleRate) }
            let pt = CGPoint(x: EQLayout.x(f, in: rect), y: rect.midY - CGFloat(max(min(db, maxDB), -maxDB) / maxDB) * rect.height / 2)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        if closed {
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - Gráfico

/// Picos retidos fora do estado do SwiftUI: o fundo redesenha a 30 fps sem invalidar a view.
private final class LiveState {
    let analyzer = SpectrumAnalyzer()
}

struct EQCanvas: View {
    @Environment(EQModel.self) private var model
    @Binding var selectedBand: Int?
    @State private var hoverBand: Int?
    @State private var dragBand: Int?
    @State private var live = LiveState()
    @FocusState private var focused: Bool

    private var activeBand: Int? { dragBand ?? hoverBand }
    private var lit: Bool { model.isRunning && !model.bypass }

    var body: some View {
        GeometryReader { geo in
            let plot = EQLayout.plot(in: geo.size)
            ZStack(alignment: .topLeading) {
                grid(plot: plot)

                if model.isRunning { // desligado: nada de espectro/medidor congelado no último quadro
                    TimelineView(.animation(minimumInterval: 1 / 60)) { tl in
                        // o Canvas precisa ler a data do quadro: sem isso o SwiftUI acha que nada mudou e só
                        // redesenhava quando outra coisa da tela mudava (ex.: o mouse passando por um ponto)
                        Canvas { ctx, _ in
                            _ = tl.date
                            drawLive(ctx, plot: plot)
                        }
                        .id(tl.date)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .onDisappear { live = LiveState() }
                }

                curve(plot: plot)

                ForEach(EQModel.frequencies.indices, id: \.self) { i in node(i, plot: plot) }

                if let b = activeBand { bubble(b, plot: plot) }

                if model.isRunning && model.bypass {
                    StatusPill().padding(12).frame(maxWidth: .infinity, alignment: .topTrailing).transition(.opacity)
                }
            }
            .coordinateSpace(name: "eq")
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { nudge(+0.5) }
        .onKeyPress(.downArrow) { nudge(-0.5) }
        .onKeyPress(.leftArrow) { moveSelection(-1) }
        .onKeyPress(.rightArrow) { moveSelection(+1) }
        .onKeyPress(.delete) { if let b = selectedBand { model.setGain(0, band: b) }; return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Equalizer response curve")
    }

    // MARK: camadas

    private func grid(plot: CGRect) -> some View {
        Canvas { ctx, _ in
            let label = Font.system(size: 9.5, weight: .medium).monospacedDigit()
            for db in [-12.0, -6, 6, 12] {
                let y = EQLayout.y(db, in: plot)
                ctx.stroke(Path { $0.move(to: .init(x: plot.minX, y: y)); $0.addLine(to: .init(x: plot.maxX, y: y)) },
                           with: .color(Theme.hairline), lineWidth: 1)
                ctx.draw(Text(dbLabel(db)).font(label).foregroundStyle(.tertiary), at: .init(x: plot.minX - 10, y: y), anchor: .trailing)
            }
            let zero = EQLayout.y(0, in: plot)
            ctx.stroke(Path { $0.move(to: .init(x: plot.minX, y: zero)); $0.addLine(to: .init(x: plot.maxX, y: zero)) },
                       with: .color(Color.primary.opacity(0.25)), lineWidth: 1)
            ctx.draw(Text("0").font(label).foregroundStyle(.secondary), at: .init(x: plot.minX - 10, y: zero), anchor: .trailing)
            for f in EQModel.frequencies {
                let x = EQLayout.x(f, in: plot)
                ctx.stroke(Path { $0.move(to: .init(x: x, y: plot.minY)); $0.addLine(to: .init(x: x, y: plot.maxY)) },
                           with: .color(Theme.hairline), lineWidth: 1.5)
            }
        }
        .allowsHitTesting(false)
    }

    /// Espectro e medidor — redesenhados a 30 fps.
    private func drawLive(_ ctx: GraphicsContext, plot: CGRect) {
        let p = model.engine.processor
        live.analyzer.update(from: p, sampleRate: model.sampleRate, active: model.isRunning)
        let raw = live.analyzer.levels
        let lo = EQLayout.spectrumRange.lowerBound, hi = EQLayout.spectrumRange.upperBound
        // suavização espacial (média de 5 faixas) para um contorno contínuo, sem serrilhado
        let lv = raw.indices.map { i in
            let r = max(i - 2, 0)...min(i + 2, raw.count - 1)
            return raw[r].reduce(0, +) / Float(r.count)
        }
        // analisador em barras: 160 faixas agrupadas em colunas, na cor do app e bem discreto
        let cols = 64, per = Double(lv.count) / Double(cols)
        let w = plot.width / CGFloat(cols)
        let top = plot.maxY - plot.height * EQLayout.spectrumHeight
        let fill = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Theme.accent.opacity(0.55), Theme.accent.opacity(0.06)]),
            startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: plot.maxY))
        var bars = Path()
        for c in 0..<cols {
            let a = Int(Double(c) * per), b = max(Int(Double(c + 1) * per), a + 1)
            let db = lv[a..<min(b, lv.count)].max() ?? lo
            let t = CGFloat((min(max(db, lo), hi) - lo) / (hi - lo))
            let h = t * plot.height * EQLayout.spectrumHeight
            guard h > 1 else { continue }
            bars.addRoundedRect(in: CGRect(x: plot.minX + CGFloat(c) * w + 1, y: plot.maxY - h, width: w - 2.5, height: h),
                                cornerSize: CGSize(width: 1.5, height: 1.5))
        }
        ctx.fill(bars, with: fill)
    }

    private func curve(plot: CGRect) -> some View {
        let gains = GainVector(values: model.gains)
        let tint = lit ? Theme.accent : Color.secondary
        return ZStack {
            CurveShape(gains: gains, sampleRate: model.sampleRate, closed: true)
                .fill(LinearGradient(stops: [.init(color: tint, location: 0), .init(color: tint.opacity(0.5), location: 0.5),
                                             .init(color: tint, location: 1)], startPoint: .top, endPoint: .bottom))
            CurveShape(gains: gains, sampleRate: model.sampleRate)
                .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round,
                                                 dash: model.bypass ? [5, 4] : []))
        }
        .frame(width: plot.width, height: plot.height)
        .offset(x: plot.minX, y: plot.minY)
        .allowsHitTesting(false)
    }

    // MARK: pontos

    private func node(_ i: Int, plot: CGRect) -> some View {
        let f = EQModel.frequencies[i]
        let g = model.gains[i]
        let on = activeBand == i || selectedBand == i
        let tint = lit ? Theme.accent : Color.secondary
        return ZStack {
            Circle()
                .fill(.white)
                .overlay(Circle().strokeBorder(on ? tint : Color.black.opacity(0.08), lineWidth: on ? 2.5 : 0.5))
                .frame(width: on ? 18 : 16, height: on ? 18 : 16)
                .shadow(color: .black.opacity(0.28), radius: 2.5, y: 1.5)
        }
        .frame(width: 34, height: 34)
        .contentShape(Circle())
        .animation(.spring(duration: 0.25), value: on)
        // mouse e gestos ANTES do .position: depois dele a vista ocupa o gráfico inteiro, e o último
        // ponto (por cima dos outros) "pegava" o mouse em qualquer lugar
        .onHover { hoverBand = $0 ? i : (hoverBand == i ? nil : hoverBand) }
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("eq"))
            .onChanged { v in
                dragBand = i; selectedBand = i; focused = true
                let db = min(max(EQLayout.db(atY: v.location.y, in: plot), EQModel.range.lowerBound), EQModel.range.upperBound)
                model.setGain((db * 2).rounded() / 2, band: i)
            }
            .onEnded { _ in dragBand = nil })
        .onTapGesture(count: 2) { withAnimation(.spring(duration: 0.35)) { model.setGain(0, band: i) } }
        .accessibilityElement()
        .accessibilityLabel(freqUnit(f) == "kHz" ? String(localized: "\(freqNumber(f)) kilohertz") : String(localized: "\(freqNumber(f)) hertz"))
        .accessibilityValue(Text("\(dbLabel(g)) decibels"))
        .accessibilityAdjustableAction { dir in
            model.setGain(g + (dir == .increment ? 0.5 : -0.5), band: i)
        }
        .position(x: EQLayout.x(f, in: plot), y: EQLayout.y(g, in: plot))
    }

    private func bubble(_ b: Int, plot: CGRect) -> some View {
        let f = EQModel.frequencies[b], g = model.gains[b]
        let y = EQLayout.y(g, in: plot)
        return HStack(spacing: 6) {
            Text("\(freqNumber(f)) \(freqUnit(f))").foregroundStyle(.secondary)
            Text("\(dbLabel(g)) dB").foregroundStyle(.primary)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.stroke))
        .fixedSize()
        .position(x: min(max(EQLayout.x(f, in: plot), plot.minX + 50), plot.maxX - 50), y: y < plot.minY + 40 ? y + 30 : y - 30)
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: teclado

    private func nudge(_ d: Double) -> KeyPress.Result {
        guard let b = selectedBand else { selectedBand = 5; return .handled }
        model.setGain(model.gains[b] + d, band: b)
        return .handled
    }

    private func moveSelection(_ d: Int) -> KeyPress.Result {
        selectedBand = min(max((selectedBand ?? 5) + d, 0), EQModel.frequencies.count - 1)
        return .handled
    }
}

/// Estado do EQ no canto do gráfico.
private struct StatusPill: View {
    @Environment(EQModel.self) private var model
    var body: some View {
        let (text, color): (LocalizedStringKey, Color) =
            !model.isRunning ? ("Off", .secondary) : model.bypass ? ("Bypassed · comparing", .orange) : ("Equalizing", Theme.accent)
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6).shadow(color: color.opacity(0.8), radius: model.isRunning ? 3 : 0)
            Text(text).font(.system(size: 10.5, weight: .semibold)).textCase(.uppercase).tracking(0.6).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.stroke))
    }
}

// MARK: - Régua de bandas (precisão)

/// Valores das 10 bandas alinhados aos pontos do gráfico. Clique seleciona; ↑/↓ ajusta no gráfico.
struct BandStrip: View {
    @Environment(EQModel.self) private var model
    @Binding var selectedBand: Int?

    var body: some View {
        GeometryReader { geo in
            let plot = EQLayout.plot(in: CGSize(width: geo.size.width, height: 100))
            ForEach(EQModel.frequencies.indices, id: \.self) { i in
                let f = EQModel.frequencies[i], g = model.gains[i]
                let sel = selectedBand == i
                VStack(spacing: 2) {
                    Text(dbLabel(g))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(abs(g) < 0.05 ? AnyShapeStyle(.tertiary) : AnyShapeStyle(sel ? Theme.accent : .primary))
                        .contentTransition(.numericText(value: g))
                    Text(freqShort(f)) // "125", "1k": compacto, cabe mesmo na janela mínima
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(sel ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                }
                .frame(width: 40, height: 38)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(sel ? Theme.accent.opacity(0.12) : .clear))
                .contentShape(Rectangle())
                .onTapGesture { selectedBand = sel ? nil : i }
                .position(x: EQLayout.x(f, in: plot), y: 19)
                .accessibilityHidden(true) // os pontos do gráfico já expõem banda e valor
            }
        }
        .frame(height: 38)
        .animation(.snappy(duration: 0.2), value: selectedBand)
    }
}

// MARK: - Liga/desliga

/// Chave grande de hardware: trilho que acende na cor do app, botão com o símbolo de energia.
struct PowerSwitch: View {
    let isOn: Bool
    let enabled: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? AnyShapeStyle(LinearGradient(colors: [Theme.accent.opacity(0.95), Theme.accent.opacity(0.7)],
                                                              startPoint: .top, endPoint: .bottom))
                               : AnyShapeStyle(Color.primary.opacity(0.10)))
                    .overlay(Capsule().strokeBorder(isOn ? Color.white.opacity(0.25) : Theme.stroke, lineWidth: 1))
                Circle()
                    .fill(.white)
                    .overlay(Image(systemName: "power").font(.system(size: 15, weight: .bold))
                        .foregroundStyle(isOn ? Theme.accent : Color.gray))
                    .frame(width: 36, height: 36)
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1.5)
                    .padding(4)
            }
            .frame(width: 84, height: 44)
            .shadow(color: isOn ? Theme.accent.opacity(0.5) : .clear, radius: 16)
            .scaleEffect(hover && enabled ? 1.03 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .onHover { hover = $0 }
        .animation(.spring(duration: 0.35, bounce: 0.25), value: isOn)
        .animation(.spring(duration: 0.2), value: hover)
        .accessibilityLabel("Equalizer")
        .accessibilityValue(isOn ? Text("Equalizer on") : Text("Equalizer off"))
    }
}

/// Miniatura da curva de um preset (cartões da lista).
struct PresetThumb: View {
    let gains: [Double]
    let tint: Color

    var body: some View {
        ZStack {
            CurveShape(gains: GainVector(values: gains), sampleRate: 48_000, maxDB: 7)
                .stroke(tint, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .drawingGroup()
    }
}
