import Foundation

public struct BatterySample: Sendable, Hashable, Codable, Identifiable {
    public var date: Date
    public var percent: Int
    public var isCharging: Bool

    public var id: Date { date }

    public init(date: Date, percent: Int, isCharging: Bool) {
        self.date = date
        self.percent = percent
        self.isCharging = isCharging
    }
}

/// Battery levels over time and what they say about the time that is left.
public struct BatteryHistory: Sendable, Hashable, Codable {
    /// Older samples are dropped.
    public static let maximumAge: TimeInterval = 30 * day
    /// An unchanged level is stored again after this time, so that the chart has no long gaps.
    public static let heartbeat: TimeInterval = 3600
    private static let day: TimeInterval = 24 * 3600

    public private(set) var samples: [BatterySample]

    public init(samples: [BatterySample] = []) {
        self.samples = samples.sorted { $0.date < $1.date }
    }

    /// Adds a report of the mouse. Reports arrive every 30 seconds; only a changed level, a changed
    /// charging state or a heartbeat is stored. Returns true when the history changed.
    @discardableResult
    public mutating func record(percent: Int, isCharging: Bool, at date: Date) -> Bool {
        if let last = samples.last {
            // The system clock moved back; a sample out of order would break the estimate.
            guard date > last.date else { return false }
            let isUnchanged = last.percent == percent && last.isCharging == isCharging
            if isUnchanged, date.timeIntervalSince(last.date) < BatteryHistory.heartbeat { return false }
        }
        samples.append(BatterySample(date: date, percent: percent, isCharging: isCharging))
        samples.removeAll { date.timeIntervalSince($0.date) > BatteryHistory.maximumAge }
        return true
    }

    /// The samples since the mouse was last charged.
    ///
    /// The mouse derives the level from a voltage, so it can go up by a point or two when it rests.
    /// A rise above that means it was charged while the app did not see it.
    public var currentDischarge: ArraySlice<BatterySample> {
        guard let last = samples.last, !last.isCharging else { return [] }
        var start = samples.endIndex - 1
        while start > samples.startIndex {
            let earlier = samples[start - 1]
            if earlier.isCharging || samples[start].percent > earlier.percent + 2 { break }
            start -= 1
        }
        return samples[start...]
    }

    /// The lowest level since the last charge. A low battery alert compares with this instead of the
    /// last level, because the level wavers and would cross a threshold several times.
    public var lowestSinceCharge: Int? {
        currentDischarge.map(\.percent).min() ?? samples.last?.percent
    }

    /// Percent per day since the last charge, idle time included.
    /// Nil until the level fell by three points over at least two hours: less than that says nothing.
    public func dailyUse() -> Double? {
        let run = currentDischarge
        guard let first = run.first, let last = run.last else { return nil }
        let elapsed = last.date.timeIntervalSince(first.date)
        let drop = first.percent - last.percent
        guard drop >= 3, elapsed >= 2 * 3600 else { return nil }
        return Double(drop) * BatteryHistory.day / elapsed
    }

    /// Time until the battery is empty at the pace of `dailyUse`.
    public func timeRemaining() -> TimeInterval? {
        guard let use = dailyUse(), let last = samples.last else { return nil }
        return Double(last.percent) / use * BatteryHistory.day
    }

    /// When the mouse came off the cable. Nil while it charges, and when the history does not reach
    /// back to the last charge.
    public var lastCharge: Date? {
        let run = currentDischarge
        guard run.startIndex > samples.startIndex, let first = run.first else { return nil }
        let before = samples[run.startIndex - 1]
        // A charge that the app did not see ended some time before the first higher level.
        return before.isCharging ? before.date : first.date
    }

    /// "About 9 days left", "About 5 hours left". Rounded, because the estimate is rough.
    public static func describe(timeRemaining: TimeInterval) -> String {
        let hours = timeRemaining / 3600
        if hours < 1 { return "Less than an hour left" }
        if hours < 36 {
            let value = Int(hours.rounded())
            return "About \(value) \(value == 1 ? "hour" : "hours") left"
        }
        return "About \(Int((hours / 24).rounded())) days left"
    }

    /// The threshold that a fall from `previous` to `current` crossed, for a low battery alert.
    /// Falling through both at once reports the lower one.
    public static func crossedAlertThreshold(from previous: Int?, to current: Int, thresholds: [Int] = [20, 10]) -> Int? {
        guard let previous else { return nil }
        return thresholds.sorted().first { previous > $0 && current <= $0 }
    }
}
