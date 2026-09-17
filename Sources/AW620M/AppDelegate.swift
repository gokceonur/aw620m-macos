import AppKit
import AW620MKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    private var showSettingsSignal: DispatchSourceSignal?
    private var debugSnapshot: DebugSnapshot?
    private let demoTransport: FakeTransport?

    override init() {
        let isDemo = CommandLine.arguments.contains("--demo")
            || ProcessInfo.processInfo.environment["AW620M_DEMO"] == "1"
        let demoTransport = isDemo ? FakeTransport.demo() : nil
        let transport: any HIDTransport = demoTransport ?? IOKitHIDTransport()
        self.demoTransport = demoTransport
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
        // Demo only: `--select-profile 3` switches the profile two seconds after launch, so the
        // profile UI can be checked from a script.
        if state.isDemo, let index = CommandLine.arguments.firstIndex(of: "--select-profile"),
           CommandLine.arguments.count > index + 1, let slot = Int(CommandLine.arguments[index + 1]) {
            Task { [coordinator] in
                try? await Task.sleep(for: .seconds(2))
                await coordinator.selectProfile(slot)
            }
        }
        // Demo only: `--press-button 10` makes the demo mouse report a press of that button ID three
        // seconds after launch, the way the real mouse does for a button whose function is "disabled".
        if let demoTransport, let index = CommandLine.arguments.firstIndex(of: "--press-button"),
           CommandLine.arguments.count > index + 1, let id = Int(CommandLine.arguments[index + 1]), (1...10).contains(id) {
            Task {
                try? await Task.sleep(for: .seconds(3))
                var press = Packet(prefix: [0xC0, 0x07, 0x0A, 0x00]).bytes
                let release = press
                press[ProtocolConstants.Offset.payload + id - 1] = ProtocolConstants.buttonPressedMarker
                await demoTransport.emit(press)
                await demoTransport.emit(release)
            }
        }
        if state.isDemo { DebugTyping.runIfRequested() }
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
