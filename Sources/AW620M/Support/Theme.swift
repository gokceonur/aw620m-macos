import AW620MKit
import SwiftUI

/// The app has no color of its own: its accent is the light of the mouse.
enum Theme {
    /// The dark area behind the drawing of the mouse. Dark in both appearances, because LED light
    /// cannot be judged on a bright background.
    static let stage = RGB(hex: 0x0B0C0E)
    private static let panelDark = RGB(hex: 0x1F2023)
    private static let panelLight = RGB(hex: 0xF3F3F4)

    static func panel(_ scheme: ColorScheme) -> RGB { scheme == .dark ? panelDark : panelLight }
}

extension Color {
    init(_ rgb: RGB) {
        self.init(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
    }
}

extension RGB {
    /// Rounds instead of cutting off: a component that comes back as 0.69803… would lose one step
    /// every time a color goes through the color picker.
    init?(_ color: Color) {
        guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func component(_ value: CGFloat) -> UInt8 { UInt8(clamping: Int((value * 255).rounded())) }
        self.init(red: component(converted.redComponent), green: component(converted.greenComponent), blue: component(converted.blueComponent))
    }
}

extension DeviceState {
    /// The color of the draft's light: logo first, then the side strip, then the wheel. Neutral when
    /// every zone is off.
    var lightColor: RGB? {
        LightingZone.allCases.lazy.compactMap { [draft] in draft.lighting[$0].flatMap(LightingAnimation.restingColor) }.first
    }

    func accent(on background: RGB) -> RGB {
        let neutral = background.relativeLuminance < 0.18 ? RGB(hex: 0xD9DBDF) : RGB(hex: 0x3B3D42)
        return (lightColor ?? neutral).readable(on: background)
    }

    /// The accent for the overlay and the stage.
    var accentColor: RGB { accent(on: Theme.stage) }
}

extension View {
    /// A surface that floats over other content: Liquid Glass where the system has it.
    @ViewBuilder
    func floatingSurface(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.12)))
        }
    }
}

/// The main action of a panel. The label takes black or white, whichever reads better on the accent;
/// the system's prominent style always uses white, which disappears on a yellow light.
struct AccentButtonStyle: ButtonStyle {
    let accent: RGB
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color(accent.readableText))
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(Color(accent).opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}
