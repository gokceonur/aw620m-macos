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
///
/// Profiles: the app keeps one `MouseProfile` per onboard slot in `state.library`. The draft always
/// edits the active profile. Switching a profile makes the mouse match the stored profile
/// (`MouseDevice.activateProfile`); connecting to a mouse that is already on the active slot only
/// reads, and what the mouse reports wins.
@MainActor
final class DeviceCoordinator {
    let state: DeviceState
    private let device: MouseDevice
    private let store: SettingsStore
    private var eventTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    /// One debounce task per zone, so that writing three zones at once does not cancel two of them.
    private var lightingPreviewTasks: [LightingZone: Task<Void, Never>] = [:]
    /// Profile steps asked for by button presses that were not carried out yet.
    private var pendingProfileSteps = 0
    private var profileStepTask: Task<Void, Never>?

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
        do {
            if let stored = try self.store.load() {
                state.library = stored
            }
        } catch {
            state.lastError = "Could not read settings.json: \(error)"
        }
        state.draft = Self.editable(state.library.active)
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
        cancelLightingPreviews()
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

    /// The settings of a profile with all three lighting zones present, as the tabs expect.
    private static func editable(_ profile: MouseProfile) -> MouseSettings {
        var settings = profile.settings
        let defaults = MouseProfile.factoryDefault(slot: profile.slot).settings.lighting
        for zone in LightingZone.allCases where settings.lighting[zone] == nil {
            settings.lighting[zone] = defaults[zone] ?? .factoryDefault
        }
        return settings
    }

    private var isBusy: Bool {
        state.isLoadingSettings || state.isApplying || state.switchingToSlot != nil
    }

    /// Reads what the mouse can report for the profile it is on. Nothing is written, unless the
    /// mouse turns out to be on another slot than the app thought: then that profile is activated.
    func loadFromDevice() async {
        guard !isBusy else { return }
        state.isLoadingSettings = true
        var slotToFollow: Int?
        do {
            let snapshot = try await device.readSnapshot()
            let slot = ProfileLibrary.slot(forDeviceProfile: snapshot.information.currentProfile)
            if slot != state.library.activeSlot {
                slotToFollow = slot
            } else {
                state.deviceInformation = snapshot.information
                var profile = state.library[slot]
                // Lighting cannot be read back. Until the profile was written once, the mouse's look
                // is unknown, so `deviceSettings.lighting` stays empty: the draft differs and Apply
                // can write it.
                let onMouse = snapshot.merged(with: profile.settings, lightingIsOnMouse: profile.isLightingOnMouse)
                let hadDirtyDraft = state.deviceSettings != nil && state.isDirty
                profile.settings = profile.settings.adoptingDeviceValues(of: onMouse)
                profile.isSynced = true
                state.library[slot] = profile
                state.deviceSettings = onMouse
                if !hadDirtyDraft {
                    state.draft = Self.editable(profile)
                }
                state.lastSyncDate = Date()
                state.lastError = nil
                persistLibrary()
            }
        } catch {
            state.lastError = String(describing: error)
        }
        state.isLoadingSettings = false
        if let slotToFollow {
            await activateProfile(slotToFollow)
        }
    }

    /// Re-reads only the device information block. Cheap: used after a button notification and after
    /// each periodic status report. It also notices a profile change made on the mouse
    /// (a button assigned to "Next profile").
    func refreshDeviceInformation() async {
        guard !isBusy, state.deviceSettings != nil else { return }
        do {
            let info = try await device.readDeviceInformation()
            // While the mouse sleeps the dongle answers with an empty block; ignore it.
            guard info.isMousePresent, !isBusy else { return }
            let slot = ProfileLibrary.slot(forDeviceProfile: info.currentProfile)
            if slot != state.library.activeSlot {
                await activateProfile(slot)
                return
            }
            state.deviceInformation = info
            state.deviceSettings?.dpi = info.dpi
            state.draft.dpi.activeIndex = info.dpi.activeIndex
            if state.library.active.settings.dpi.activeIndex != info.dpi.activeIndex {
                state.library.active.settings.dpi.activeIndex = info.dpi.activeIndex
                persistLibrary()
            }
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
            state.library.active.settings.dpi.activeIndex = index
            state.lastError = nil
            persistLibrary()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    /// Switches to another profile. Edits that were not applied are dropped; the lighting that was
    /// previewed for the old profile is written again from the library when it becomes active.
    func selectProfile(_ slot: Int) async {
        guard slot != state.library.activeSlot else { return }
        await activateProfile(slot)
    }

    private func activateProfile(_ slot: Int) async {
        guard ProfileLibrary.slots.contains(slot), !isBusy else { return }
        cancelLightingPreviews()
        state.switchingToSlot = slot
        defer { state.switchingToSlot = nil }
        do {
            let activation = try await device.activateProfile(state.library[slot])
            var profile = state.library[slot]
            profile.settings = activation.settings
            profile.isSynced = true
            profile.isLightingOnMouse = true
            state.library[slot] = profile
            state.library.activeSlot = slot
            state.deviceInformation = activation.information
            state.deviceSettings = activation.settings
            state.draft = Self.editable(profile)
            state.lastSyncDate = Date()
            state.lastError = nil
            persistLibrary()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    // MARK: Buttons the app carries out

    /// A button whose function on the mouse is "disabled" was pressed. When the active profile gives
    /// it an action that the app carries out (`ButtonAction.isHandledByApp`), do it now.
    private func handlePress(of button: ButtonID) {
        guard let action = state.library.active.settings.buttons[button], action.isHandledByApp else { return }
        switch action {
        case .previousProfile:
            stepProfile(by: -1)
        default:
            break
        }
    }

    /// Presses can arrive faster than a profile switch takes, so they are counted and carried out
    /// one switch at a time: three fast presses move three profiles, in at most three switches.
    private func stepProfile(by offset: Int) {
        pendingProfileSteps += offset
        guard profileStepTask == nil else { return }
        profileStepTask = Task { [weak self] in
            while let self, self.pendingProfileSteps != 0 {
                let steps = self.pendingProfileSteps
                self.pendingProfileSteps = 0
                await self.performProfileStep(steps)
            }
            self?.profileStepTask = nil
        }
    }

    private func performProfileStep(_ steps: Int) async {
        guard state.deviceSettings != nil, !isBusy else { return }
        do {
            // Count from the slot the mouse is on. It can be ahead of the app when a button with the
            // firmware's "Next profile" was pressed a moment ago.
            let info = try await device.readDeviceInformation()
            guard info.isMousePresent else { return }
            let target = ProfileLibrary.slot(stepping: info.currentProfile, by: steps)
            await activateProfile(target)
        } catch {
            state.lastError = String(describing: error)
        }
    }

    /// Gives every other profile the button assignments of the active profile. The mouse keeps one
    /// button map per onboard slot, so each profile receives them when it becomes active.
    func copyButtonsToAllProfiles() {
        let buttons = state.library.active.settings.buttons
        for slot in ProfileLibrary.slots where slot != state.library.activeSlot {
            state.library[slot].settings.buttons = buttons
        }
        persistLibrary()
    }

    func renameProfile(_ slot: Int, to name: String) {
        guard state.library[slot].name != name else { return }
        state.library[slot].name = name
        persistLibrary()
    }

    /// Loads another profile's settings into the draft of the active profile. The user still has
    /// to click Apply; the lighting shows on the mouse right away, like every lighting edit.
    func copySettings(fromSlot slot: Int) {
        var copy = Self.editable(state.library[slot])
        copy.profileIndex = state.library.activeSlot
        copy.dpi.activeIndex = state.draft.dpi.activeIndex
        state.draft = copy
        for (zone, setting) in copy.lighting {
            previewLighting(zone, setting)
        }
    }

    /// Shows a lighting change on the mouse without saving it, debounced to one write per 100 ms
    /// and zone.
    func previewLighting(_ zone: LightingZone, _ setting: LightingSetting) {
        lightingPreviewTasks[zone]?.cancel()
        lightingPreviewTasks[zone] = Task { [weak self] in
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

    private func cancelLightingPreviews() {
        for task in lightingPreviewTasks.values { task.cancel() }
        lightingPreviewTasks.removeAll()
    }

    // MARK: Apply / revert

    func applyDraft() async {
        guard let current = state.deviceSettings else {
            // No device read yet: keep the draft on disk only.
            state.library.active.settings = state.draft
            persistLibrary()
            return
        }
        let diff = MouseSettings.diff(from: current, to: state.draft)
        guard !diff.isEmpty, !isBusy else { return }
        state.isApplying = true
        defer { state.isApplying = false }
        do {
            // Write into the profile the mouse is using now. Windows always forces profile 1; a mouse
            // that never met AWCC runs on profile 0, and forcing 1 would change its look and DPI.
            let profile = state.deviceInformation?.currentProfile ?? state.library.activeSlot
            try await device.apply(diff, profileIndex: profile)
            state.deviceSettings = state.draft
            state.library.active.settings = state.draft
            // The diff of a profile that was never written holds all three zones, so from here on
            // the mouse holds the whole profile.
            state.library.active.isSynced = true
            state.library.active.isLightingOnMouse = true
            state.lastSyncDate = Date()
            state.lastError = nil
            persistLibrary()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    func revertDraft() {
        guard let current = state.deviceSettings else { return }
        let previewed = state.draft.lighting
        var reverted = current
        // `current.lighting` is empty while the mouse's look is unknown; fall back to the saved look.
        reverted.lighting = Self.editable(state.library.active).lighting
        state.draft = reverted
        for (zone, setting) in reverted.lighting where previewed[zone] != setting {
            previewLighting(zone, setting)
        }
    }

    private func persistLibrary() {
        do {
            try store.save(state.library)
        } catch {
            state.lastError = "Could not save settings.json: \(error)"
        }
    }

    /// Erases the mouse and puts the app's profiles back to their defaults. Names are kept.
    func factoryReset() async {
        do {
            try await device.factoryReset()
            try? await Task.sleep(for: .milliseconds(500))
            let names = state.library.profiles.map { ($0.slot, $0.name) }
            state.library = .factoryDefault
            for (slot, name) in names { state.library[slot].name = name }
            state.deviceSettings = nil
            state.draft = Self.editable(state.library.active)
            persistLibrary()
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
            if state.deviceSettings == nil {
                Task { await loadFromDevice() }
            } else {
                // The status report arrives about every 30 s: a cheap moment to notice a DPI stage
                // or profile change that was made on the mouse.
                Task { await refreshDeviceInformation() }
            }
        case .link(let linked):
            if linked {
                state.connection = .linked
                if state.deviceSettings == nil {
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
            case .buttonEvent(let event):
                switch event.kind {
                case .pressed(let button):
                    handlePress(of: button)
                case .dpiUp, .dpiDown, .other:
                    // The mouse changed something by itself: the DPI stage, or the profile through
                    // a button with the firmware's "Next profile".
                    Task { await refreshDeviceInformation() }
                case .released:
                    break
                }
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
