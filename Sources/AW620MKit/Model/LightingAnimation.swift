import Foundation

/// The light of one zone at one moment: a color (components 0…1) and how bright it is (0…1).
public struct LightSample: Sendable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var intensity: Double

    public init(red: Double, green: Double, blue: Double, intensity: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.intensity = intensity
    }

    public init(_ rgb: RGB, intensity: Double) {
        self.init(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255, intensity: intensity)
    }

    public static let dark = LightSample(red: 0, green: 0, blue: 0, intensity: 0)

    /// A step of a cross-fade, `amount` 0…1. A light that is off has no color, so it takes the color
    /// of the other one: a fade from dark to red goes through dark red, not through grey.
    public func faded(to other: LightSample, amount: Double) -> LightSample {
        let total = intensity * (1 - amount) + other.intensity * amount
        guard total > 0 else { return .dark }
        let share = other.intensity * amount / total
        func channel(_ a: Double, _ b: Double) -> Double { a + (b - a) * share }
        return LightSample(red: channel(red, other.red), green: channel(green, other.green), blue: channel(blue, other.blue), intensity: total)
    }
}

/// Computes what a lighting effect looks like over time, for the drawing of the mouse in the app.
///
/// This is a preview, not a measurement. The effect names, the colors they use and the three speeds
/// come from `docs/protocol.md` §8. The exact curves and periods of the firmware are not known, so
/// the mouse and the drawing do not run in step.
public enum LightingAnimation {
    /// Seconds for one full cycle of an effect.
    public static func period(of effect: LightingEffect, tempo: LightingTempo) -> Double {
        let base: Double =
            switch effect {
            case .breathing: 4
            case .morphing: 5
            case .pulse: 1.6
            case .spectrum: 9
            case .colorWave: 5
            case .off, .color, .staticDefaultBlue: 1
            }
        return switch tempo {
        case .low: base * 1.6
        case .medium: base
        case .high: base * 0.55
        }
    }

    /// The light at `time` seconds. `position` (0…1) is where the zone sits along the mouse, from
    /// front to back; only the color wave depends on it.
    public static func sample(_ setting: LightingSetting, at time: TimeInterval, position: Double = 0) -> LightSample {
        let level = Double(min(max(setting.brightness, 0), ProtocolConstants.brightnessMaximum)) / Double(ProtocolConstants.brightnessMaximum)
        let first = setting.colors.first ?? .black
        let phase = fraction(time / period(of: setting.effect, tempo: setting.tempo))
        switch setting.effect {
        case .off:
            return .dark
        case .color:
            return LightSample(first, intensity: level)
        case .staticDefaultBlue:
            return LightSample(.alienwareBlue, intensity: level)
        case .breathing:
            // Raised cosine, squared: the light rests longer near dark, as LED breathing does.
            let wave = (1 - cos(2 * .pi * phase)) / 2
            return LightSample(first, intensity: level * wave * wave)
        case .pulse:
            // A fast rise, then an exponential decay.
            let wave = phase < 0.08 ? phase / 0.08 : exp(-(phase - 0.08) * 5)
            return LightSample(first, intensity: level * wave)
        case .morphing:
            let second = setting.colors.count > 1 ? setting.colors[1] : .black
            let amount = (1 - cos(2 * .pi * phase)) / 2
            return mix(LightSample(first, intensity: level), LightSample(second, intensity: level), amount)
        case .spectrum:
            return hue(phase, intensity: level)
        case .colorWave:
            return hue(fraction(phase + position * 0.6), intensity: level)
        }
    }

    /// The representative color of a setting, for a swatch or an accent. It does not move.
    public static func restingColor(of setting: LightingSetting) -> RGB? {
        guard setting.brightness > 0 else { return nil }
        switch setting.effect {
        case .off: return nil
        case .color, .breathing, .pulse, .morphing: return setting.colors.first
        case .spectrum, .colorWave, .staticDefaultBlue: return .alienwareBlue
        }
    }

    private static func fraction(_ value: Double) -> Double {
        value - value.rounded(.down)
    }

    private static func mix(_ a: LightSample, _ b: LightSample, _ t: Double) -> LightSample {
        LightSample(
            red: a.red + (b.red - a.red) * t,
            green: a.green + (b.green - a.green) * t,
            blue: a.blue + (b.blue - a.blue) * t,
            intensity: a.intensity + (b.intensity - a.intensity) * t
        )
    }

    /// Fully saturated color for a hue of 0…1.
    private static func hue(_ hue: Double, intensity: Double) -> LightSample {
        func channel(_ offset: Double) -> Double {
            min(max(abs(fraction(hue + offset) * 6 - 3) - 1, 0), 1)
        }
        return LightSample(red: channel(0), green: channel(2.0 / 3), blue: channel(1.0 / 3), intensity: intensity)
    }
}

public extension LightingEffect {
    /// True when the light changes over time, so that a drawing of it has to be redrawn.
    var isAnimated: Bool { usesTempo }
}
