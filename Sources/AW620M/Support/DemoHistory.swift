import AW620MKit
import Foundation

extension BatteryHistory {
    /// Twelve made-up days for `--demo`: a charge, then a slow discharge to the 76 % that the demo
    /// mouse reports. Days with little use drain less, as real ones do.
    static func demo(endingAt end: Date = Date()) -> BatteryHistory {
        let dailyDrain: [Double] = [4, 5, 1, 1, 6, 4, 5, 3]
        var samples: [BatterySample] = []
        let day: TimeInterval = 24 * 3600
        var level = 34.0
        for hour in stride(from: 0, to: 96, by: 4) {
            samples.append(BatterySample(date: end.addingTimeInterval(-12 * day + Double(hour) * 3600), percent: Int(level), isCharging: false))
            level -= 0.75
        }
        let charge = end.addingTimeInterval(-8 * day)
        for step in 0...5 {
            samples.append(BatterySample(date: charge.addingTimeInterval(Double(step) * 1500), percent: min(100, 18 + step * 17), isCharging: true))
        }
        level = 105
        for (index, drain) in dailyDrain.enumerated() {
            for part in 0..<4 {
                level -= drain / 4
                let date = charge.addingTimeInterval(Double(index) * day + Double(part) * 6 * 3600 + 4 * 3600)
                guard date < end else { continue }
                samples.append(BatterySample(date: date, percent: min(100, Int(level.rounded())), isCharging: false))
            }
        }
        return BatteryHistory(samples: samples)
    }
}
