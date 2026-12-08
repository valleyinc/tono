// Generates the app icon (Resources/AppIcon.iconset → .icns) with AppKit: a graphite tile with an orange
// glow, the EQ curve filled down to the zero line and white nodes — the same look as the app's graph.
// Usage: swift scripts/make-icon.swift [output.iconset]   (build.sh runs it when AppIcon.icns is missing)
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

let orange = NSColor(srgbRed: 0.98, green: 0.52, blue: 0.10, alpha: 1)

/// Smooth path through the points (Catmull-Rom converted to cubic Béziers).
func smooth(_ p: [CGPoint]) -> NSBezierPath {
    let path = NSBezierPath(); path.move(to: p[0])
    for i in 0..<(p.count - 1) {
        let p0 = p[max(i - 1, 0)], p1 = p[i], p2 = p[i + 1], p3 = p[min(i + 2, p.count - 1)]
        path.curve(to: p2,
                   controlPoint1: CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6),
                   controlPoint2: CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6))
    }
    return path
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px), k = s / 1024 // everything is designed on a 1024 canvas
    let small = px <= 64              // 16/32 px: fewer, bolder shapes
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS icon grid: 824 pt tile centered on the 1024 canvas, continuous corners
    let tileRect = NSRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let tile = NSBezierPath(roundedRect: tileRect, xRadius: 185 * k, yRadius: 185 * k)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k, color: NSColor(white: 0, alpha: 0.35).cgColor)
    NSGradient(colors: [NSColor(white: 0.25, alpha: 1), NSColor(white: 0.09, alpha: 1)])!.draw(in: tile, angle: -90)
    ctx.restoreGState()

    ctx.saveGState()
    tile.addClip()
    // orange glow rising from below the curve
    NSGradient(colors: [orange.withAlphaComponent(0.55), orange.withAlphaComponent(0)])!
        .draw(fromCenter: CGPoint(x: 512 * k, y: 400 * k), radius: 0,
              toCenter: CGPoint(x: 512 * k, y: 400 * k), radius: 520 * k, options: [])
    // faint spectrum bars, like the app's analyzer
    if !small {
        let bars: [CGFloat] = [0.62, 0.74, 0.86, 0.92, 0.80, 0.70, 0.76, 0.66, 0.58, 0.62, 0.50, 0.40]
        let bw = 824 * k / CGFloat(bars.count)
        for (i, h) in bars.enumerated() {
            let r = NSRect(x: tileRect.minX + CGFloat(i) * bw + bw * 0.18, y: tileRect.minY,
                           width: bw * 0.56, height: 330 * k * h)
            NSGradient(colors: [orange.withAlphaComponent(0.22), orange.withAlphaComponent(0.03)])!.draw(in: r, angle: -90)
        }
    }

    // EQ curve: nodes in dB-like units around the zero line
    let zeroY = 470 * k
    let gains: [CGFloat] = [1.5, 0.7, 0.15, 0.8, 1.9] // a gentle "smile": bass and treble up
    let left = 230 * k, right = 794 * k, unit = 125 * k
    let nodes = gains.enumerated().map { i, g in
        CGPoint(x: left + (right - left) * CGFloat(i) / CGFloat(gains.count - 1), y: zeroY + g * unit)
    }
    let edge = [CGPoint(x: tileRect.minX - 10 * k, y: zeroY + gains[0] * unit * 0.6)] + nodes +
               [CGPoint(x: tileRect.maxX + 10 * k, y: zeroY + gains.last! * unit * 0.6)]
    let curve = smooth(edge)
    let area = curve.copy() as! NSBezierPath
    area.line(to: CGPoint(x: edge.last!.x, y: zeroY)); area.line(to: CGPoint(x: edge[0].x, y: zeroY)); area.close()
    NSGradient(colors: [orange.withAlphaComponent(0.92), orange.withAlphaComponent(0.30)])!.draw(in: area, angle: -90)
    // zero line
    NSColor(white: 1, alpha: 0.22).setFill()
    NSRect(x: tileRect.minX, y: zeroY - 2 * k, width: tileRect.width, height: 4 * k).fill()
    curve.lineWidth = (small ? 30 : 18) * k; curve.lineCapStyle = .round
    orange.setStroke(); curve.stroke()
    ctx.restoreGState()

    // white nodes with a soft shadow
    let r = (small ? 52 : 38) * k
    for n in nodes {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6 * k), blur: 14 * k, color: NSColor(white: 0, alpha: 0.45).cgColor)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: n.x - r, y: n.y - r, width: 2 * r, height: 2 * r)).fill()
        ctx.restoreGState()
    }

    // hairline rim
    let rim = NSBezierPath(roundedRect: tileRect.insetBy(dx: 1.5 * k, dy: 1.5 * k), xRadius: 184 * k, yRadius: 184 * k)
    rim.lineWidth = 3 * k; NSColor(white: 1, alpha: 0.10).setStroke(); rim.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("OK: \(out.path)")
