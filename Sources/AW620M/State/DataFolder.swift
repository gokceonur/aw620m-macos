import AW620MKit
import Foundation

/// The files of the app, all in one folder:
/// - `settings.json`: the five profiles
/// - `edits.json`: changes that were not applied yet, per slot
/// - `preferences.json`: choices about the app
/// - `battery.json`: the battery history
struct DataFolder {
    struct Contents {
        var library = ProfileLibrary.factoryDefault
        var edits: [Int: HeldEdits] = [:]
        var preferences = AppPreferences()
        var battery = BatteryHistory()
        /// True when the app never ran with this folder.
        var isNew = false
        var problem: Problem?
    }

    let settings: SettingsStore
    let edits: JSONFile<[Int: HeldEdits]>
    let preferences: JSONFile<AppPreferences>
    let battery: JSONFile<BatteryHistory>

    init(_ folder: URL) {
        settings = SettingsStore(fileURL: folder.appendingPathComponent("settings.json"))
        edits = JSONFile(fileURL: folder.appendingPathComponent("edits.json"))
        preferences = JSONFile(fileURL: folder.appendingPathComponent("preferences.json"))
        battery = JSONFile(fileURL: folder.appendingPathComponent("battery.json"))
    }

    static func standard() -> DataFolder {
        DataFolder(SettingsStore.standard().fileURL.deletingLastPathComponent())
    }

    /// The demo never touches the real files. `AW620M_DEMO_STORE` names another folder, for a demo
    /// with prepared profiles.
    static func demo() -> DataFolder {
        let prepared = ProcessInfo.processInfo.environment["AW620M_DEMO_STORE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let folder = DataFolder(prepared ?? FileManager.default.temporaryDirectory.appendingPathComponent("AW620M-demo"))
        if !FileManager.default.fileExists(atPath: folder.settings.fileURL.path) { try? folder.settings.save(.demo) }
        return folder
    }

    /// Reads everything. A file that cannot be read is renamed and never overwritten: the light and
    /// the keys in it exist nowhere else, because the mouse cannot report them.
    func load() -> Contents {
        var contents = Contents()
        do {
            if let library = try settings.load() { contents.library = library } else { contents.isNew = true }
        } catch {
            contents.problem = keepUnreadable("settings.json", error, setAside: { try settings.setAside() })
        }
        do {
            contents.preferences = try preferences.load() ?? AppPreferences()
        } catch {
            contents.problem = keepUnreadable("preferences.json", error, setAside: { try preferences.setAside() })
        }
        // Without these two files the app only forgets a draft or the chart.
        contents.edits = ((try? edits.load()) ?? [:]).filter { ProfileLibrary.slots.contains($0.key) }
        contents.battery = (try? battery.load()) ?? BatteryHistory()
        return contents
    }

    func save(edits held: [Int: HeldEdits]) throws {
        if held.isEmpty {
            try? FileManager.default.removeItem(at: edits.fileURL)
        } else {
            try edits.save(held)
        }
    }

    private func keepUnreadable(_ name: String, _ error: any Error, setAside: () throws -> URL?) -> Problem {
        Log.app.error("\(name, privacy: .public) is unreadable: \(String(describing: error), privacy: .public)")
        let isNewer = if case SettingsStore.StoreError.newerSchema = error { true } else { false }
        let kept = (try? setAside())??.lastPathComponent
        return Problem(
            title: isNewer ? "Your profiles come from a newer version of this app" : "\(name) could not be read",
            advice: kept.map { "The app started with default values. The old file is kept as “\($0)”." } ?? "The app started with default values.",
            staysUntilDismissed: true
        )
    }
}
