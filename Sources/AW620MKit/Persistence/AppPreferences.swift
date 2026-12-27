import Foundation

/// Choices about the app itself. They never reach the mouse, so they live in their own file and
/// leave the schema of `settings.json` alone.
public struct AppPreferences: Sendable, Hashable, Codable {
    /// Switch profiles when an app with a rule comes to the front.
    public var isAutomationEnabled: Bool
    /// At most one rule per app, in the order the user added them.
    public var rules: [ProfileRule]
    /// Show the DPI stage or the profile on screen when it changes on the mouse.
    public var showsOverlay: Bool
    public var warnsAboutLowBattery: Bool
    public var menuBarItem: MenuBarItem
    /// ⌃⌥1 … ⌃⌥5 select a profile while any app is in front. Off until the user asks for it, because
    /// these keys are taken away from every other app.
    public var usesGlobalShortcuts: Bool
    /// Looks that the user saved, oldest first.
    public var savedLooks: [LightingLook]

    /// What the menu bar shows next to the mouse symbol.
    public enum MenuBarItem: String, Sendable, Codable, CaseIterable {
        case symbol, battery, batteryAndDPI
    }

    public init(
        isAutomationEnabled: Bool = true, rules: [ProfileRule] = [], showsOverlay: Bool = true, warnsAboutLowBattery: Bool = true,
        menuBarItem: MenuBarItem = .battery, usesGlobalShortcuts: Bool = false, savedLooks: [LightingLook] = []
    ) {
        self.isAutomationEnabled = isAutomationEnabled
        self.rules = rules
        self.showsOverlay = showsOverlay
        self.warnsAboutLowBattery = warnsAboutLowBattery
        self.menuBarItem = menuBarItem
        self.usesGlobalShortcuts = usesGlobalShortcuts
        self.savedLooks = savedLooks
    }

    /// Missing keys take their default, so that a file of an older version still loads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppPreferences()
        isAutomationEnabled = try container.decodeIfPresent(Bool.self, forKey: .isAutomationEnabled) ?? defaults.isAutomationEnabled
        rules = try container.decodeIfPresent([ProfileRule].self, forKey: .rules) ?? defaults.rules
        showsOverlay = try container.decodeIfPresent(Bool.self, forKey: .showsOverlay) ?? defaults.showsOverlay
        warnsAboutLowBattery = try container.decodeIfPresent(Bool.self, forKey: .warnsAboutLowBattery) ?? defaults.warnsAboutLowBattery
        menuBarItem = try container.decodeIfPresent(MenuBarItem.self, forKey: .menuBarItem) ?? defaults.menuBarItem
        usesGlobalShortcuts = try container.decodeIfPresent(Bool.self, forKey: .usesGlobalShortcuts) ?? defaults.usesGlobalShortcuts
        savedLooks = try container.decodeIfPresent([LightingLook].self, forKey: .savedLooks) ?? defaults.savedLooks
        rules.removeAll { !ProfileLibrary.slots.contains($0.slot) }
    }

    /// Adds a rule, or changes the profile of the app's existing one.
    public mutating func setRule(_ rule: ProfileRule) {
        if let index = rules.firstIndex(where: { $0.bundleIdentifier == rule.bundleIdentifier }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
    }
}
