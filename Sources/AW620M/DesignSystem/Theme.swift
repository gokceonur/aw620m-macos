import AW620MKit
import SwiftUI

/// The colors of the app. It has none of its own: the accent is the light of the mouse.
enum Theme {
    /// The dark area behind the drawing of the mouse. Dark in both appearances, because LED light
    /// cannot be judged on a bright background.
    static let stage = RGB(hex: 0x0A0B0D)
    private static let panelDark = RGB(hex: 0x1C1D20)
    private static let panelLight = RGB(hex: 0xF4F4F5)

    static func panel(_ scheme: ColorScheme) -> RGB { scheme == .dark ? panelDark : panelLight }
}

/// Distances. Four steps inside a group, one between groups.
enum Space {
    static let tight: CGFloat = 4
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 20
    static let section: CGFloat = 26
}

/// Corner radii, from small controls to floating bars.
enum Radius {
    static let field: CGFloat = 7
    static let tile: CGFloat = 10
    static let card: CGFloat = 16
    static let dock: CGFloat = 22
}

enum Motion {
    /// Hover and press.
    static let quick = Animation.easeOut(duration: 0.13)
    /// A selection that moves, a bar that grows, a panel that appears.
    static let standard = Animation.snappy(duration: 0.28)
    /// How long the light takes from one look to the next.
    static let lightFade: TimeInterval = 0.4
}

extension Font {
    static let panelTitle = Font.title3.weight(.semibold)
    static let sectionTitle = Font.headline
    /// Explanations. The smallest text in the app that carries a sentence.
    static let note = Font.subheadline
    static let label = Font.callout
    static let value = Font.callout.weight(.medium).monospacedDigit()
}

extension View {
    /// Like `animation(_:value:)`, but still when the user asked macOS to reduce motion.
    func motion(_ animation: Animation, value: some Equatable) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }

    /// A surface that floats over other content: Liquid Glass where the system has it, and a plain
    /// opaque one when the user asked macOS to reduce transparency.
    func floatingSurface(cornerRadius: CGFloat) -> some View {
        modifier(FloatingSurface(cornerRadius: cornerRadius))
    }
}

private struct MotionModifier<Value: Equatable>: ViewModifier {
    let animation: Animation
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

private struct FloatingSurface: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content.background(Color(white: 0.13), in: shape).overlay(shape.strokeBorder(.white.opacity(0.25)))
        } else if #available(macOS 26, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape).overlay(shape.strokeBorder(.white.opacity(0.12)))
        }
    }
}

// MARK: - Accent

extension EnvironmentValues {
    /// The accent, readable on the background it is used on.
    @Entry var lightAccent = RGB.alienwareBlue
}

extension DeviceState {
    /// The color of the draft's light: logo first, then the side strip, then the wheel. Neutral when
    /// every zone is off.
    private var lightColor: RGB? {
        LightingZone.allCases.lazy.compactMap { [draft] in draft.lighting[$0].flatMap(LightingAnimation.restingColor) }.first
    }

    /// False when every zone is off.
    var hasLight: Bool { lightColor != nil }

    /// The accent carries small text, so it needs the contrast of text (WCAG AA, 4.5:1).
    func accent(on background: RGB) -> RGB {
        let neutral = background.relativeLuminance < 0.18 ? RGB(hex: 0xD9DBDF) : RGB(hex: 0x3B3D42)
        return (lightColor ?? neutral).readable(on: background, minimumContrast: 4.5)
    }

    /// The accent for the overlay and the stage.
    var accentColor: RGB { accent(on: Theme.stage) }
}

// MARK: - RGB and Color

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
