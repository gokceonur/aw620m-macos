import AW620MKit
import Foundation

extension BatteryHistory {
    /// Twelve made-up days for `--demo`: a charge, then a slow discharge to the level that the demo
    /// mouse reports. Days with little use drain less, as real ones do.
    static func demo(endingAt end: Date = Date(), level current: Int) -> BatteryHistory {
        let weights: [Double] = [4, 5, 1, 1, 6, 4, 5, 3]
        // The charge ends a little above full, so that the first hours stay at 100 %.
        let dailyDrain = weights.map { $0 / weights.reduce(0, +) * Double(105 - current) }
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

extension ProfileLibrary {
    /// Five profiles as somebody might have them, so that the demo shows what profiles are for.
    static var demo: ProfileLibrary {
        func profile(_ slot: Int, _ name: String, _ look: String, dpi: [Int], stage: Int, rate: PollingRate = .hz1000, buttons: [ButtonID: ButtonAction] = [:]) -> MouseProfile {
            var profile = MouseProfile.factoryDefault(slot: slot)
            profile.name = name
            profile.settings.dpi = DPIStages(values: dpi, activeIndex: stage)
            profile.settings.pollingRate = rate
            profile.settings.buttons = buttons
            if let lighting = LightingLook.ready.first(where: { $0.name == look })?.lighting { profile.settings.lighting = lighting }
            profile.isSynced = true
            profile.isLightingOnMouse = true
            return profile
        }
        return ProfileLibrary(
            activeSlot: 1,
            profiles: [
                profile(1, "Everyday", "", dpi: [800, 1200, 1600, 3200, 6400], stage: 1),
                profile(2, "Shooter", "Ember", dpi: [400, 800, 1200, 1600, 3200], stage: 1, buttons: [.side2: .sniper, .side1: .keyboard(KeyboardKey(usage: 0x19))]),
                profile(3, "Strategy", "Aurora", dpi: [800, 1600, 2400, 3200, 6400], stage: 2, buttons: [.wheel: .keyboard(KeyboardKey(usage: 0x2C))]),
                profile(4, "Editing", "Arcade", dpi: [600, 1000, 1600, 2400, 4800], stage: 1, rate: .hz500, buttons: [.side2: .keyboard(KeyboardKey(usage: 0x1D, modifiers: .leftCommand)), .side1: .media(.playPause)]),
                profile(5, "Travel", "Prism", dpi: [800, 1200, 1600, 2000, 2400], stage: 1, rate: .hz250),
            ])
    }
}
