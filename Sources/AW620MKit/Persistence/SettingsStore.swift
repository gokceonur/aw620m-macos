import Foundation

/// JSON persistence for the `ProfileLibrary` at `~/Library/Application Support/AW620M/settings.json`.
/// Lighting cannot be read back from the mouse (§8), so the file is the source of truth for it.
/// Schema 1 held a single `MouseSettings`; `load` migrates it into the library.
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
        let base =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return SettingsStore(fileURL: base.appendingPathComponent("AW620M/settings.json"))
    }

    /// Returns nil when no file exists. Throws for unreadable JSON or a newer schema.
    public func load() throws -> ProfileLibrary? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        let probe = try decoder.decode(SchemaProbe.self, from: data)
        guard probe.schemaVersion <= ProfileLibrary.currentSchemaVersion else {
            throw StoreError.newerSchema(found: probe.schemaVersion, supported: ProfileLibrary.currentSchemaVersion)
        }
        if probe.schemaVersion < ProfileLibrary.currentSchemaVersion {
            return ProfileLibrary(migrating: try decoder.decode(MouseSettings.self, from: data))
        }
        return try decoder.decode(ProfileLibrary.self, from: data).normalized()
    }

    public func save(_ library: ProfileLibrary) throws {
        try file.save(library.normalized())
    }

    /// See `JSONFile.setAside`.
    @discardableResult
    public func setAside() throws -> URL? { try file.setAside() }

    private var file: JSONFile<ProfileLibrary> { JSONFile(fileURL: fileURL) }

    private struct SchemaProbe: Decodable {
        let schemaVersion: Int
    }
}
