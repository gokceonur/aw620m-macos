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

    /// Rounds to the nearest step and clamps into the supported range.
    public static func normalize(_ dpi: Int) -> Int {
        let rounded = Int((Double(dpi) / Double(step)).rounded()) * step
        return min(max(rounded, range.lowerBound), range.upperBound)
    }

    public var activeValue: Int { values[activeIndex] }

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
