import AW620MKit
import AppKit
import SwiftUI

/// Opens the settings window with AppKit.
///
/// `SettingsLink` and `openSettings` do not open anything reliably from a `MenuBarExtra` in an app
/// without a Dock icon (`LSUIElement`), so the window is created and ordered front by hand.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let identifier = NSUserInterfaceItemIdentifier("settings")

    let selection = EditorSelection()
    private var window: QuietWindow?
    private var mouseMonitor: Any?
    private let state: DeviceState
    private let coordinator: DeviceCoordinator
    /// Set by scripts that take pictures of the demo: the window then does not take the keyboard away
    /// from the user. It floats, because a covered window stops its animation.
    var staysInBackground = false

    init(state: DeviceState, coordinator: DeviceCoordinator) {
        self.state = state
        self.coordinator = coordinator
        super.init()
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { selection.tab = tab }
        let window = window ?? makeWindow()
        self.window = window
        watchMouseButtons()
        if staysInBackground {
            window.level = .floating
            window.orderFrontRegardless()
            window.clearFirstFocus()
            return
        }
        // With a Dock icon the window can be found with ⌘Tab and has a menu bar. The icon goes away
        // again when the window closes.
        NSApp.setActivationPolicy(.regular)
        // An accessory app is not active when its menu bar item is clicked; activate first so the
        // window comes to the front and takes keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.clearFirstFocus()
        // macOS may refuse the activation (cooperative activation). Lifting the window to the
        // floating level for a moment puts it above every other app's windows anyway; dropping
        // back to the normal level leaves it in front there.
        window.level = .floating
        window.orderFrontRegardless()
        Task { @MainActor [weak window] in
            try? await Task.sleep(for: .milliseconds(400))
            // Not `orderFront`: the user may have closed the window by now.
            window?.level = .normal
        }
    }

    private func makeWindow() -> QuietWindow {
        let hosting = NSHostingController(rootView: SettingsWindow(state: state, coordinator: coordinator, selection: selection))
        // Without this the hosting controller shrinks the window to its smallest size.
        hosting.sizingOptions = []
        let window = QuietWindow(contentViewController: hosting)
        window.identifier = Self.identifier
        window.title = "AW620M Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = SettingsWindow.minimumSize
        window.setContentSize(SettingsWindow.defaultSize)
        window.center()
        // A new name: the frame that earlier versions saved is always the smallest size.
        window.setFrameAutosaveName("AW620MSettings2")
        return window
    }

    /// In the Buttons tab, a press of the wheel or of a side button selects that button. A local
    /// monitor sees only events of this app's own windows and needs no permission.
    private func watchMouseButtons() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp]) { [weak self] event in
            guard let self, event.window == self.window, self.selection.tab == .buttons,
                let button = ButtonID(eventButtonNumber: event.buttonNumber)
            else { return event }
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

    func windowWillClose(_ notification: Notification) {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        NSApp.setActivationPolicy(.accessory)
    }
}

/// A window that opens without the focus in a text field. AppKit and SwiftUI give it to the first one
/// they find when the window comes on screen and when it becomes key for the first time; the next key
/// press would then change a DPI stage or a color.
private final class QuietWindow: NSWindow {
    private var wasOnScreen = false
    private var wasKey = false

    /// Call after ordering the window front. Later calls do nothing: by then the focus is where the
    /// user put it.
    func clearFirstFocus() {
        guard !wasOnScreen else { return }
        wasOnScreen = true
        clearFocus()
    }

    override func becomeKey() {
        super.becomeKey()
        guard !wasKey else { return }
        wasKey = true
        clearFocus()
    }

    private func clearFocus() {
        makeFirstResponder(nil)
        // SwiftUI sets the focus once more after its first layout.
        Task { @MainActor [weak self] in self?.makeFirstResponder(nil) }
    }
}
