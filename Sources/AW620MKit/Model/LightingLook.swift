import Foundation

/// A combination of light for all three zones: one of the ready ones, or one that the user saved.
public struct LightingLook: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var lighting: [LightingZone: LightingSetting]

    public init(id: String = UUID().uuidString, name: String, lighting: [LightingZone: LightingSetting]) {
        self.id = id
        self.name = name
        self.lighting = lighting
    }

    private init(ready name: String, logo: LightingSetting, side: LightingSetting, wheel: LightingSetting) {
        self.init(id: name, name: name, lighting: [.logo: logo, .side: side, .scrollWheel: wheel])
    }

    public static let ready: [LightingLook] = {
        func still(_ hex: UInt32, _ brightness: Int = 100) -> LightingSetting {
            LightingSetting(effect: .color, colors: [RGB(hex: hex)], brightness: brightness)
        }
        func morph(_ a: UInt32, _ b: UInt32) -> LightingSetting {
            LightingSetting(effect: .morphing, colors: [RGB(hex: a), RGB(hex: b)], brightness: 100, tempo: .low)
        }
        let wave = LightingSetting(effect: .colorWave, brightness: 100, tempo: .low)
        return [
            LightingLook(ready: "Ember", logo: morph(0xFF2A00, 0xFF8C00), side: morph(0xFF8C00, 0xFF2A00), wheel: still(0xFF5A00)),
            LightingLook(ready: "Aurora", logo: morph(0x00E08C, 0x00B0F0), side: morph(0x00B0F0, 0x00E08C), wheel: still(0x00E0B4)),
            LightingLook(ready: "Arcade", logo: still(0xFF1E96), side: still(0x00D2FF), wheel: still(0xFF1E96)),
            LightingLook(ready: "Prism", logo: wave, side: wave, wheel: wave),
            LightingLook(ready: "Paper", logo: still(0xFFFFFF, 35), side: still(0xFFFFFF, 20), wheel: still(0xFFFFFF, 20)),
            LightingLook(ready: "Night", logo: still(0xFF1400, 15), side: .off, wheel: .off),
        ]
    }()

    /// "Look 1", "Look 2", … : the first name that `existing` does not use.
    public static func freeName(among existing: [LightingLook]) -> String {
        let names = Set(existing.map(\.name))
        return (1...(names.count + 1)).lazy.map { "Look \($0)" }.first { !names.contains($0) } ?? "Look"
    }
}
