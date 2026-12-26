import AppKit
import AW620MKit
import SwiftUI

/// Opens the settings window with AppKit.
///
/// `SettingsLink` and `openSettings` do not open anything reliably from a `MenuBarExtra` in an app
/// without a Dock icon (`LSUIElement`), so the window is created and ordered front by hand.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let selection = EditorSelection()
    private var mouseMonitor: Any?
    private let state: DeviceState
    private let coordinator: DeviceCoordinator

    init(state: DeviceState, coordinator: DeviceCoordinator) {
        self.state = state
        self.coordinator = coordinator
        super.init()
    }

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsWindow(state: state, coordinator: coordinator, selection: selection))
            let window = NSWindow(contentViewController: hosting)
            window.title = "AW620M Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 1000, height: 720))
            window.contentMinSize = SettingsWindow.minimumSize
            window.center()
            window.setFrameAutosaveName("AW620MSettings")
            self.window = window
        }
        watchMouseButtons()
        // Closing set this to false; the next occlusion event corrects it if the window is covered.
        selection.isWindowVisible = true
        // Scripts that take pictures of the demo must not take the keyboard away from the user. The
        // window floats, because a covered window stops its animation.
        if CommandLine.arguments.contains("--no-activate") {
            window?.level = .floating
            if CommandLine.arguments.contains("--minimum-size") { window?.setContentSize(SettingsWindow.minimumSize) }
            window?.orderFrontRegardless()
            return
        }
        // An accessory app is not active when its menu bar item is clicked; activate first so the
        // window comes to the front and takes keyboard focus.
        // Called again while the window hides behind other apps, this brings it back to the front.
        NSApp.activate(ignoringOtherApps: true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        // macOS may refuse the activation (cooperative activation). Lifting the window to the
        // floating level for a moment puts it above every other app's windows anyway; dropping
        // back to the normal level leaves it in front there.
        window?.level = .floating
        window?.orderFrontRegardless()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            self?.window?.level = .normal
            self?.window?.orderFrontRegardless()
        }
    }

    /// In the Buttons tab, a press of the wheel or of a side button selects that button. A local
    /// monitor sees only events of this app's own windows and needs no permission.
    private func watchMouseButtons() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp]) { [weak self] event in
            guard let self, event.window == self.window, self.selection.tab == .buttons,
                  let button = ButtonID(eventButtonNumber: event.buttonNumber) else { return event }
            if event.type == .otherMouseDown {
                self.selection.button = button
                self.state.pressedButton = button
            } else {
                self.state.pressedButton = nil
            }
            return event
        }
    }

    // MARK: NSWindowDelegate

    func windowDidChangeOcclusionState(_ notification: Notification) {
        selection.isWindowVisible = window?.occlusionState.contains(.visible) ?? false
    }

    func windowWillClose(_ notification: Notification) {
        selection.isWindowVisible = false
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
    }
}
