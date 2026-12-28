import AW620MKit
import Foundation
import Testing

@Suite struct BatteryHistoryTests {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)
    private func hours(_ value: Double) -> Date { start.addingTimeInterval(value * 3600) }

    @Test func storesOnlyChangesAndHeartbeats() {
        var history = BatteryHistory()
        let changes = [
            history.record(percent: 80, isCharging: false, at: start),
            history.record(percent: 80, isCharging: false, at: start.addingTimeInterval(30)),
            history.record(percent: 79, isCharging: false, at: start.addingTimeInterval(60)),
            history.record(percent: 79, isCharging: true, at: start.addingTimeInterval(90)),
            history.record(percent: 79, isCharging: true, at: start.addingTimeInterval(90 + 3600)),
        ]
        #expect(changes == [true, false, true, true, true])
        #expect(history.samples.count == 4)
    }

    @Test func ignoresAClockThatMovedBack() {
        var history = BatteryHistory()
        history.record(percent: 80, isCharging: false, at: hours(5))
        let changed = history.record(percent: 70, isCharging: false, at: hours(4))
        #expect(!changed)
        #expect(history.samples.map(\.percent) == [80])
    }

    @Test func dropsOldSamples() {
        var history = BatteryHistory()
        history.record(percent: 80, isCharging: false, at: start)
        history.record(percent: 40, isCharging: false, at: start.addingTimeInterval(BatteryHistory.maximumAge + 1))
        #expect(history.samples.map(\.percent) == [40])
    }

    @Test func estimatesFromTheCurrentDischarge() throws {
        var history = BatteryHistory()
        // An older, fast discharge and a charge must not count.
        history.record(percent: 50, isCharging: false, at: hours(0))
        history.record(percent: 20, isCharging: false, at: hours(1))
        history.record(percent: 60, isCharging: true, at: hours(2))
        history.record(percent: 100, isCharging: false, at: hours(3))
        history.record(percent: 90, isCharging: false, at: hours(23))
        // 10 points in 20 hours: 90 points last 180 hours.
        let remaining = try #require(history.timeRemaining())
        #expect(abs(remaining / 3600 - 180) < 0.001)
    }

    @Test func smallRisesAreNoiseAndLargeOnesAreACharge() {
        let noisy = BatteryHistory(samples: [
            BatterySample(date: hours(0), percent: 80, isCharging: false),
            BatterySample(date: hours(5), percent: 76, isCharging: false),
            BatterySample(date: hours(6), percent: 77, isCharging: false),
        ])
        #expect(noisy.currentDischarge.count == 3)
        let charged = BatteryHistory(samples: noisy.samples + [BatterySample(date: hours(9), percent: 95, isCharging: false)])
        #expect(charged.currentDischarge.map(\.percent) == [95])
        #expect(charged.timeRemaining() == nil)
    }

    @Test func noEstimateWithoutEnoughData() {
        #expect(BatteryHistory().timeRemaining() == nil)
        let short = BatteryHistory(samples: [
            BatterySample(date: hours(0), percent: 80, isCharging: false),
            BatterySample(date: hours(1), percent: 70, isCharging: false),
        ])
        #expect(short.timeRemaining() == nil)
        let flat = BatteryHistory(samples: [
            BatterySample(date: hours(0), percent: 80, isCharging: false),
            BatterySample(date: hours(9), percent: 78, isCharging: false),
        ])
        #expect(flat.timeRemaining() == nil)
        let charging = BatteryHistory(samples: [
            BatterySample(date: hours(0), percent: 80, isCharging: false),
            BatterySample(date: hours(9), percent: 60, isCharging: true),
        ])
        #expect(charging.timeRemaining() == nil)
    }

    @Test func dailyUseAndLastCharge() throws {
        let day: TimeInterval = 24 * 3600
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let history = BatteryHistory(samples: [
            BatterySample(date: start, percent: 30, isCharging: false),
            BatterySample(date: start + day, percent: 60, isCharging: true),
            BatterySample(date: start + 2 * day, percent: 100, isCharging: false),
            BatterySample(date: start + 4 * day, percent: 90, isCharging: false),
        ])
        #expect(history.dailyUse() == 5)
        #expect(history.timeRemaining() == 18 * day)
        #expect(history.lastCharge == start + day)
    }

    @Test func aChargeNobodySawCountsToo() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let history = BatteryHistory(samples: [
            BatterySample(date: start, percent: 30, isCharging: false),
            BatterySample(date: start + 3600, percent: 95, isCharging: false),
        ])
        #expect(history.lastCharge == start + 3600)
        #expect(BatteryHistory(samples: [history.samples[0]]).lastCharge == nil)
    }

    @Test func descriptions() {
        #expect(BatteryHistory.describe(timeRemaining: 1200) == "Less than an hour left")
        #expect(BatteryHistory.describe(timeRemaining: 3600) == "About 1 hour left")
        #expect(BatteryHistory.describe(timeRemaining: 5.2 * 3600) == "About 5 hours left")
        #expect(BatteryHistory.describe(timeRemaining: 9 * 24 * 3600) == "About 9 days left")
    }

    @Test func alertThresholds() {
        #expect(BatteryHistory.crossedAlertThreshold(from: 21, to: 20) == 20)
        #expect(BatteryHistory.crossedAlertThreshold(from: 20, to: 19) == nil)
        #expect(BatteryHistory.crossedAlertThreshold(from: 25, to: 8) == 10)
        #expect(BatteryHistory.crossedAlertThreshold(from: nil, to: 8) == nil)
        #expect(BatteryHistory.crossedAlertThreshold(from: 8, to: 60) == nil)
    }

    @Test func jsonFileRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("aw620m-\(UUID().uuidString)/battery.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let file = JSONFile<BatteryHistory>(fileURL: url)
        #expect(try file.load() == nil)
        let history = BatteryHistory(samples: [BatterySample(date: start, percent: 71, isCharging: true)])
        try file.save(history)
        #expect(try file.load() == history)
    }
}
