import AW620MKit
import Foundation

/// `--demo` (or `AW620M_DEMO=1`) runs the app with a mouse that exists only in memory. More options
/// make the demo do something on its own, so that a script can look at a state of the UI without a
/// mouse and without a person:
///
/// - `--show-settings` opens the window, `--tab buttons` picks its tab
/// - `--no-activate` opens it without taking the keyboard away from the app in front
/// - `--battery 18` starts the mouse at that level
/// - `--no-dongle` starts without a mouse; `--fail permission`, `--fail busy` and `--fail error`
///   start with a dongle that cannot be opened
/// - `--select-profile 3` switches to that profile after two seconds
/// - `--press-button 10` reports a press of that button ID after three seconds, the way the real
///   mouse does for a button whose function is "disabled"
/// - `--press-dpi 4` moves the mouse to that stage after three seconds and reports it
/// - `--sleep` lets the mouse fall asleep after three seconds
/// - `--pictures <folder>` takes the pictures of the README and quits (`DemoPictures`)
@MainActor
struct DemoScript {
    let transport: FakeTransport
    let batteryLevel: Int
    private let options: LaunchOptions
    private let failure: TransportError?

    init?(options: LaunchOptions = LaunchOptions()) {
        guard options.contains("--demo") || ProcessInfo.processInfo.environment["AW620M_DEMO"] == "1" else { return nil }
        self.options = options
        failure =
            switch options.value(after: "--fail") {
            case "permission": .permissionDenied
            case "busy": .exclusiveAccess
            case .some: .openFailed(-1)
            case nil: nil
            }
        batteryLevel = min(max(options.number(after: "--battery") ?? 76, 1), 100)
        transport = FakeTransport.demo(
            startBattery: batteryLevel,
            isAttached: failure == nil && !options.contains("--no-dongle"))
    }

    func run(coordinator: DeviceCoordinator, settings: SettingsWindowController) {
        settings.staysInBackground = options.contains("--no-activate")
        if let tab = options.value(after: "--tab").flatMap(SettingsTab.init) { settings.selection.tab = tab }
        if let failure { after(.milliseconds(300)) { [transport] in await transport.failOpen(failure) } }
        if let slot = options.number(after: "--select-profile") {
            after(.seconds(2)) { await coordinator.selectProfile(slot) }
        }
        if let id = options.number(after: "--press-button"), (1...10).contains(id) {
            after(.seconds(3)) { [transport] in
                var press = Packet(prefix: [0xC0, 0x07, 0x0A, 0x00]).bytes
                let release = press
                press[ProtocolConstants.Offset.payload + id - 1] = ProtocolConstants.buttonPressedMarker
                await transport.emit(press)
                await transport.emit(release)
            }
        }
        if let stage = options.number(after: "--press-dpi"), (1...DPIStages.count).contains(stage) {
            after(.seconds(3)) { [transport] in await transport.pressDPIButton(movingTo: UInt8(stage - 1)) }
        }
        if options.contains("--sleep") {
            after(.seconds(3)) { [transport] in await transport.fallAsleep() }
        }
        if let folder = options.value(after: "--pictures") {
            settings.staysInBackground = true
            let pictures = DemoPictures(folder: URL(fileURLWithPath: folder, isDirectory: true), coordinator: coordinator, settings: settings)
            after(.seconds(2)) { await pictures.run() }
        }
    }

    private func after(_ delay: Duration, _ action: @escaping @MainActor () async -> Void) {
        Task {
            try? await Task.sleep(for: delay)
            await action()
        }
    }
}

/// The arguments of the process: flags, and values that follow their flag.
struct LaunchOptions {
    var arguments = CommandLine.arguments

    func contains(_ option: String) -> Bool { arguments.contains(option) }

    func value(after option: String) -> String? {
        guard let index = arguments.firstIndex(of: option), arguments.count > index + 1 else { return nil }
        return arguments[index + 1]
    }

    func number(after option: String) -> Int? { value(after: option).flatMap(Int.init) }
}
