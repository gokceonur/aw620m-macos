import AppKit
import AW620MKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    private var showSettingsSignal: DispatchSourceSignal?

    override init() {
        let isDemo = CommandLine.arguments.contains("--demo")
            || ProcessInfo.processInfo.environment["AW620M_DEMO"] == "1"
        let transport: any HIDTransport = isDemo ? FakeTransport.demo() : IOKitHIDTransport()
        state = DeviceState()
        state.isDemo = isDemo
        coordinator = DeviceCoordinator(state: state, transport: transport)
        settings = SettingsWindowController(state: state, coordinator: coordinator)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A bare `swift run` binary has no Info.plist, so LSUIElement does not apply; hide the Dock icon here.
        NSApp.setActivationPolicy(.accessory)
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
