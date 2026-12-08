// Generates Resources/AppIcon.icns by drawing the icon with AppKit.  Usage: swift scripts/make-icon.swift
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1, rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.22, yRadius: rect.width * 0.22)
    NSGradient(colors: [NSColor(red: 0.10, green: 0.12, blue: 0.17, alpha: 1), NSColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1)])!
        .draw(in: bg, angle: -90)
    let accent = NSColor(red: 0.25, green: 0.85, blue: 0.75, alpha: 1)
    let levels: [CGFloat] = [0.55, 0.75, 0.45, 0.3, 0.5, 0.7, 0.6]
    let bw = rect.width / CGFloat(levels.count * 2 + 1)
    for (i, l) in levels.enumerated() {
        let x = rect.minX + bw * CGFloat(i * 2 + 1)
        let track = NSRect(x: x + bw * 0.35, y: rect.minY + rect.height * 0.18, width: bw * 0.3, height: rect.height * 0.64)
        NSColor(white: 1, alpha: 0.12).setFill(); NSBezierPath(roundedRect: track, xRadius: bw * 0.15, yRadius: bw * 0.15).fill()
        let knobY = track.minY + track.height * l
        accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: track.width, height: knobY - track.minY),
                     xRadius: bw * 0.15, yRadius: bw * 0.15).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: x, y: knobY - bw / 2, width: bw, height: bw)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
