import AppKit
import AW620MKit
import Foundation

/// Bridges `MouseDevice` events into `DeviceState` and turns UI intents into device calls.
@MainActor
final class DeviceCoordinator {
    let state: DeviceState
    private let device: MouseDevice
    private var eventTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?

    init(state: DeviceState, transport: any HIDTransport, policy: RetryPolicy = .default) {
        self.state = state
        self.device = MouseDevice(transport: transport, policy: policy)
    }

    // MARK: Lifecycle

    func start() async {
        if !state.isDemo {
            state.permission = InputMonitoringPermission.check()
            if state.permission == .denied {
                state.connection = .permissionDenied
                startPermissionPolling()
                return
            }
        }
        await startDevice()
    }

    private func startDevice() async {
        eventTask?.cancel()
        let events = await device.events()
        eventTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                self.handle(event)
            }
        }
        do {
            try await device.start()
        } catch {
            state.connection = .error(String(describing: error))
        }
    }

    func stop() async {
        permissionPollTask?.cancel()
        permissionPollTask = nil
        await device.stop()
        eventTask?.cancel()
        eventTask = nil
    }

    /// Closes and reopens the interface; used after a permission grant or an exclusive-access error.
    func reconnect() async {
        await device.stop()
        eventTask?.cancel()
        state.connection = .noDongle
        state.batteryPercent = nil
        state.deviceInfo = nil
        await start()
    }

    func refreshStatus() async {
        do {
            try await device.requestStatus()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    // MARK: Permissions

    func requestAccess() {
        InputMonitoringPermission.request()
        state.permission = InputMonitoringPermission.check()
        if state.permission == .granted {
            Task { await reconnect() }
        }
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(InputMonitoringPermission.settingsURL)
    }

    /// Some grants only take effect in a new process.
    func relaunch() {
        let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        let bundle = Bundle.main.bundleURL
        let process = Process()
        if bundle.pathExtension == "app" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-n", bundle.path]
        } else {
            process.executableURL = executable
            process.arguments = Array(CommandLine.arguments.dropFirst())
        }
        try? process.run()
        NSApp.terminate(nil)
    }

    private func startPermissionPolling() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                let status = InputMonitoringPermission.check()
                self.state.permission = status
                if status == .granted {
                    self.permissionPollTask = nil
                    await self.reconnect()
                    return
                }
            }
        }
    }

    // MARK: Events

    private func handle(_ event: MouseDevice.Event) {
        switch event {
        case .attached(let info):
            state.deviceInfo = info
            state.connection = .waitingForStatus
            state.lastError = nil
        case .detached:
            state.deviceInfo = nil
            state.batteryPercent = nil
            state.isCharging = false
            if state.connection != .permissionDenied, state.connection != .busyElsewhere {
                state.connection = .noDongle
            }
        case .status(let status):
            state.batteryPercent = status.batteryPercent
            state.isCharging = status.isCharging
            state.lastStatusDate = Date()
            state.connection = status.isMouseLinked ? .linked : .dongleOnlyMouseOff
        case .report:
            break
        case .openFailed(let error):
            switch error {
            case .permissionDenied:
                state.permission = .denied
                state.connection = .permissionDenied
                startPermissionPolling()
            case .exclusiveAccess:
                state.connection = .busyElsewhere
            default:
                state.connection = .error(error.description)
            }
        }
    }
}
