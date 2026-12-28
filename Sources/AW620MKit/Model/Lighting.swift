import Foundation

public struct RGB: Sendable, Hashable, Codable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(hex: UInt32) {
        self.init(red: UInt8((hex >> 16) & 0xFF), green: UInt8((hex >> 8) & 0xFF), blue: UInt8(hex & 0xFF))
    }

    public static let black = RGB(red: 0, green: 0, blue: 0)
    public static let white = RGB(red: 255, green: 255, blue: 255)
    public static let red = RGB(red: 255, green: 0, blue: 0)
    public static let green = RGB(red: 0, green: 255, blue: 0)
    public static let blue = RGB(red: 0, green: 0, blue: 255)
    /// AWCC's "default blue" 0xFF00B0F0 (ARGB) → 00 B0 F0.
    public static let alienwareBlue = RGB(hex: 0x00B0F0)

    public var hexString: String { String(format: "#%02X%02X%02X", red, green, blue) }
}

/// The three lighting zones of the AW620M, with their `0x40` subcommands. §8.
public enum LightingZone: String, Sendable, CaseIterable, Codable, Hashable {
    case logo
    case side
    case scrollWheel

    public var subcommand: UInt8 {
        switch self {
        case .logo: ProtocolConstants.Sub.lightingLogo
        case .side: ProtocolConstants.Sub.lightingSide
        case .scrollWheel: ProtocolConstants.Sub.lightingScrollWheel
        }
    }

    /// The LED index AWCC uses (1 logo, 2 side, 3 scroll wheel).
    public var ledIndex: Int {
        switch self {
        case .logo: 1
        case .side: 2
        case .scrollWheel: 3
        }
    }

    public var label: String {
        switch self {
        case .logo: "Logo"
        case .side: "Side strip"
        case .scrollWheel: "Scroll wheel"
        }
    }
}

/// Animation IDs of the lighting command (`BacklitMode` in AWCC). §8.
public enum LightingEffect: UInt8, Sendable, CaseIterable, Codable {
    case off = 0
    case color = 1
    case breathing = 2
    case morphing = 3
    case spectrum = 4
    case pulse = 5
    case colorWave = 6
    case staticDefaultBlue = 7

    /// How many colors the effect consumes from `LightingSetting.colors`.
    public var colorCount: Int {
        switch self {
        case .off, .spectrum, .colorWave, .staticDefaultBlue: 0
        case .color, .breathing, .pulse: 1
        case .morphing: 2
        }
    }

    public var usesTempo: Bool {
        switch self {
        case .breathing, .morphing, .pulse, .spectrum, .colorWave: true
        case .off, .color, .staticDefaultBlue: false
        }
    }

    public var label: String {
        switch self {
        case .off: "Off"
        case .color: "Static color"
        case .breathing: "Breathing"
        case .morphing: "Morph"
        case .spectrum: "Spectrum"
        case .pulse: "Pulse"
        case .colorWave: "Color wave"
        case .staticDefaultBlue: "Default blue"
        }
    }
}

public enum LightingTempo: UInt8, Sendable, CaseIterable, Codable {
    case low = 0
    case medium = 1
    case high = 2

    public var label: String {
        switch self {
        case .low: "Slow"
        case .medium: "Medium"
        case .high: "Fast"
        }
    }
}

public struct LightingSetting: Sendable, Hashable, Codable {
    public var effect: LightingEffect
    /// Up to three colors; effects read only the first `effect.colorCount`.
    public var colors: [RGB]
    /// 0…100.
    public var brightness: Int
    public var tempo: LightingTempo

    public init(effect: LightingEffect, colors: [RGB] = [], brightness: Int = 100, tempo: LightingTempo = .medium) {
        self.effect = effect
        self.colors = Array(colors.prefix(3))
        self.brightness = min(max(brightness, 0), ProtocolConstants.brightnessMaximum)
        self.tempo = tempo
    }

    /// Goes through the initializer above, so that a file cannot bring in an invalid brightness.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            effect: try container.decode(LightingEffect.self, forKey: .effect),
            colors: try container.decodeIfPresent([RGB].self, forKey: .colors) ?? [],
            brightness: try container.decodeIfPresent(Int.self, forKey: .brightness) ?? ProtocolConstants.brightnessMaximum,
            tempo: try container.decodeIfPresent(LightingTempo.self, forKey: .tempo) ?? .medium
        )
    }

    public static let off = LightingSetting(effect: .off, brightness: 0)
    public static let factoryDefault = LightingSetting(effect: .color, colors: [.alienwareBlue], brightness: 100)
}
