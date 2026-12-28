import Foundation

/// Everything the app can configure, as one value. Persisted by `SettingsStore`.
public struct MouseSettings: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// Onboard profile the settings belong to (0 = default, 1…5).
    public var profileIndex: Int
    public var dpi: DPIStages
    public var pollingRate: PollingRate
    public var lighting: [LightingZone: LightingSetting]
    public var buttons: [ButtonID: ButtonAction]

    public init(
        schemaVersion: Int = MouseSettings.currentSchemaVersion,
        profileIndex: Int = 1,
        dpi: DPIStages = .factoryDefault,
        pollingRate: PollingRate = .hz1000,
        lighting: [LightingZone: LightingSetting] = [:],
        buttons: [ButtonID: ButtonAction] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.profileIndex = profileIndex
        self.dpi = dpi
        self.pollingRate = pollingRate
        self.lighting = lighting
        self.buttons = buttons
    }

    public static let factoryDefault = MouseSettings(
        lighting: Dictionary(uniqueKeysWithValues: LightingZone.allCases.map { ($0, LightingSetting.factoryDefault) }),
        buttons: [:]
    )

    /// What must be written to move a device from `old` to `new`.
    public struct Diff: Sendable, Hashable {
        public var dpi: DPIStages?
        public var pollingRate: PollingRate?
        public var lighting: [LightingZone: LightingSetting]
        public var buttons: [ButtonID: ButtonAction]

        public var isEmpty: Bool { dpi == nil && pollingRate == nil && lighting.isEmpty && buttons.isEmpty }
        public var touchesProfileSettings: Bool { dpi != nil || pollingRate != nil }
    }

    /// The part of `self` that the mouse can report: DPI, polling rate and buttons of `device`
    /// replace the stored ones. Used the first time a profile meets the mouse.
    ///
    /// With `keepingStoredButtons`, a button that already has a stored action keeps it. A profile
    /// that never met the mouse has no stored buttons, unless the user copied assignments into it.
    public func adoptingDeviceValues(of device: MouseSettings, keepingStoredButtons: Bool = false) -> MouseSettings {
        var copy = self
        copy.dpi = device.dpi
        copy.pollingRate = device.pollingRate
        for (button, action) in device.buttons where !(keepingStoredButtons && copy.buttons[button] != nil) {
            copy.buttons[button] = action
        }
        return copy
    }

    /// The edits that lead from `base` to `self`, carried over onto `newBase`.
    ///
    /// The draft of the user is based on what the app knew about the mouse. When the mouse was read
    /// again, values that the user did not touch follow the mouse and edited values stay edited.
    public func rebased(from base: MouseSettings, onto newBase: MouseSettings) -> MouseSettings {
        var result = newBase
        for stage in dpi.values.indices where dpi.values[stage] != base.dpi.values[stage] {
            result.dpi.values[stage] = dpi.values[stage]
        }
        if dpi.activeIndex != base.dpi.activeIndex { result.dpi.activeIndex = dpi.activeIndex }
        if pollingRate != base.pollingRate { result.pollingRate = pollingRate }
        for (zone, setting) in lighting where setting != base.lighting[zone] { result.lighting[zone] = setting }
        for button in Set(buttons.keys).union(base.buttons.keys) where buttons[button] != base.buttons[button] {
            result.buttons[button] = buttons[button]
        }
        return result
    }

    public static func diff(from old: MouseSettings, to new: MouseSettings) -> Diff {
        Diff(
            dpi: old.dpi == new.dpi ? nil : new.dpi,
            pollingRate: old.pollingRate == new.pollingRate ? nil : new.pollingRate,
            lighting: new.lighting.filter { old.lighting[$0.key] != $0.value },
            buttons: new.buttons.filter { old.buttons[$0.key] != $0.value }
        )
    }
}
