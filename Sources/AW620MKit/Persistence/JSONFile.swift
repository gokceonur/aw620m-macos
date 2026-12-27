import Foundation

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

    /// Atomic write with sorted keys, so that the file diffs cleanly.
    public func save(_ value: Value) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(value).write(to: fileURL, options: .atomic)
    }

    /// Renames a file that could not be read, so that the next `save` does not replace it. Returns
    /// the new place, or nil when there was no file.
    @discardableResult
    public func setAside(at date: Date = Date()) throws -> URL? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let stamp = date.formatted(
            .verbatim(
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
                timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let name = fileURL.deletingPathExtension().lastPathComponent
        let target = fileURL.deletingLastPathComponent().appendingPathComponent("\(name) (unreadable \(stamp)).json")
        try FileManager.default.moveItem(at: fileURL, to: target)
        return target
    }
}
