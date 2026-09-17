import Foundation

/// JSON persistence for `MouseSettings` at `~/Library/Application Support/AW620M/settings.json`.
/// Lighting cannot be read back from the mouse (§8), so the file is the source of truth for it.
public struct SettingsStore: Sendable {
    public enum StoreError: Error, Equatable, CustomStringConvertible {
        /// The file was written by a newer app version.
        case newerSchema(found: Int, supported: Int)

        public var description: String {
            switch self {
            case .newerSchema(let found, let supported):
                "settings.json uses schema \(found); this app supports up to \(supported)"
            }
        }
    }

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// The default location inside Application Support.
    public static func standard(fileManager: FileManager = .default) -> SettingsStore {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return SettingsStore(fileURL: base.appendingPathComponent("AW620M/settings.json"))
    }

    /// Returns nil when no file exists. Throws for unreadable JSON or a newer schema.
    public func load() throws -> MouseSettings? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        let probe = try decoder.decode(SchemaProbe.self, from: data)
        guard probe.schemaVersion <= MouseSettings.currentSchemaVersion else {
            throw StoreError.newerSchema(found: probe.schemaVersion, supported: MouseSettings.currentSchemaVersion)
        }
        return try decoder.decode(MouseSettings.self, from: data)
    }

    /// Atomic write with sorted keys so the file diffs cleanly.
    public func save(_ settings: MouseSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var copy = settings
        copy.schemaVersion = MouseSettings.currentSchemaVersion
        let data = try encoder.encode(copy)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private struct SchemaProbe: Decodable {
        let schemaVersion: Int
    }
}
