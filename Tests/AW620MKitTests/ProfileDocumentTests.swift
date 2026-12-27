import Foundation
import Testing

@testable import AW620MKit

@Suite struct ProfileDocumentTests {
    private func profile() -> MouseProfile {
        var profile = MouseProfile.factoryDefault(slot: 3)
        profile.name = "Game"
        profile.settings.buttons[.side1] = .keyboard(KeyboardKey(usage: 0x68, modifiers: .leftCommand))
        profile.settings.lighting[.logo] = LightingSetting(effect: .morphing, colors: [.red, .white], brightness: 40, tempo: .low)
        return profile
    }

    @Test func roundTrip() throws {
        let read = try ProfileDocument(data: ProfileDocument([profile()]).data())
        #expect(read.profiles.count == 1)
        #expect(read.profiles[0].name == "Game")
        #expect(read.profiles[0].slot == 3)
        #expect(read.profiles[0].settings == profile().settings)
    }

    @Test(arguments: [
        "", "{}", "[1, 2]", "{\"format\": \"other\", \"version\": 1, \"profiles\": []}",
        "{\"format\": \"aw620m-profiles\", \"version\": 1, \"profiles\": []}",
    ])
    func otherFilesAreRefused(text: String) {
        #expect(throws: ProfileDocument.ReadError.notAProfile) { try ProfileDocument(data: Data(text.utf8)) }
    }

    @Test func aNewerVersionSaysSo() {
        #expect(throws: ProfileDocument.ReadError.newerVersion) {
            try ProfileDocument(data: Data("{\"format\": \"aw620m-profiles\", \"version\": 7}".utf8))
        }
    }

    /// A file is untrusted input: numbers that the mouse cannot take must not get through.
    @Test func valuesOutOfRangeAreCorrected() throws {
        var text = try #require(String(data: ProfileDocument([profile()]).data(), encoding: .utf8))
        text = text.replacingOccurrences(of: "\"brightness\" : 40", with: "\"brightness\" : 4000")
        text = try text.replacing(Regex("\"values\" : \\[[^\\]]*\\]"), with: "\"values\" : [5, 999999]")
        text = text.replacingOccurrences(of: "\"activeIndex\" : 1", with: "\"activeIndex\" : 12")
        let settings = try ProfileDocument(data: Data(text.utf8)).profiles[0].settings
        #expect(settings.lighting[.logo]?.brightness == 100)
        #expect(settings.dpi.values == [100, 26000, 1600, 3200, 6400])
        #expect(settings.dpi.activeIndex == 4)
    }

    @Test func aFileCannotTakeTheLeftButtonAway() throws {
        var hostile = profile()
        hostile.settings.buttons[.left] = .disabled
        let settings = try ProfileDocument(data: ProfileDocument([hostile]).data()).profiles[0].settings
        #expect(settings.buttons[.left] == nil)
        #expect(settings.buttons[.side1] == profile().settings.buttons[.side1])
    }

    @Test(arguments: [Int.max, Int.min]) func hugeNumbersDoNotOverflow(dpi: Int) {
        #expect(DPIStages.range.contains(DPIStages.normalize(dpi)))
    }

    @Test func aSlotThatDoesNotExistIsRefused() throws {
        let text = try #require(String(data: ProfileDocument([profile()]).data(), encoding: .utf8))
            .replacingOccurrences(of: "\"slot\" : 3", with: "\"slot\" : 9")
        #expect(throws: ProfileDocument.ReadError.notAProfile) { try ProfileDocument(data: Data(text.utf8)) }
    }
}

@Suite struct JSONFileTests {
    private let file = JSONFile<AppPreferences>(
        fileURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("aw620m-tests-\(UUID().uuidString)/preferences.json"))

    @Test func anUnreadableFileIsKeptUnderAnotherName() throws {
        try file.save(AppPreferences())
        try Data("not json".utf8).write(to: file.fileURL)
        #expect(throws: (any Error).self) { try file.load() }
        let kept = try #require(try file.setAside())
        #expect(kept.lastPathComponent.hasPrefix("preferences (unreadable 20"))
        #expect(try String(contentsOf: kept, encoding: .utf8) == "not json")
        #expect(try file.load() == nil)
    }

    @Test func nothingToSetAside() throws {
        #expect(try file.setAside() == nil)
    }
}

@Suite struct ModelTests {
    @Test func sortingStagesKeepsTheSpeedInUse() {
        let stages = DPIStages(values: [3200, 800, 6400, 800, 1600], activeIndex: 0)
        #expect(!stages.isAscending)
        let sorted = stages.sorted()
        #expect(sorted.values == [800, 800, 1600, 3200, 6400])
        #expect(sorted.activeValue == 3200)
        #expect(sorted.isAscending)
    }

    @Test func savedLooksGetAFreeName() {
        let look = LightingLook(name: "Look 1", lighting: [:])
        #expect(LightingLook.freeName(among: []) == "Look 1")
        #expect(LightingLook.freeName(among: [look]) == "Look 2")
        #expect(LightingLook.freeName(among: [LightingLook(name: "Look 2", lighting: [:])]) == "Look 1")
    }

    @Test func readyLooksCoverEveryZone() {
        for look in LightingLook.ready { #expect(Set(look.lighting.keys) == Set(LightingZone.allCases)) }
        #expect(Set(LightingLook.ready.map(\.id)).count == LightingLook.ready.count)
    }
}
