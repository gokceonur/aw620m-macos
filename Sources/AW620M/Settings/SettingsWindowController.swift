import AppKit
import SwiftUI

/// Opens the settings window with AppKit.
///
/// `SettingsLink` and `openSettings` do not open anything reliably from a `MenuBarExtra` in an app
/// without a Dock icon (`LSUIElement`), so the window is created and ordered front by hand.
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let state: DeviceState
    private let coordinator: DeviceCoordinator

    init(state: DeviceState, coordinator: DeviceCoordinator) {
        self.state = state
        self.coordinator = coordinator
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsWindow(state: state, coordinator: coordinator))
            let window = NSWindow(contentViewController: hosting)
            window.title = "AW620M Settings"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 580, height: 620))
            window.center()
            self.window = window
        }
        // An accessory app is not active when its menu bar item is clicked; activate first so the
        // window comes to the front and takes keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
