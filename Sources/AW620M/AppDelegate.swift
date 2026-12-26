import AppKit
import AW620MKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    private var showSettingsSignal: DispatchSourceSignal?
    private let overlay = OverlayController()
    private let appWatcher = AppWatcher()
    private var debugSnapshot: DebugSnapshot?
    private let demo: DemoScript?

    override init() {
        demo = DemoScript()
        let transport: any HIDTransport = demo?.transport ?? IOKitHIDTransport()
        state = DeviceState()
        state.isDemo = demo != nil
        coordinator = DeviceCoordinator(state: state, transport: transport)
        settings = SettingsWindowController(state: state, coordinator: coordinator)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A bare `swift run` binary has no Info.plist, so LSUIElement does not apply; hide the Dock icon here.
        NSApp.setActivationPolicy(.accessory)
        // Development aid for `scripts/make-icon.sh`: writes the app icon and quits.
        if let index = CommandLine.arguments.firstIndex(of: "--render-icon"), CommandLine.arguments.count > index + 1 {
            AppIcon.write(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            exit(0)
        }
        coordinator.showOverlay = { [overlay] in overlay.show($0) }
        appWatcher.start { [coordinator] in coordinator.appBecameActive($0) }
        Task { await coordinator.start() }
        if CommandLine.arguments.contains("--show-settings") {
            settings.show()
        }
        // `kill -USR1 <pid>` opens the settings window; handy for scripts and for testing focus.
        signal(SIGUSR1, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.settings.show() }
        }
        source.resume()
        showSettingsSignal = source
        demo?.run(coordinator: coordinator)
        debugSnapshot = DebugSnapshot { [state, coordinator, settings] in
            AnyView(MenuBarPopover(state: state, coordinator: coordinator, settings: settings))
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        let coordinator = self.coordinator
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            await coordinator.stop()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 1)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
