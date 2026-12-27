import AppKit
import AW620MKit
import UniformTypeIdentifiers

/// The panels and questions around `.aw620m` files.
@MainActor
enum ProfileFiles {
    /// In the bundled app this is the type that `Info.plist` declares.
    private static var fileType: UTType { UTType(filenameExtension: ProfileDocument.fileExtension) ?? .json }

    static func exportActive(from coordinator: DeviceCoordinator) {
        export(slots: [coordinator.state.library.activeSlot], from: coordinator)
    }

    static func exportAll(from coordinator: DeviceCoordinator) {
        export(slots: Array(ProfileLibrary.slots), from: coordinator)
    }

    static func export(slots: [Int], from coordinator: DeviceCoordinator) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [fileType]
        let name = slots.count == 1 ? coordinator.state.library[slots[0]].displayName : "AW620M profiles"
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-")
        run(panel) { url in
            do {
                try coordinator.document(slots: slots).data().write(to: url, options: .atomic)
            } catch {
                show(title: "The file could not be saved", text: error.localizedDescription)
            }
        }
    }

    static func chooseAndImport(into coordinator: DeviceCoordinator) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [fileType]
        panel.prompt = "Import"
        run(panel) { open($0, into: coordinator) }
    }

    /// Loads a file that the user picked, dropped or double-clicked.
    static func open(_ url: URL, into coordinator: DeviceCoordinator) {
        let document: ProfileDocument
        do {
            document = try ProfileDocument(data: Data(contentsOf: url))
        } catch ProfileDocument.ReadError.newerVersion {
            return show(title: "This file comes from a newer version of the app", text: "Update the app, then import it again.")
        } catch ProfileDocument.ReadError.notAProfile {
            return show(title: "“\(url.lastPathComponent)” is not an AW620M profile", text: "Nothing was changed.")
        } catch {
            return show(title: "The file could not be opened", text: error.localizedDescription)
        }
        guard document.profiles.count > 1 else { return coordinator.load(document) }
        let alert = NSAlert()
        alert.messageText = "Replace your profiles with the \(document.profiles.count) from this file?"
        alert.informativeText = "Names, DPI, lighting and buttons are replaced. The mouse receives them when you apply, or when you switch to a profile."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        ask(alert) { if $0 == .alertFirstButtonReturn { coordinator.load(document) } }
    }

    // MARK: Presenting

    private static var window: NSWindow? {
        NSApp.windows.first { $0.identifier == SettingsWindowController.identifier && $0.isVisible }
    }

    private static func run(_ panel: NSSavePanel, then use: @escaping @MainActor (URL) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { use(url) }
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    private static func ask(_ alert: NSAlert, then answer: @escaping @MainActor (NSApplication.ModalResponse) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        if let window, window.attachedSheet == nil {
            alert.beginSheetModal(for: window) { answer($0) }
        } else {
            answer(alert.runModal())
        }
    }

    private static func show(title: String, text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        ask(alert) { _ in }
    }
}
