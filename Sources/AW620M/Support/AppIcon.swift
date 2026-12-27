import AW620MKit
import AppKit
import SwiftUI

/// The app icon, drawn with the same artwork as the settings window. `scripts/make-icon.sh` writes
/// it to `App/AppIcon.icns`; the running app never draws it.
@MainActor
enum AppIcon {
    static func write(to url: URL) {
        let renderer = ImageRenderer(content: AppIconView())
        renderer.scale = 1
        guard let image = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { return }
        try? data.write(to: url)
    }
}

/// 1024 × 1024 with the margins of the macOS icon grid: an 824 point tile in the middle.
private struct AppIconView: View {
    private let light = LightingSetting(effect: .color, colors: [.alienwareBlue])

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 186, style: .continuous)
        ZStack {
            tile
                .fill(LinearGradient(colors: [Color(white: 0.17), Color(white: 0.035)], startPoint: .top, endPoint: .bottom))
            MouseArtwork(
                lighting: Dictionary(uniqueKeysWithValues: LightingZone.allCases.map { ($0, light) }),
                isAnimating: false,
                inset: CGSize(width: 240, height: 240)
            )
            .frame(width: 1240, height: 1240)
            .rotationEffect(.degrees(16))
            .offset(x: 6, y: 14)
            .frame(width: 824, height: 824)
            .clipShape(tile)
            tile.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 3)
        }
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}
