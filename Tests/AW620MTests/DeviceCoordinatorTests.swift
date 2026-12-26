import AW620MKit
import Foundation
import Testing
@testable import AW620M

/// The coordinator against the demo mouse, which keeps its own memory per slot.
@MainActor
@Suite struct DeviceCoordinatorTests {
    /// One app with its mouse and a settings folder that is deleted at the end.
    @MainActor
    private final class Desk {
        let state = DeviceState()
        let mouse: FakeTransport
        let coordinator: DeviceCoordinator
        let folder: URL
        var overlays: [OverlayMessage] = []

        init(battery: Int = 76) {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("aw620m-tests-\(UUID().uuidString)")
            mouse = FakeTransport.demo(startBattery: battery)
            state.isDemo = true
            coordinator = DeviceCoordinator(
                state: state,
                transport: mouse,
                policy: RetryPolicy(maxAttempts: 2, backoff: [.milliseconds(5)], replyTimeout: .seconds(2), statusRefreshInterval: nil),
                store: SettingsStore(fileURL: folder.appendingPathComponent("settings.json")),
                automationDelay: .milliseconds(5)
            )
            coordinator.showOverlay = { [weak self] in self?.overlays.append($0) }
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        /// Connects and writes the profile once, so that nothing is left to apply.
        func start() async throws {
            await coordinator.start()
            try await wait { self.state.deviceSettings != nil && !self.state.isLoadingSettings }
            await coordinator.applyDraft()
            try #require(!state.needsApply)
        }

        func sleepMouse() async throws {
            await mouse.emit(FakeTransport.rfLinkReport(linked: false))
            try await wait { !self.state.isLinked }
        }

        func wakeMouse() async throws {
            await mouse.emit(FakeTransport.rfLinkReport(linked: true))
            try await wait { self.state.isLinked && self.state.deviceSettings != nil && !self.state.isLoadingSettings }
        }

        func wait(_ what: Comment = "condition", until condition: () -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(5)
            while !condition() {
                try #require(ContinuousClock.now < end, "timed out: \(what)")
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        /// Long enough for a debounced or automatic write to happen, if one was going to.
        func settle() async throws { try await Task.sleep(for: .milliseconds(350)) }

        func writtenColors(of zone: LightingZone) async -> [[UInt8]] {
            await mouse.writes.filter { $0[0] == 0x40 && $0[1] == zone.subcommand }.map { [$0[7], $0[8], $0[9]] }
        }
    }

    private let redLight = LightingSetting(effect: .color, colors: [.red])

    // MARK: Edits

    @Test func editsSurviveAMouseThatFallsAsleep() async throws {
        let desk = Desk()
        try await desk.start()
        desk.state.draft.dpi.values[0] = 500
        desk.state.draft.buttons[.side1] = .media(.mute)
        try await desk.sleepMouse()
        #expect(desk.state.needsApply)
        try await desk.wakeMouse()
        #expect(desk.state.draft.dpi.values[0] == 500)
        #expect(desk.state.draft.buttons[.side1] == .media(.mute))
        await desk.coordinator.applyDraft()
        #expect(!desk.state.needsApply)
        #expect(desk.state.library.active.settings.dpi.values[0] == 500)
    }

    @Test func aColorPickedWhileTheMouseSleepsReachesItLater() async throws {
        let desk = Desk()
        try await desk.start()
        try await desk.sleepMouse()
        await desk.mouse.clearWrites()
        desk.state.draft.lighting[.logo] = redLight
        desk.coordinator.previewLighting(.logo, redLight)
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo).isEmpty)
        #expect(desk.state.lastError == nil)
        try await desk.wakeMouse()
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo) == [[255, 0, 0]])
        #expect(await desk.writtenColors(of: .side).isEmpty)
    }

    @Test func aRevertWhileTheMouseSleepsReachesItLater() async throws {
        let desk = Desk()
        try await desk.start()
        desk.state.draft.lighting[.logo] = redLight
        desk.coordinator.previewLighting(.logo, redLight)
        try await desk.settle()
        try await desk.sleepMouse()
        desk.coordinator.revertDraft()
        #expect(!desk.state.needsApply)
        await desk.mouse.clearWrites()
        try await desk.wakeMouse()
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo) == [[0x00, 0xB0, 0xF0]])
    }

    @Test func anEditDuringApplyIsNotTakenForWritten() async throws {
        let desk = Desk()
        try await desk.start()
        desk.state.draft.dpi.values[0] = 500
        let apply = Task { await desk.coordinator.applyDraft() }
        try await desk.wait { desk.state.isApplying }
        desk.state.draft.dpi.values[1] = 900
        await apply.value
        #expect(desk.state.needsApply)
        #expect(desk.state.library.active.settings.dpi.values[1] != 900)
        await desk.coordinator.applyDraft()
        #expect(desk.state.library.active.settings.dpi.values[1] == 900)
    }

    // MARK: Automation

    private func addRule(_ desk: Desk, slot: Int = 3) {
        desk.coordinator.updatePreferences { $0.setRule(ProfileRule(bundleIdentifier: "com.game", appName: "Game", slot: slot)) }
    }

    @Test func anAppBringsItsProfileAndGivesTheOldOneBack() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        desk.coordinator.appBecameActive("com.game")
        try await desk.wait { desk.state.library.activeSlot == 3 && desk.state.switchingToSlot == nil }
        #expect(desk.state.automation.activeRule?.appName == "Game")
        desk.coordinator.appBecameActive("com.other")
        try await desk.wait { desk.state.library.activeSlot == 1 && desk.state.switchingToSlot == nil }
        try await desk.settle()
        #expect(desk.overlays.count == 2)
    }

    @Test func passingThroughAnAppDoesNotWrite() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        await desk.mouse.clearWrites()
        desk.coordinator.appBecameActive("com.game")
        desk.coordinator.appBecameActive("com.other")
        try await desk.settle()
        #expect(await desk.mouse.writes.isEmpty)
    }

    @Test func theProfileFollowsWhenTheMouseWakesUp() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        try await desk.sleepMouse()
        desk.coordinator.appBecameActive("com.game")
        try await desk.settle()
        #expect(desk.state.library.activeSlot == 1)
        #expect(desk.state.pendingAutomationSlot == 3)
        try await desk.wakeMouse()
        try await desk.wait { desk.state.library.activeSlot == 3 }
        try await desk.wait { desk.state.pendingAutomationSlot == nil }
    }

    @Test func editsThatAreNotAppliedHoldTheAutomationBack() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        desk.state.draft.dpi.values[0] = 500
        desk.coordinator.appBecameActive("com.game")
        try await desk.settle()
        #expect(desk.state.library.activeSlot == 1)
        #expect(desk.state.draft.dpi.values[0] == 500)
        await desk.coordinator.applyDraft()
        try await desk.wait { desk.state.library.activeSlot == 3 }
        #expect(desk.state.library[1].settings.dpi.values[0] == 500)
    }

    @Test func aProfileTheUserPicksStays() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        desk.coordinator.appBecameActive("com.game")
        try await desk.wait { desk.state.library.activeSlot == 3 && desk.state.switchingToSlot == nil }
        await desk.coordinator.selectProfile(5)
        desk.coordinator.appBecameActive("com.other")
        try await desk.settle()
        #expect(desk.state.library.activeSlot == 5)
    }

    @Test func turningTheAutomationOffForgetsWhatWasPending() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        try await desk.sleepMouse()
        desk.coordinator.appBecameActive("com.game")
        try await desk.settle()
        desk.coordinator.updatePreferences { $0.isAutomationEnabled = false }
        try await desk.wakeMouse()
        try await desk.settle()
        #expect(desk.state.library.activeSlot == 1)
    }

    @Test func preferencesAreKept() async throws {
        let desk = Desk()
        addRule(desk, slot: 4)
        let saved = try JSONFile<AppPreferences>(fileURL: desk.folder.appendingPathComponent("preferences.json")).load()
        #expect(saved?.rules.map(\.slot) == [4])
    }

    // MARK: Overlay

    @Test func theDPIButtonShowsTheStage() async throws {
        let desk = Desk()
        try await desk.start()
        await desk.mouse.pressDPIButton(movingTo: 3)
        try await desk.wait { !desk.overlays.isEmpty }
        guard case .dpiStage(let index, let value, _) = desk.overlays[0] else { Issue.record("wrong overlay"); return }
        #expect(index == 3)
        #expect(value == desk.state.draft.dpi.values[3])
        #expect(!desk.state.needsApply)
    }

    @Test func aStagePickedInTheAppShowsNoOverlay() async throws {
        let desk = Desk()
        try await desk.start()
        await desk.coordinator.selectDPIStage(4)
        try await desk.settle()
        #expect(desk.overlays.isEmpty)
        #expect(desk.state.draft.dpi.activeIndex == 4)
        #expect(!desk.state.needsApply)
    }

    @Test func theOverlayCanBeTurnedOff() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.updatePreferences { $0.showsOverlay = false }
        await desk.mouse.pressDPIButton(movingTo: 3)
        try await desk.wait { desk.state.draft.dpi.activeIndex == 3 }
        try await desk.settle()
        #expect(desk.overlays.isEmpty)
    }

    @Test func aLevelThatWaversAroundTheThresholdWarnsOnce() async throws {
        let desk = Desk()
        try await desk.start()
        for level in [21, 20, 21, 20, 22, 20, 19] {
            await desk.mouse.emit(FakeTransport.statusReport(battery: level))
        }
        try await desk.wait { desk.state.batteryPercent == 19 }
        #expect(desk.overlays == [.lowBattery(percent: 20)])
    }

    @Test func aButtonDoesNotStayPressedWhenTheMouseGoesAway() async throws {
        let desk = Desk()
        try await desk.start()
        var press = Packet(prefix: [0xC0, 0x07, 0x0A, 0x00]).bytes
        press[4 + 3] = 0xB0
        await desk.mouse.emit(press)
        try await desk.wait { desk.state.pressedButton == .side1 }
        try await desk.sleepMouse()
        #expect(desk.state.pressedButton == nil)
    }

    @Test func aFallingBatteryWarnsOnce() async throws {
        let desk = Desk()
        try await desk.start()
        for level in [21, 20, 20, 19] {
            await desk.mouse.emit(FakeTransport.statusReport(battery: level))
        }
        try await desk.wait { desk.state.batteryPercent == 19 }
        #expect(desk.overlays == [.lowBattery(percent: 20)])
    }
}
