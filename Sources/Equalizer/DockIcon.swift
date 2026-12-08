import SwiftUI

/// Ícone do Dock que acompanha o aparelho de saída: a foto do modelo (ou o símbolo do tipo) sobre o
/// azulejo do app, com a luz na cor do sistema quando o EQ está ligado. Fora do app, vale o ícone do bundle.
enum DockIcon {
    @MainActor
    static func update(for device: OutputDevice?, lit: Bool) {
        let r = ImageRenderer(content: DockIconView(device: device, lit: lit).frame(width: 512, height: 512))
        r.scale = 2
        if let img = r.nsImage { NSApp.applicationIconImage = img }
    }
}

private struct DockIconView: View {
    let device: OutputDevice?
    let lit: Bool

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 92, style: .continuous)
        ZStack {
            tile.fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.09)], startPoint: .top, endPoint: .bottom))
                .overlay(RadialGradient(colors: [Theme.accent.opacity(lit ? 0.75 : 0.18), .clear],
                                        center: .center, startRadius: 10, endRadius: 210).clipShape(tile))
                .overlay(tile.strokeBorder(.white.opacity(0.10), lineWidth: 2))
                .frame(width: 412, height: 412)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            if let img = DeviceArtwork.photo(for: device) {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: 300, height: 300)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 10)
            } else {
                Image(systemName: DeviceArtwork.symbol(for: device))
                    .font(.system(size: 180, weight: .light))
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
    }
}
