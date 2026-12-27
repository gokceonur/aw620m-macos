import AppKit
import AW620MKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = DeviceState()
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    private let overlay = OverlayController()
    private let appWatcher = AppWatcher()
    private let shortcuts: GlobalShortcuts
    private let demo = DemoScript()

    override init() {
        state.isDemo = demo != nil
        let files = demo == nil ? DataFolder.standard() : DataFolder.demo()
        let coordinator = DeviceCoordinator(state: state, transport: demo?.transport ?? IOKitHIDTransport(), files: files)
        self.coordinator = coordinator
        settings = SettingsWindowController(state: state, coordinator: coordinator)
        shortcuts = GlobalShortcuts { slot in Task { await coordinator.requestProfile(slot) } }
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A bare `swift run` binary has no Info.plist, so LSUIElement does not apply; hide the Dock icon here.
        NSApp.setActivationPolicy(.accessory)
        let options = LaunchOptions()
        // Development aid for `scripts/make-icon.sh`: writes the app icon and quits.
        if let path = options.value(after: "--render-icon") {
            AppIcon.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
        coordinator.showOverlay = { [overlay] in overlay.show($0) }
        coordinator.preferencesChanged = { [weak self] in self?.updateShortcuts($0) }
        updateShortcuts(state.preferences)
        appWatcher.start(
            appActivated: { [coordinator] in coordinator.appBecameActive($0) },
            macWokeUp: { [coordinator] in Task { await coordinator.refreshStatus() } }
        )
        demo?.run(coordinator: coordinator, settings: settings)
        Task { await coordinator.start() }
        // The first time, a new symbol in a full menu bar is easy to miss.
        if options.contains("--show-settings") || (state.isFirstLaunch && !state.isDemo) || state.problem != nil {
            settings.show()
        }
    }

    private func updateShortcuts(_ preferences: AppPreferences) {
        let taken = shortcuts.setEnabled(preferences.usesGlobalShortcuts)
        state.shortcutProblem = taken.isEmpty ? nil : "Another app already uses \(taken.map { "⌃⌥\($0)" }.formatted(.list(type: .and)))."
    }

    /// The menu bar symbol can hide behind the notch. Opening the app a second time then still leads
    /// to the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.show()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL {
                settings.show()
                ProfileFiles.open(url, into: coordinator)
            } else if let command = RemoteCommand(url: url) {
                carryOut(command)
            }
        }
    }

    private func carryOut(_ command: RemoteCommand) {
        switch command {
        case .selectProfile(let slot): Task { await coordinator.requestProfile(slot) }
        case .stepProfile(let offset): Task { await coordinator.requestProfile(stepping: offset) }
        case .selectStage(let index): Task { await coordinator.requestDPIStage(index) }
        case .openSettings(let tab): settings.show(tab: tab)
        }
    }

    /// Closing the dongle takes a moment. AppKit waits for the reply without blocking the main
    /// thread, which the coordinator needs to finish.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await coordinator.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task {
            // A dongle that hangs must not keep the app alive.
            try? await Task.sleep(for: .seconds(1))
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
