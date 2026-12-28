import Foundation

/// One or more profiles as a file that people can keep or share (`.aw620m`).
///
/// The mouse cannot report its lighting and its keyboard assignments, so without such a file they
/// exist only in the app's own folder on one Mac.
public struct ProfileDocument: Sendable, Hashable, Codable {
    public struct Entry: Sendable, Hashable, Codable {
        public var slot: Int
        public var name: String
        public var settings: MouseSettings
    }

    public enum ReadError: Error, Equatable {
        case notAProfile
        case newerVersion
    }

    public static let fileExtension = "aw620m"
    private static let formatName = "aw620m-profiles"
    private static let currentVersion = 1

    private var format = ProfileDocument.formatName
    private var version = ProfileDocument.currentVersion
    public var profiles: [Entry]

    public init(_ profiles: [MouseProfile]) {
        self.profiles = profiles.map { Entry(slot: $0.slot, name: $0.name, settings: $0.settings) }
    }

    /// Reads a file. Values out of range are corrected by the models themselves.
    public init(data: Data) throws(ReadError) {
        let decoder = JSONDecoder()
        struct Header: Decodable { let format: String; let version: Int }
        guard let header = try? decoder.decode(Header.self, from: data), header.format == ProfileDocument.formatName else { throw .notAProfile }
        guard header.version <= ProfileDocument.currentVersion else { throw .newerVersion }
        guard let document = try? decoder.decode(ProfileDocument.self, from: data), !document.profiles.isEmpty,
            document.profiles.allSatisfy({ ProfileLibrary.slots.contains($0.slot) })
        else { throw .notAProfile }
        self = document
        // A shared file must not take the left button away: without it nobody can click "Revert".
        for index in profiles.indices {
            profiles[index].settings.buttons = profiles[index].settings.buttons.filter { ButtonID.assignable.contains($0.key) }
        }
    }

    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
