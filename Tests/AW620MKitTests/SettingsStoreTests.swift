import Foundation
import Testing
@testable import AW620MKit

@Suite struct SettingsStoreTests {
    private func temporaryStore() -> SettingsStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("aw620m-tests-\(UUID().uuidString)")
        return SettingsStore(fileURL: dir.appendingPathComponent("settings.json"))
    }

    @Test func missingFileLoadsNil() throws {
        #expect(try temporaryStore().load() == nil)
    }

    @Test func roundTrip() throws {
        let store = temporaryStore()
        var library = ProfileLibrary.factoryDefault
        library.activeSlot = 3
        library[3].name = "Game"
        library[3].isSynced = true
        library[3].settings.dpi = DPIStages(values: [400, 800, 1600, 3200, 6400], activeIndex: 2)
        library[3].settings.pollingRate = .hz500
        library[3].settings.buttons[.side1] = .keyboard(KeyboardKey(usage: 0x68, modifiers: [.leftShift]))
        try store.save(library)
        let loaded = try store.load()
        #expect(loaded == library)
        #expect(loaded?.active.displayName == "Game")
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(text.contains("\"schemaVersion\" : 2"))
    }

    /// Schema 1 stored one `MouseSettings`. It must come back as the profile of its slot.
    @Test func migratesSchemaOneFile() throws {
        let store = temporaryStore()
        var settings = MouseSettings.factoryDefault
        settings.profileIndex = 2
        settings.dpi = DPIStages(values: [400, 800, 1600, 3200, 6400], activeIndex: 1)
        settings.lighting = [.logo: LightingSetting(effect: .color, colors: [.red])]
        let encoder = JSONEncoder()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(settings).write(to: store.fileURL)
        let library = try #require(try store.load())
        #expect(library.activeSlot == 2)
        #expect(library[2].isSynced)
        #expect(library[2].isLightingOnMouse)
        #expect(library[2].settings.dpi == settings.dpi)
        #expect(library[2].settings.lighting[.logo]?.colors == [.red])
        // Zones the old file did not hold are filled with the slot's default look.
        #expect(library[2].settings.lighting[.side] == MouseProfile.factoryDefault(slot: 2).settings.lighting[.side])
        #expect(library.profiles.map(\.slot) == [1, 2, 3, 4, 5])
        #expect(!library[1].isSynced)
    }

    /// A mouse that never received `40 03` reports profile 0; the app files it under slot 1.
    @Test func migratesProfileZeroToSlotOne() {
        var settings = MouseSettings.factoryDefault
        settings.profileIndex = 0
        let library = ProfileLibrary(migrating: settings)
        #expect(library.activeSlot == 1)
        #expect(library[1].settings.profileIndex == 1)
    }

    @Test func newerSchemaFailsCleanly() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"schemaVersion\": 99}".utf8).write(to: store.fileURL)
        #expect(throws: SettingsStore.StoreError.newerSchema(found: 99, supported: ProfileLibrary.currentSchemaVersion)) {
            try store.load()
        }
    }
}
