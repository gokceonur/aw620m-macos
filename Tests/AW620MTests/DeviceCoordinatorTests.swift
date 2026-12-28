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
        private let ownsFolder: Bool
        var overlays: [OverlayMessage] = []

        /// - Parameter folder: Another desk's folder, to see what is left after a restart.
        init(battery: Int = 76, folder: URL? = nil, replyTimeout: Duration = .seconds(2)) {
            ownsFolder = folder == nil
            self.folder = folder ?? FileManager.default.temporaryDirectory.appendingPathComponent("aw620m-tests-\(UUID().uuidString)")
            mouse = FakeTransport.demo(startBattery: battery)
            state.isDemo = true
            coordinator = DeviceCoordinator(
                state: state,
                transport: mouse,
                policy: RetryPolicy(maxAttempts: 2, backoff: [.milliseconds(5)], replyTimeout: replyTimeout, statusRefreshInterval: nil),
                files: DataFolder(self.folder),
                automationDelay: .milliseconds(5)
            )
            coordinator.showOverlay = { [weak self] in self?.overlays.append($0) }
        }

        deinit { if ownsFolder { try? FileManager.default.removeItem(at: folder) } }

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

        /// The report that arrives every 30 seconds.
        func reportStatus() async throws {
            await mouse.emit(FakeTransport.statusReport(battery: 70))
            try await settle()
        }

        /// Waits until nothing runs and nothing waits any more.
        func finishSwitching(to slot: Int) async throws {
            try await wait { self.state.library.activeSlot == slot && !self.state.isBusy && self.state.pendingSlot == nil }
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
        desk.coordinator.edit {
            $0.dpi.values[0] = 500; $0.buttons[.side1] = .media(.mute)
        }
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
        desk.coordinator.edit { $0.lighting[.logo] = redLight }
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo).isEmpty)
        #expect(desk.state.problem == nil)
        try await desk.wakeMouse()
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo) == [[255, 0, 0]])
        #expect(await desk.writtenColors(of: .side).isEmpty)
    }

    @Test func aRevertWhileTheMouseSleepsReachesItLater() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.lighting[.logo] = redLight }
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
        desk.coordinator.edit { $0.dpi.values[0] = 500 }
        let apply = Task { await desk.coordinator.applyDraft() }
        try await desk.wait { desk.state.isApplying }
        desk.coordinator.edit { $0.dpi.values[1] = 900 }
        await apply.value
        #expect(desk.state.needsApply)
        #expect(desk.state.library.active.settings.dpi.values[1] != 900)
        await desk.coordinator.applyDraft()
        #expect(desk.state.library.active.settings.dpi.values[1] == 900)
    }

    @Test func undoTakesAnEditBackOnTheMouseToo() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.lighting[.logo] = redLight }
        try await desk.settle()
        await desk.mouse.clearWrites()
        desk.coordinator.undo()
        #expect(!desk.state.needsApply)
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo) == [[0x00, 0xB0, 0xF0]])
        desk.coordinator.redo()
        #expect(desk.state.draft.lighting[.logo] == redLight)
    }

    @Test func revertCanBeUndone() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.dpi.values[0] = 500 }
        desk.coordinator.revertDraft()
        #expect(!desk.state.needsApply)
        desk.coordinator.undo()
        #expect(desk.state.draft.dpi.values[0] == 500)
    }

    @Test func aButtonGoesBackToItsFactoryFunction() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.buttons[.side1] = .media(.mute) }
        await desk.coordinator.applyDraft()
        desk.coordinator.edit { $0.buttons[.side1] = .factoryDefault }
        #expect(desk.state.editSummary == "1 button changed")
        await desk.mouse.clearWrites()
        await desk.coordinator.applyDraft()
        #expect(await desk.mouse.writes.contains { $0[1] == ProtocolConstants.Sub.button && $0[4] == ButtonID.side1.rawValue && $0[5] == 0xFF })
    }

    // MARK: Edits that wait

    @Test func anotherProfileDoesNotDropEdits() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.lighting[.logo] = redLight }
        await desk.coordinator.selectProfile(2)
        #expect(desk.state.library.activeSlot == 2)
        #expect(!desk.state.hasUnappliedEdits)
        #expect(desk.state.displayedSettings(for: desk.state.library[1]).lighting[.logo] == redLight)
        await desk.mouse.clearWrites()
        await desk.coordinator.selectProfile(1)
        #expect(desk.state.hasUnappliedEdits)
        #expect(desk.state.draft.lighting[.logo] == redLight)
        // The mouse shows the stored light first and the edited one right after it.
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo).last == [255, 0, 0])
    }

    @Test func aProfileButtonOnTheMouseDoesNotDropEdits() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.pollingRate = .hz250 }
        // What the firmware does for "Next profile": it switches by itself and reports something.
        try await desk.mouse.write(Command.selectProfile(2).steps[0].packet)
        await desk.mouse.emit(FakeTransport.statusReport(battery: 70))
        try await desk.wait { desk.state.library.activeSlot == 2 && desk.state.switchingToSlot == nil }
        #expect(desk.state.heldEdits[1]?.draft.pollingRate == .hz250)
    }

    @Test func editsSurviveARestart() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.dpi.values[0] = 500 }
        await desk.coordinator.selectProfile(2)
        desk.coordinator.edit { $0.lighting[.side] = redLight }
        desk.coordinator.saveEdits() // what the app does when it quits

        let next = Desk(folder: desk.folder)
        #expect(next.state.library.activeSlot == 2)
        #expect(next.state.draft.lighting[.side] == redLight)
        #expect(next.state.heldEdits[1]?.draft.dpi.values[0] == 500)
    }

    @Test func appliedEditsLeaveNoFile() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.dpi.values[0] = 500 }
        desk.coordinator.saveEdits()
        let file = desk.folder.appendingPathComponent("edits.json").path
        #expect(FileManager.default.fileExists(atPath: file))
        await desk.coordinator.applyDraft()
        #expect(!FileManager.default.fileExists(atPath: file))
    }

    // MARK: Files

    @Test func unreadableProfilesAreKept() async throws {
        let first = Desk()
        try FileManager.default.createDirectory(at: first.folder, withIntermediateDirectories: true)
        let newer = Data("{\"schemaVersion\": 99, \"profiles\": \"precious\"}".utf8)
        try newer.write(to: first.folder.appendingPathComponent("settings.json"))

        let desk = Desk(folder: first.folder)
        #expect(desk.state.visibleProblem?.title == "Your profiles come from a newer version of this app")
        try await desk.start()
        // A failure and a success later, the message about the file is still there.
        desk.coordinator.report(DeviceError.timeout, while: .selectingStage)
        await desk.coordinator.selectDPIStage(2)
        #expect(desk.state.visibleProblem?.advice.contains("unreadable") == true)
        desk.coordinator.dismissProblem()
        #expect(desk.state.visibleProblem == nil)
        let kept = try FileManager.default.contentsOfDirectory(at: first.folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.contains("unreadable") }
        #expect(try kept.map { try Data(contentsOf: $0) } == [newer])
    }

    @Test func anImportedProfileIsAnEdit() async throws {
        let desk = Desk()
        try await desk.start()
        var profile = MouseProfile.factoryDefault(slot: 4)
        profile.name = "Shared"
        profile.settings.dpi.values[0] = 300
        profile.settings.buttons[.side2] = .media(.mute)
        desk.coordinator.load(ProfileDocument([profile]))
        #expect(desk.state.activeProfile.name == "Shared")
        #expect(desk.state.draft.dpi.values[0] == 300)
        #expect(desk.state.draft.buttons[.side2] == .media(.mute))
        #expect(desk.state.library.active.settings.dpi.values[0] != 300)
        desk.coordinator.undo()
        #expect(!desk.state.hasUnappliedEdits)
    }

    @Test func aFileThatNamesNoButtonsChangesOnlyAssignedOnes() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.buttons[.side1] = .media(.mute) }
        await desk.coordinator.applyDraft()
        var profile = MouseProfile.factoryDefault(slot: 1)
        profile.settings.dpi = desk.state.draft.dpi
        desk.coordinator.load(ProfileDocument([profile]))
        #expect(desk.state.editSummary == "1 button changed")
        #expect(desk.state.draft.buttons[.side1] == .factoryDefault)
    }

    @Test func noButtonIsUnknownAfterASwitch() async throws {
        let desk = Desk()
        try await desk.start()
        desk.state.library[2].isSynced = true
        await desk.coordinator.selectProfile(2)
        #expect(ButtonAction.physicalButtons.allSatisfy { desk.state.action(of: $0) != nil })
    }

    @Test func aBackupBringsAllProfilesBack() async throws {
        let source = Desk()
        try await source.start()
        for slot in ProfileLibrary.slots { source.coordinator.renameProfile(slot, to: "Name \(slot)") }
        source.coordinator.edit { $0.dpi.values[0] = 300 }
        let backup = try ProfileDocument(data: source.coordinator.document(slots: Array(ProfileLibrary.slots)).data())

        let desk = Desk()
        try await desk.start()
        desk.coordinator.load(backup)
        #expect(desk.state.library.profiles.map(\.name) == (1...5).map { "Name \($0)" })
        #expect(desk.state.draft.dpi.values[0] == 300)
        #expect(desk.state.hasUnappliedEdits)
        await desk.coordinator.applyDraft()
        #expect(!desk.state.needsApply)
    }

    // MARK: Things that overlap

    /// Undo leads back to "nothing known about this button". The mouse still has the old action.
    @Test func undoAfterApplyIsWritten() async throws {
        let desk = Desk()
        desk.coordinator.edit { $0.buttons[.side1] = .media(.mute) }
        try await desk.start()
        desk.coordinator.undo()
        #expect(desk.state.editSummary == "1 button changed")
        await desk.coordinator.applyDraft()
        let map = try await desk.coordinator.device.readButtonMap()
        #expect(map.functionCode(for: .side1) == ButtonFunctionCode.factoryDefault)
        #expect(!desk.state.needsApply)
    }

    /// Without this, the color of profile 1 lands in slot 2.
    @Test(arguments: [0, 60, 120, 180]) func aColorPickedDuringASwitchStaysWithItsProfile(milliseconds: Int) async throws {
        let desk = Desk()
        try await desk.start()
        await desk.mouse.clearWrites()
        let change = Task { await desk.coordinator.requestProfile(2) }
        try await desk.wait { desk.state.switchingToSlot == 2 }
        try await Task.sleep(for: .milliseconds(milliseconds))
        guard desk.state.switchingToSlot == 2 else { return }
        desk.coordinator.edit { $0.lighting[.logo] = redLight }
        await change.value
        try await desk.settle()
        #expect(await desk.writtenColors(of: .logo).allSatisfy { $0 != [255, 0, 0] })
        #expect(desk.state.heldEdits[1]?.draft.lighting[.logo] == redLight)
    }

    @Test func aSliderThatPausesCausesNoProblem() async throws {
        let desk = Desk()
        try await desk.start()
        for step in 0..<8 {
            desk.coordinator.edit { $0.lighting[.logo]?.brightness = 10 + step }
            try await Task.sleep(for: .milliseconds(104 + step * 3))
        }
        try await desk.settle()
        #expect(desk.state.problem == nil)
        #expect(desk.coordinator.previews.shown[.logo]?.brightness == 17)
    }

    @Test func revertAfterAnApplyThatFailedHalfway() async throws {
        let desk = Desk(replyTimeout: .milliseconds(150))
        try await desk.start()
        desk.coordinator.edit {
            $0.pollingRate = .hz250; $0.buttons[.side1] = .media(.mute)
        }
        await desk.mouse.losePackets(sub: ProtocolConstants.Sub.button)
        await desk.coordinator.applyDraft()
        #expect(desk.state.problem?.title == "Your changes are not on the mouse yet")
        await desk.mouse.losePackets(sub: nil)
        // The polling rate arrived, the button did not.
        #expect(desk.state.deviceSettings?.pollingRate == .hz250)
        #expect(desk.state.library.active.settings.pollingRate == .hz1000)
        desk.coordinator.revertDraft()
        #expect(desk.state.needsApply)
        #expect(desk.state.editSummary == "The mouse holds other values")
        // Reading the mouse again must not take the rejected value for the user's choice.
        try await desk.sleepMouse()
        try await desk.wakeMouse()
        #expect(desk.state.draft.pollingRate == .hz1000)
        await desk.coordinator.applyDraft()
        #expect(!desk.state.needsApply)
        #expect(try await desk.coordinator.device.readDeviceInformation().pollingRate == .hz1000)
    }

    @Test func aResetIsNotDisturbedByAStatusReport() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.dpi.values[0] = 300 }
        await desk.coordinator.applyDraft()
        await desk.coordinator.selectProfile(2)
        let reset = Task { await desk.coordinator.factoryReset() }
        try await desk.wait { desk.state.isResetting }
        #expect(!desk.state.isReady)
        try await Task.sleep(for: .milliseconds(150))
        // The mouse starts on slot 1 again and reports itself.
        try await desk.mouse.write(Command.selectProfile(1).steps[0].packet)
        await desk.mouse.emit(FakeTransport.statusReport(battery: 70))
        await reset.value
        try await desk.settle()
        #expect(desk.state.library.activeSlot == 1)
        #expect(desk.state.library[1].settings.dpi == .factoryDefault)
        #expect(desk.state.deviceSettings?.dpi == .factoryDefault)
    }

    @Test func theStageInUseSurvivesAStatusReport() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.edit { $0.dpi.values = [800, 3200, 1600, 4000, 6400] }
        await desk.coordinator.applyDraft()
        desk.coordinator.edit { $0.dpi = $0.dpi.sorted() }
        #expect(desk.state.draft.dpi.activeValue == 3200)
        try await desk.reportStatus()
        #expect(desk.state.draft.dpi.activeValue == 3200)
        // A press of the DPI button is a new choice. The mouse still has the old order.
        await desk.mouse.pressDPIButton(movingTo: 2)
        try await desk.wait { desk.state.deviceSettings?.dpi.activeIndex == 2 }
        #expect(desk.state.draft.dpi.activeValue == 1600)
    }

    @Test func aStagePickedWhileTheMouseSleepsWaitsForApply() async throws {
        let desk = Desk()
        try await desk.start()
        try await desk.sleepMouse()
        await desk.coordinator.selectDPIStage(3)
        try await desk.wakeMouse()
        try await desk.reportStatus()
        #expect(desk.state.draft.dpi.activeIndex == 3)
        #expect(desk.state.needsApply)
    }

    @Test func aGoodReadTakesAFailedOneBack() async throws {
        let desk = Desk()
        try await desk.start()
        desk.coordinator.report(DeviceError.timeout, while: .readingMouse)
        try await desk.reportStatus()
        #expect(desk.state.problem == nil)
    }

    @Test func aBackupHoldsTheButtonsThatWereCopied() async throws {
        let desk = Desk()
        try await desk.start()
        await desk.coordinator.selectProfile(2)
        desk.coordinator.edit { $0.pollingRate = .hz250 }
        await desk.coordinator.selectProfile(1)
        desk.coordinator.edit { $0.buttons[.side1] = .media(.mute) }
        await desk.coordinator.applyDraft()
        desk.coordinator.copyButtonsToAllProfiles()
        let second = desk.coordinator.document(slots: [2]).profiles[0].settings
        #expect(second.buttons[.side1] == .media(.mute))
        #expect(second.pollingRate == .hz250)
    }

    /// The user leaves the game while its profile is on the way.
    @Test func leavingAnAppDuringTheSwitchComesBack() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        desk.coordinator.appBecameActive("com.game")
        try await desk.wait { desk.state.switchingToSlot == 3 }
        try await Task.sleep(for: .milliseconds(60))
        desk.coordinator.appBecameActive("com.other")
        try await desk.wait { desk.state.library.activeSlot == 3 }
        try await desk.finishSwitching(to: 1)
        try await desk.reportStatus()
        #expect(desk.state.library.activeSlot == 1)
        #expect(desk.state.problem == nil)
    }

    // MARK: From other programs

    @Test func aRequestedProfileWaitsForTheMouse() async throws {
        let desk = Desk()
        try await desk.start()
        try await desk.sleepMouse()
        await desk.coordinator.requestProfile(4)
        #expect(desk.state.library.activeSlot == 1)
        #expect(desk.state.problem == nil)
        await desk.coordinator.requestProfile(stepping: 1)
        #expect(desk.state.pendingSlot == 5)
        try await desk.wakeMouse()
        try await desk.wait { desk.state.library.activeSlot == 5 && desk.state.pendingSlot == nil }
        #expect(desk.overlays.count == 1)
    }

    @Test func theLastOfSeveralRequestsWins() async throws {
        let desk = Desk()
        try await desk.start()
        let first = Task { await desk.coordinator.requestProfile(stepping: 1) }
        try await desk.wait { desk.state.switchingToSlot == 2 }
        await desk.coordinator.requestProfile(stepping: 1)
        await first.value
        #expect(desk.state.library.activeSlot == 3)

        let second = Task { await desk.coordinator.requestProfile(5) }
        try await desk.wait { desk.state.switchingToSlot == 5 }
        await desk.coordinator.requestProfile(3)
        await second.value
        #expect(desk.state.library.activeSlot == 3)
        #expect(desk.state.pendingSlot == nil)
    }

    @Test func otherAppsAndPreferencesDoNotCancelARequest() async throws {
        let desk = Desk()
        try await desk.start()
        try await desk.sleepMouse()
        await desk.coordinator.requestProfile(4)
        desk.coordinator.updatePreferences { $0.showsOverlay = false }
        #expect(desk.state.pendingSlot == 4)
        addRule(desk)
        desk.coordinator.appBecameActive("com.other")
        try await desk.settle()
        #expect(desk.state.pendingSlot == 4)
        try await desk.wakeMouse()
        try await desk.finishSwitching(to: 4)
    }

    @Test func aRequestedStageShowsANote() async throws {
        let desk = Desk()
        try await desk.start()
        await desk.coordinator.requestDPIStage(3)
        #expect(desk.state.draft.dpi.activeIndex == 3)
        #expect(desk.overlays.count == 1)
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
        #expect(desk.state.pendingSlot == 3)
        try await desk.wakeMouse()
        try await desk.wait { desk.state.library.activeSlot == 3 }
        try await desk.wait { desk.state.pendingSlot == nil }
    }

    @Test func editsThatAreNotAppliedWaitForTheirProfile() async throws {
        let desk = Desk()
        try await desk.start()
        addRule(desk)
        desk.coordinator.edit { $0.dpi.values[0] = 500 }
        desk.coordinator.appBecameActive("com.game")
        try await desk.wait { desk.state.library.activeSlot == 3 && desk.state.switchingToSlot == nil }
        #expect(!desk.state.hasUnappliedEdits)
        #expect(desk.state.hasUnappliedEdits(slot: 1))
        desk.coordinator.appBecameActive("com.other")
        try await desk.wait { desk.state.library.activeSlot == 1 && desk.state.switchingToSlot == nil }
        #expect(desk.state.draft.dpi.values[0] == 500)
        await desk.coordinator.applyDraft()
        #expect(desk.state.library[1].settings.dpi.values[0] == 500)
        #expect(!desk.state.hasUnappliedEdits(slot: 1))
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
