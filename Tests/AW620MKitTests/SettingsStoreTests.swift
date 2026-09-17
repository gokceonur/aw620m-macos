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
        var settings = MouseSettings.factoryDefault
        settings.dpi = DPIStages(values: [400, 800, 1600, 3200, 6400], activeIndex: 2)
        settings.pollingRate = .hz500
        settings.buttons[.side1] = .keyboard(KeyboardKey(usage: 0x68, modifiers: [.leftShift]))
        try store.save(settings)
        let loaded = try store.load()
        #expect(loaded == settings)
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(text.contains("\"schemaVersion\" : 1"))
    }

    @Test func newerSchemaFailsCleanly() throws {
        let store = temporaryStore()
        try FileManager.default.createDirectory(at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"schemaVersion\": 99}".utf8).write(to: store.fileURL)
        #expect(throws: SettingsStore.StoreError.newerSchema(found: 99, supported: MouseSettings.currentSchemaVersion)) {
            try store.load()
        }
    }
}
