import AppKit
import AW620MKit
import Foundation
import ServiceManagement

/// Bridges `MouseDevice` events into `DeviceState` and turns UI intents into device calls.
///
/// Sync policy (`docs/architecture.md`): actions that only change RAM-like state on the mouse
/// (active DPI stage, profile selection, lighting preview) are written immediately; everything
/// that lands in onboard memory (DPI values, polling rate, button map, saved lighting) waits for
/// an explicit Apply, which writes the diff and saves once per area.
@MainActor
final class DeviceCoordinator {
    let state: DeviceState
    private let device: MouseDevice
    private let store: SettingsStore
    private var eventTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    private var lightingPreviewTask: Task<Void, Never>?

    init(state: DeviceState, transport: any HIDTransport, policy: RetryPolicy = .default, store: SettingsStore? = nil) {
        self.state = state
        self.device = MouseDevice(transport: transport, policy: policy)
        if let store {
            self.store = store
        } else if state.isDemo {
            self.store = SettingsStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("AW620M-demo/settings.json"))
        } else {
            self.store = .standard()
        }
        if let stored = try? self.store.load() {
            state.draft = stored
        }
        refreshLaunchAtLogin()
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
        lightingPreviewTask?.cancel()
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
        state.deviceSettings = nil
        state.deviceInformation = nil
        await start()
    }

    func refreshStatus() async {
        await device.refreshLinkAndStatus()
    }

    // MARK: Settings sync

    /// Reads what the mouse can report and merges the stored lighting and keyboard assignments,
    /// which the mouse cannot describe back (§8, §9).
    func loadFromDevice() async {
        guard !state.isLoadingSettings else { return }
        state.isLoadingSettings = true
        defer { state.isLoadingSettings = false }
        do {
            let info = try await device.readDeviceInformation()
            state.deviceInformation = info
            var settings = try await device.readSettings(information: info)
            let stored = try? store.load()
            // Lighting cannot be read back. Without a settings file the mouse's look is unknown, so
            // `deviceSettings.lighting` stays empty: the draft then differs and Apply can write it.
            settings.lighting = stored?.lighting ?? [:]
            for (button, action) in stored?.buttons ?? [:] where settings.buttons[button] == nil {
                settings.buttons[button] = action
            }
            let hadDirtyDraft = state.deviceSettings != nil && state.isDirty
            state.deviceSettings = settings
            if !hadDirtyDraft {
                var draft = settings
                for zone in LightingZone.allCases where draft.lighting[zone] == nil {
                    draft.lighting[zone] = state.draft.lighting[zone] ?? .factoryDefault
                }
                state.draft = draft
            }
            state.lastSyncDate = Date()
            state.lastError = nil
        } catch {
            state.lastError = String(describing: error)
        }
    }

    /// Re-reads only the device information block (cheap; after a DPI button press).
    func refreshDeviceInformation() async {
        do {
            let info = try await device.readDeviceInformation()
            state.deviceInformation = info
            state.deviceSettings?.dpi = info.dpi
            state.draft.dpi.activeIndex = info.dpi.activeIndex
            state.draft.profileIndex = info.currentProfile
        } catch {
            state.lastError = String(describing: error)
        }
    }

    // MARK: Write-through intents

    func selectDPIStage(_ index: Int) async {
        do {
            try await device.selectDPIStage(index)
            state.deviceSettings?.dpi.activeIndex = index
            state.draft.dpi.activeIndex = index
            state.lastError = nil
        } catch {
            state.lastError = String(describing: error)
        }
    }

    func selectProfile(_ index: Int) async {
        do {
            try await device.selectProfile(index)
            state.draft.profileIndex = index
            state.deviceSettings?.profileIndex = index
            state.lastError = nil
            await loadFromDevice()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    /// Shows a lighting change on the mouse without saving it, debounced to one write per 100 ms.
    func previewLighting(_ zone: LightingZone, _ setting: LightingSetting) {
        lightingPreviewTask?.cancel()
        lightingPreviewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            do {
                try await self.device.previewLighting(zone, setting)
            } catch DeviceError.notAttached {
                // No device: the draft still updates; nothing to show.
            } catch {
                self.state.lastError = String(describing: error)
            }
        }
    }

    // MARK: Apply / revert

    func applyDraft() async {
        guard let current = state.deviceSettings else {
            // No device read yet: keep the draft on disk only.
            persistDraft()
            return
        }
        let diff = MouseSettings.diff(from: current, to: state.draft)
        guard !diff.isEmpty else { return }
        state.isApplying = true
        defer { state.isApplying = false }
        do {
            // Write into the profile the mouse is using now. Windows always forces profile 1; a mouse
            // that never met AWCC runs on profile 0, and forcing 1 would change its look and DPI.
            let profile = state.deviceInformation?.currentProfile ?? state.draft.profileIndex
            try await device.apply(diff, profileIndex: profile)
            state.deviceSettings = state.draft
            state.lastSyncDate = Date()
            state.lastError = nil
            persistDraft()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    func revertDraft() {
        guard let current = state.deviceSettings else { return }
        let previewed = state.draft.lighting
        state.draft = current
        for (zone, setting) in current.lighting where previewed[zone] != setting {
            previewLighting(zone, setting)
        }
    }

    private func persistDraft() {
        do {
            try store.save(state.draft)
        } catch {
            state.lastError = "Could not save settings.json: \(error)"
        }
    }

    func factoryReset() async {
        do {
            try await device.factoryReset()
            try? await Task.sleep(for: .milliseconds(500))
            state.deviceSettings = nil
            await loadFromDevice()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    // MARK: Launch at login

    func refreshLaunchAtLogin() {
        state.launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            state.launchAtLoginError = nil
        } catch {
            state.launchAtLoginError = "Launch at login needs the bundled app (scripts/run.sh): \(error.localizedDescription)"
        }
        refreshLaunchAtLogin()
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
            state.deviceInformation = nil
            state.deviceSettings = nil
            state.batteryPercent = nil
            state.isCharging = false
            if state.connection != .permissionDenied, state.connection != .busyElsewhere {
                state.connection = .noDongle
            }
        case .status(let status):
            state.batteryPercent = status.batteryPercent
            state.isCharging = status.isCharging
            state.lastStatusDate = Date()
            state.connection = .linked
            if state.deviceSettings == nil, !state.isLoadingSettings {
                Task { await loadFromDevice() }
            }
        case .link(let linked):
            if linked {
                state.connection = .linked
                if state.deviceSettings == nil, !state.isLoadingSettings {
                    Task { await loadFromDevice() }
                }
            } else {
                state.connection = .dongleOnlyMouseOff
                state.batteryPercent = nil
                state.isCharging = false
                state.deviceSettings = nil
            }
        case .report(_, let response):
            switch response {
            case .buttonEvent(let event) where event.kind == .dpiUp || event.kind == .dpiDown:
                Task { await refreshDeviceInformation() }
            default:
                break
            }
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
