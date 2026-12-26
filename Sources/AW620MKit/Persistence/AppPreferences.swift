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

    public init(isAutomationEnabled: Bool = true, rules: [ProfileRule] = [], showsOverlay: Bool = true, warnsAboutLowBattery: Bool = true) {
        self.isAutomationEnabled = isAutomationEnabled
        self.rules = rules
        self.showsOverlay = showsOverlay
        self.warnsAboutLowBattery = warnsAboutLowBattery
    }

    /// Missing keys take their default, so that a file of an older version still loads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppPreferences()
        isAutomationEnabled = try container.decodeIfPresent(Bool.self, forKey: .isAutomationEnabled) ?? defaults.isAutomationEnabled
        rules = try container.decodeIfPresent([ProfileRule].self, forKey: .rules) ?? defaults.rules
        showsOverlay = try container.decodeIfPresent(Bool.self, forKey: .showsOverlay) ?? defaults.showsOverlay
        warnsAboutLowBattery = try container.decodeIfPresent(Bool.self, forKey: .warnsAboutLowBattery) ?? defaults.warnsAboutLowBattery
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

/// One `Codable` value in one JSON file.
public struct JSONFile<Value: Codable & Sendable>: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Nil when the file does not exist. Throws when it cannot be read.
    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: Data(contentsOf: fileURL))
    }

    public func save(_ value: Value) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: fileURL, options: .atomic)
    }
}
