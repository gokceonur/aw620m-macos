import Foundation

/// The five onboard DPI stages and which one is active. See `docs/protocol.md` §6.
public struct DPIStages: Sendable, Hashable, Codable {
    public static let count = ProtocolConstants.dpiStageCount
    public static let range = ProtocolConstants.dpiMinimum...ProtocolConstants.dpiMaximum
    public static let step = ProtocolConstants.dpiUnit

    /// Exactly five values, each a multiple of `step` inside `range`.
    public var values: [Int]
    /// 0-based index of the active stage.
    public var activeIndex: Int

    public init(values: [Int], activeIndex: Int) {
        precondition(values.count == DPIStages.count, "DPIStages needs \(DPIStages.count) values")
        self.values = values.map(DPIStages.normalize)
        self.activeIndex = min(max(activeIndex, 0), DPIStages.count - 1)
    }

    /// Files can be edited by hand or damaged. A list of another length is cut or filled up here,
    /// because the rest of the app relies on exactly five valid values.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try container.decode([Int].self, forKey: .values)
        let fallback = DPIStages.factoryDefault.values
        self.init(
            values: fallback.indices.map { $0 < stored.count ? stored[$0] : fallback[$0] },
            activeIndex: try container.decodeIfPresent(Int.self, forKey: .activeIndex) ?? 0
        )
    }

    /// Rounds to the nearest step and clamps into the supported range.
    public static func normalize(_ dpi: Int) -> Int {
        // Clamped first: a huge number from a file would overflow in the multiplication.
        let clamped = min(max(dpi, range.lowerBound), range.upperBound)
        return Int((Double(clamped) / Double(step)).rounded()) * step
    }

    /// The stage value for text that the user typed, or nil when the text holds no digit.
    ///
    /// Only the digits count, so "1.600", "1,600" and "1600 dpi" all give 1600. The result is
    /// normalized: "1850" gives 1900 and "40000" gives the maximum.
    public static func value(fromTypedText text: String) -> Int? {
        // Nine digits always fit into `Int`; a longer number is above the maximum anyway.
        let digits = String(text.unicodeScalars.filter { ("0"..."9").contains($0) }.prefix(9).map(Character.init))
        guard let number = Int(digits) else { return nil }
        return normalize(number)
    }

    public var activeValue: Int { values[activeIndex] }

    /// False when a stage is slower than the one before it, so that "DPI up" would slow down.
    public var isAscending: Bool { zip(values, values.dropFirst()).allSatisfy(<=) }

    /// The same values from slow to fast. The speed in use stays in use.
    public func sorted() -> DPIStages {
        let order = values.indices.sorted { (values[$0], $0) < (values[$1], $1) }
        return DPIStages(values: order.map { values[$0] }, activeIndex: order.firstIndex(of: activeIndex) ?? activeIndex)
    }

    public static let factoryDefault = DPIStages(values: [800, 1200, 1600, 3200, 6400], activeIndex: 1)
}

/// Polling interval codes of the `40 04` command. See `docs/protocol.md` §7.
public enum PollingRate: UInt8, Sendable, CaseIterable, Codable {
    case hz1000 = 0
    case hz500 = 1
    case hz333 = 2
    case hz250 = 3

    public var hertz: Int {
        switch self {
        case .hz1000: 1000
        case .hz500: 500
        case .hz333: 333
        case .hz250: 250
        }
    }

    public var intervalMilliseconds: Int { Int(rawValue) + 1 }

    public var label: String { "\(hertz) Hz" }
}
