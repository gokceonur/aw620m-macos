import Foundation

/// One onboard profile slot (1…5) with the name and the settings the app keeps for it.
public struct MouseProfile: Sendable, Hashable, Codable, Identifiable {
    /// Onboard slot number, as `40 03` takes it (§10).
    public var slot: Int
    /// User-visible name. Empty means "use the default name".
    public var name: String
    public var settings: MouseSettings
    /// False until the profile met the mouse once. The first contact copies DPI, polling rate and
    /// buttons from the mouse instead of overwriting them; later activations make the mouse match
    /// `settings`.
    public var isSynced: Bool
    /// False until the app wrote the lighting of this profile to the mouse. Lighting cannot be read
    /// back (§8), so before that the look of the mouse on this profile is unknown.
    public var isLightingOnMouse: Bool

    public var id: Int { slot }

    public init(slot: Int, name: String = "", settings: MouseSettings, isSynced: Bool = false, isLightingOnMouse: Bool = false) {
        self.slot = slot
        self.name = name
        self.settings = settings
        self.isSynced = isSynced
        self.isLightingOnMouse = isLightingOnMouse
        self.settings.profileIndex = slot
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Profile \(slot)" : trimmed
    }

    /// A profile nobody edited yet. Each slot gets its own color so that the active profile can
    /// be read from the mouse itself.
    public static func factoryDefault(slot: Int) -> MouseProfile {
        let color = MouseProfile.defaultColors[(max(slot, 1) - 1) % MouseProfile.defaultColors.count]
        let look = LightingSetting(effect: .color, colors: [color], brightness: 100)
        let lighting = Dictionary(uniqueKeysWithValues: LightingZone.allCases.map { ($0, look) })
        return MouseProfile(slot: slot, settings: MouseSettings(profileIndex: slot, lighting: lighting))
    }

    /// Default look per slot: Alienware blue, green, red, purple, orange.
    public static let defaultColors: [RGB] = [
        .alienwareBlue, RGB(hex: 0x00E060), RGB(hex: 0xFF2020), RGB(hex: 0xA040FF), RGB(hex: 0xFF9000),
    ]
}

/// The five profiles plus the one that is active. This is what `SettingsStore` writes.
public struct ProfileLibrary: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 2
    public static let slots = ProtocolConstants.selectableProfiles

    public var schemaVersion: Int
    public var activeSlot: Int
    /// Always one entry per slot, ordered by slot. `normalized()` restores this after decoding.
    public var profiles: [MouseProfile]

    public init(activeSlot: Int = 1, profiles: [MouseProfile] = []) {
        self.schemaVersion = ProfileLibrary.currentSchemaVersion
        self.activeSlot = activeSlot
        self.profiles = profiles
        self = normalized()
    }

    public static let factoryDefault = ProfileLibrary()

    /// Schema 1 stored a single `MouseSettings`. It becomes the profile of the slot it names.
    public init(migrating settings: MouseSettings) {
        let slot = ProfileLibrary.slot(forDeviceProfile: settings.profileIndex)
        self.init(activeSlot: slot, profiles: [MouseProfile(slot: slot, settings: settings, isSynced: true, isLightingOnMouse: true)])
    }

    /// A mouse that never received `40 03` reports profile 0 (§10). The app files it under slot 1.
    public static func slot(forDeviceProfile profile: Int) -> Int {
        slots.contains(profile) ? profile : slots.lowerBound
    }

    /// The slot `offset` steps away from `slot`, wrapping around: one step before slot 1 is slot 5.
    public static func slot(stepping slot: Int, by offset: Int) -> Int {
        let count = slots.count
        let index = Self.slot(forDeviceProfile: slot) - slots.lowerBound
        return slots.lowerBound + (((index + offset) % count) + count) % count
    }

    public var active: MouseProfile {
        get { self[activeSlot] }
        set { self[activeSlot] = newValue }
    }

    public subscript(slot: Int) -> MouseProfile {
        get { profiles.first { $0.slot == slot } ?? .factoryDefault(slot: slot) }
        set {
            var value = newValue
            value.slot = slot
            value.settings.profileIndex = slot
            if let index = profiles.firstIndex(where: { $0.slot == slot }) {
                profiles[index] = value
            } else {
                profiles.append(value)
                profiles.sort { $0.slot < $1.slot }
            }
        }
    }

    /// One profile per slot, ordered, every lighting zone present, with a valid active slot.
    public func normalized() -> ProfileLibrary {
        var copy = self
        copy.schemaVersion = ProfileLibrary.currentSchemaVersion
        copy.profiles = ProfileLibrary.slots.map { slot in
            let defaults = MouseProfile.factoryDefault(slot: slot)
            var profile = profiles.first { $0.slot == slot } ?? defaults
            profile.settings.profileIndex = slot
            // The editor expects every zone; a migrated schema 1 file may lack some.
            for zone in LightingZone.allCases where profile.settings.lighting[zone] == nil {
                profile.settings.lighting[zone] = defaults.settings.lighting[zone]
            }
            return profile
        }
        copy.activeSlot = ProfileLibrary.slot(forDeviceProfile: activeSlot)
        return copy
    }
}
