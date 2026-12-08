// Gera Resources/Artwork/Headphones.png: ilustração própria (vetorial) de um fone over-ear,
// vista de frente, grafite fosco. Usada para qualquer fone; nenhuma foto de fabricante no projeto.
// Uso: swift scripts/make-artwork.swift [saída.png]
import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/Artwork/Headphones.png"
let px = 1024
let S = CGFloat(px)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
// coordenadas com origem no topo, como em design (degradê com ângulo 90 = claro em cima)
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

func gray(_ w: CGFloat, _ a: CGFloat = 1) -> NSColor { NSColor(white: w, alpha: a) }
func linear(_ path: NSBezierPath, _ colors: [NSColor], angle: CGFloat) { NSGradient(colors: colors)!.draw(in: path, angle: angle) }

let cx = S / 2
let cupW: CGFloat = 214, cupH: CGFloat = 330, cupY: CGFloat = 690 // centro vertical das conchas
let spread: CGFloat = 312                                          // distância do centro até cada concha

// ---------- arco (headband) ----------
let bandCenter = CGPoint(x: cx, y: 520)
let bandR: CGFloat = 318
func arc(_ r: CGFloat) -> NSBezierPath {
    let p = NSBezierPath()
    // com o eixo y invertido, 180°→360° desenha a metade de cima
    p.appendArc(withCenter: bandCenter, radius: r, startAngle: 180, endAngle: 360, clockwise: false)
    return p
}
// sombra suave do arco
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: gray(0, 0.45).cgColor)
let outer = arc(bandR); outer.lineWidth = 62; outer.lineCapStyle = .round
gray(0.13).setStroke(); outer.stroke()
ctx.restoreGState()
// volume do arco: faixa central mais clara
let mid = arc(bandR); mid.lineWidth = 40; mid.lineCapStyle = .round
gray(0.19).setStroke(); mid.stroke()
// almofada interna (tecido)
let pad = arc(bandR - 30); pad.lineWidth = 22; pad.lineCapStyle = .round
gray(0.09).setStroke(); pad.stroke()
// brilho no topo do arco
let shine = NSBezierPath()
shine.appendArc(withCenter: bandCenter, radius: bandR + 16, startAngle: 215, endAngle: 325, clockwise: false)
shine.lineWidth = 6; shine.lineCapStyle = .round
gray(1, 0.16).setStroke(); shine.stroke()

// ---------- hastes metálicas ----------
for side in [-1.0, 1.0] as [CGFloat] {
    let x = cx + side * spread
    let rod = NSBezierPath(roundedRect: NSRect(x: x - 13, y: 500, width: 26, height: 110), xRadius: 13, yRadius: 13)
    linear(rod, [gray(0.42), gray(0.72), gray(0.36)], angle: 0)
    let yoke = NSBezierPath(roundedRect: NSRect(x: x - 36, y: 556, width: 72, height: 32), xRadius: 14, yRadius: 14)
    linear(yoke, [gray(0.30), gray(0.14)], angle: 90)
}

// ---------- conchas ----------
for side in [-1.0, 1.0] as [CGFloat] {
    let x = cx + side * spread
    let cup = NSRect(x: x - cupW / 2, y: cupY - cupH / 2 + 40, width: cupW, height: cupH)

    // almofada (couro) aparecendo do lado de dentro
    let cushion = NSRect(x: side < 0 ? cup.maxX - 70 : cup.minX - 26, y: cup.minY + 10, width: 96, height: cup.height - 20)
    let cushionPath = NSBezierPath(roundedRect: cushion, xRadius: 48, yRadius: 48)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: gray(0, 0.5).cgColor)
    // couro: arredondado na lateral (claro no meio, escuro nas bordas)
    linear(cushionPath, side < 0 ? [gray(0.06), gray(0.20), gray(0.09)] : [gray(0.09), gray(0.20), gray(0.06)], angle: 0)
    ctx.restoreGState()
    let seam = NSBezierPath(roundedRect: cushion.insetBy(dx: 10, dy: 12), xRadius: 38, yRadius: 38)
    seam.lineWidth = 2; seam.setLineDash([6, 6], count: 2, phase: 0)
    gray(1, 0.08).setStroke(); seam.stroke()

    // concha externa
    let shell = NSBezierPath(roundedRect: cup, xRadius: cupW * 0.46, yRadius: cupW * 0.46)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 16), blur: 34, color: gray(0, 0.55).cgColor)
    linear(shell, [gray(0.30), gray(0.11)], angle: 90)
    ctx.restoreGState()
    // aro de acabamento
    let rim = NSBezierPath(roundedRect: cup.insetBy(dx: 2, dy: 2), xRadius: cupW * 0.45, yRadius: cupW * 0.45)
    rim.lineWidth = 3; gray(1, 0.10).setStroke(); rim.stroke()
    // placa central (tampa)
    let plate = NSBezierPath(roundedRect: cup.insetBy(dx: 34, dy: 46), xRadius: (cupW - 68) * 0.45, yRadius: (cupW - 68) * 0.45)
    linear(plate, [gray(0.23), gray(0.12)], angle: 60)
    plate.lineWidth = 2; gray(0, 0.35).setStroke(); plate.stroke()
    // reflexo suave na parte de cima da concha
    let gloss = NSBezierPath(roundedRect: NSRect(x: cup.minX + 26, y: cup.minY + 18, width: cupW - 52, height: 70),
                             xRadius: 35, yRadius: 35)
    linear(gloss, [gray(1, 0.14), gray(1, 0)], angle: 90)
    // botão / LED discreto na concha direita
    if side > 0 {
        let led = NSBezierPath(ovalIn: NSRect(x: cup.maxX - 48, y: cup.maxY - 74, width: 10, height: 10))
        gray(0.55).setFill(); led.fill()
    }
}

NSGraphicsContext.restoreGraphicsState()
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: outPath))
print("OK: \(outPath)")
