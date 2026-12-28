import AW620MKit
import AppKit
import SwiftUI

/// Development aid: takes a picture of every tab and of the popover, and quits. The pictures come
/// from `screencapture`, because a view that draws itself into a bitmap leaves out Liquid Glass. The
/// terminal needs the Screen Recording permission for it.
@MainActor
struct DemoPictures {
    let folder: URL
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController

    func run() async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        settings.show()
        // Not the size that the window had last time.
        settingsWindow?.setContentSize(SettingsWindow.defaultSize)
        for tab in SettingsTab.allCases {
            settings.selection.tab = tab
            await take(tab.title.lowercased()) { settingsWindow }
        }
        // The real popover belongs to the menu bar item and closes by itself.
        let popover = NSWindow(
            contentViewController: NSHostingController(
                rootView: MenuBarPopover(state: coordinator.state, coordinator: coordinator, settings: settings).background(.background)))
        popover.styleMask = [.borderless]
        popover.level = .floating
        popover.setFrameOrigin(NSPoint(x: 60, y: 160))
        popover.orderFrontRegardless()
        await take("popover") { popover }
        NSApp.terminate(nil)
    }

    private var settingsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier == SettingsWindowController.identifier }
    }

    private func take(_ name: String, of window: () -> NSWindow?) async {
        // Long enough for the transitions.
        try? await Task.sleep(for: .seconds(1.5))
        guard let window = window() else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appendingPathComponent("\(name).png").path]
        try? process.run()
        process.waitUntilExit()
    }
}
