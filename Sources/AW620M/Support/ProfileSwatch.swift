import AW620MKit
import SwiftUI

/// Three dots that show the look of a profile: logo, side strip, scroll wheel.
struct ProfileSwatch: View {
    let lighting: [LightingZone: LightingSetting]
    var diameter: CGFloat = 12

    var body: some View {
        HStack(spacing: -diameter * 0.3) {
            ForEach(LightingZone.allCases, id: \.self) { zone in
                Circle()
                    .fill(ProfileSwatch.style(for: lighting[zone]))
                    .overlay(Circle().strokeBorder(.background, lineWidth: 1.5))
                    .frame(width: diameter, height: diameter)
                    .help(zone.label)
            }
        }
        .accessibilityHidden(true)
    }

    /// The fill that stands for a lighting setting: its color scaled by brightness, a gradient for
    /// effects that move through colors, grey for "off" or unknown.
    static func style(for setting: LightingSetting?) -> AnyShapeStyle {
        guard let setting, setting.effect != .off, setting.brightness > 0 else {
            return AnyShapeStyle(Color.gray.opacity(0.35))
        }
        switch setting.effect {
        case .off:
            return AnyShapeStyle(Color.gray.opacity(0.35))
        case .color, .breathing, .pulse:
            return AnyShapeStyle(color(setting.colors.first ?? .alienwareBlue, brightness: setting.brightness))
        case .morphing:
            let first = color(setting.colors.first ?? .alienwareBlue, brightness: setting.brightness)
            let second = color(setting.colors.count > 1 ? setting.colors[1] : .white, brightness: setting.brightness)
            return AnyShapeStyle(LinearGradient(colors: [first, second], startPoint: .leading, endPoint: .trailing))
        case .spectrum, .colorWave:
            let rainbow: [Color] = [.red, .yellow, .green, .cyan, .blue, .purple, .red]
            return AnyShapeStyle(AngularGradient(colors: rainbow, center: .center))
        case .staticDefaultBlue:
            return AnyShapeStyle(color(.alienwareBlue, brightness: setting.brightness))
        }
    }

    static func color(_ rgb: RGB, brightness: Int = 100) -> Color {
        // Keep dim settings visible: the dot never drops below 35 % of the color.
        let scale = 0.35 + 0.65 * Double(min(max(brightness, 0), 100)) / 100
        return Color(red: Double(rgb.red) / 255 * scale, green: Double(rgb.green) / 255 * scale, blue: Double(rgb.blue) / 255 * scale)
    }
}

extension MouseProfile {
    /// "1600 DPI · 1000 Hz", or a hint while the profile was never used.
    func summary(showing settings: MouseSettings) -> String {
        guard isSynced else { return "Not used yet" }
        let dpi = settings.dpi.values[min(settings.dpi.activeIndex, settings.dpi.values.count - 1)]
        return "\(dpi) DPI · \(settings.pollingRate.label)"
    }
}
