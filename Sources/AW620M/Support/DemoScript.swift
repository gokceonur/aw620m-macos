import AW620MKit
import Foundation

/// Command-line options that make the demo do something on its own, so that a script can check the
/// UI without a mouse and without a person. All of them need `--demo`:
///
/// - `--battery 18` starts the mouse at that level
/// - `--select-profile 3` switches to that profile after two seconds
/// - `--press-button 10` reports a press of that button ID after three seconds, the way the real
///   mouse does for a button whose function is "disabled"
/// - `--press-dpi 4` moves the mouse to that stage after three seconds and reports it
/// - `--sleep` lets the mouse fall asleep after three seconds
/// - `--type-dpi 1850` types into the first DPI field, see `DebugTyping`
@MainActor
struct DemoScript {
    let transport: FakeTransport

    init?(arguments: [String] = CommandLine.arguments) {
        guard arguments.contains("--demo") || ProcessInfo.processInfo.environment["AW620M_DEMO"] == "1" else { return nil }
        transport = FakeTransport.demo(startBattery: Self.number(after: "--battery", in: arguments) ?? 76)
    }

    func run(coordinator: DeviceCoordinator) {
        let arguments = CommandLine.arguments
        if let slot = Self.number(after: "--select-profile", in: arguments) {
            after(.seconds(2)) { await coordinator.selectProfile(slot) }
        }
        if let id = Self.number(after: "--press-button", in: arguments), (1...10).contains(id) {
            after(.seconds(3)) { [transport] in
                var press = Packet(prefix: [0xC0, 0x07, 0x0A, 0x00]).bytes
                let release = press
                press[ProtocolConstants.Offset.payload + id - 1] = ProtocolConstants.buttonPressedMarker
                await transport.emit(press)
                await transport.emit(release)
            }
        }
        if let stage = Self.number(after: "--press-dpi", in: arguments), (1...DPIStages.count).contains(stage) {
            after(.seconds(3)) { [transport] in await transport.pressDPIButton(movingTo: UInt8(stage - 1)) }
        }
        if arguments.contains("--sleep") {
            after(.seconds(3)) { [transport] in await transport.fallAsleep() }
        }
        DebugTyping.runIfRequested()
    }

    private func after(_ delay: Duration, _ action: @escaping @MainActor () async -> Void) {
        Task {
            try? await Task.sleep(for: delay)
            await action()
        }
    }

    private static func number(after option: String, in arguments: [String]) -> Int? {
        guard let index = arguments.firstIndex(of: option), arguments.count > index + 1 else { return nil }
        return Int(arguments[index + 1])
    }
}
