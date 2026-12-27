import AW620MKit
import Foundation
import Testing

@testable import AW620M

@Suite struct RemoteCommandTests {
    @Test(arguments: [
        ("aw620m://profile/2", RemoteCommand.selectProfile(2)),
        ("AW620M://Profile/Next", .stepProfile(1)),
        ("aw620m://profile/previous", .stepProfile(-1)),
        ("aw620m://dpi/1", .selectStage(0)),
        ("aw620m://dpi/5/", .selectStage(4)),
        ("aw620m://settings", .openSettings(nil)),
        ("aw620m://settings/lighting", .openSettings(.lighting)),
        ("aw620m://settings/mouse", .openSettings(.device)),
    ])
    func understood(text: String, command: RemoteCommand) throws {
        #expect(RemoteCommand(url: try #require(URL(string: text))) == command)
    }

    @Test(arguments: [
        "aw620m://", "aw620m://profile", "aw620m://profile/0", "aw620m://profile/6", "aw620m://dpi/x", "aw620m://dpi/9",
        "aw620m://reset", "aw620m://settings/other", "aw620m://profile/1/2", "https://profile/1", "file:///profile/1",
    ])
    func refused(text: String) throws {
        #expect(RemoteCommand(url: try #require(URL(string: text))) == nil)
    }
}

@MainActor
@Suite struct PresentationTests {
    @Test func menuBarText() {
        func text(_ item: AppPreferences.MenuBarItem, _ percent: Int?, charging: Bool = false) -> String? {
            MenuBarLabel.text(for: item, percent: percent, charging: charging, dpi: 1600)
        }
        #expect(text(.battery, 76) == "76%")
        #expect(text(.battery, nil) == "…")
        #expect(text(.batteryAndDPI, 76) == "76% · 1600")
        #expect(text(.symbol, 76) == nil)
        #expect(text(.symbol, 20) == "20%")
        #expect(text(.symbol, 20, charging: true) == nil)
        #expect(text(.symbol, nil) == nil)
    }

    @Test func problemsUseWordsForPeople() {
        let errors: [any Error] = [
            DeviceError.mouseAsleep, DeviceError.notAttached, DeviceError.timeout, DeviceError.badReply([1, 2]),
            DeviceError.transport(.permissionDenied), DeviceError.transport(.exclusiveAccess), DeviceError.transport(.writeFailed(-5)),
            DeviceError.deviceRejected(command: .saveSettings, code: 4),
        ]
        for error in errors {
            let problem = Problem(error, while: .applying)
            #expect(problem.title == "Your changes are not on the mouse yet")
            #expect(!problem.advice.contains("kIO") && !problem.advice.contains("0x") && !problem.advice.contains("saveSettings"))
            #expect(problem.advice.hasSuffix("."))
        }
    }

    @Test func editSummaryNamesTheChanges() {
        let state = DeviceState()
        state.draft = state.library.active.settings
        state.draft.dpi.values[0] = 300
        #expect(state.editSummary == "DPI changed")
        state.draft.buttons[.side1] = .disabled
        state.draft.buttons[.side2] = .disabled
        state.draft.lighting[.logo] = .off
        #expect(state.editSummary == "DPI, lighting, and 2 buttons changed")
        state.draft = state.library.active.settings
        state.draft.dpi.activeIndex = 4
        #expect(state.editSummary == "DPI stage changed")
    }

    @Test func aForeignMacroIsNotShownAsTheFactoryFunction() {
        let state = DeviceState()
        state.draft = state.library.active.settings
        #expect(state.actionTitle(of: .side1) == "Back")
        // The mouse was read, and it reports a macro slot that the app did not fill.
        state.deviceSettings = MouseSettings(buttons: [.side2: .factoryDefault])
        #expect(state.actionTitle(of: .side1) == "Unknown macro")
        #expect(state.actionTitle(of: .side2) == "Forward")
    }

    @Test func everyPresetIsUnique() {
        let presets = KeyPreset.groups.flatMap(\.presets)
        #expect(Set(presets.map(\.key)).count == presets.count)
        #expect(Set(presets.map(\.name)).count == presets.count)
    }

    @Test func theFaderReachesBothEndsAndCommonValues() {
        #expect(DPIScale.dpi(forPosition: 0) == 100)
        #expect(DPIScale.dpi(forPosition: 1) == 26000)
        for dpi in [800, 1600, 3200, 6400, 16000] {
            #expect(DPIScale.dpi(forPosition: DPIScale.position(forDPI: dpi)) == dpi)
        }
    }

    @Test func demoProfilesAreComplete() {
        #expect(ProfileLibrary.demo.profiles.count == 5)
        #expect(ProfileLibrary.demo.normalized() == ProfileLibrary.demo)
    }
}
