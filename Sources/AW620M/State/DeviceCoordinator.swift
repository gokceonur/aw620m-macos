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
    private let preferencesFile: JSONFile<AppPreferences>
    private let batteryFile: JSONFile<BatteryHistory>
    /// Shows a change on screen that was not made in the app's own windows. Set by `AppDelegate`.
    var showOverlay: ((OverlayMessage) -> Void)?
    private let automationDelay: Duration
    private var automationTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?
    /// One debounce task per zone, so that writing three zones at once does not cancel two of them.
    private var lightingPreviewTasks: [LightingZone: Task<Void, Never>] = [:]
    /// The light that the app last wrote per zone. It differs from the draft when the mouse slept
    /// during an edit; `showDraftLighting` then catches up.
    private var shownLighting: [LightingZone: LightingSetting] = [:]
    /// Profile steps asked for by button presses that were not carried out yet.
    private var pendingProfileSteps = 0
    private var profileStepTask: Task<Void, Never>?

    /// - Parameter automationDelay: How long an app must stay in front before its profile is selected.
    ///   Each switch writes to the mouse, so passing through apps with ⌘Tab must not cause one.
    init(state: DeviceState, transport: any HIDTransport, policy: RetryPolicy = .default, store: SettingsStore? = nil, automationDelay: Duration = .milliseconds(700)) {
        self.state = state
        self.automationDelay = automationDelay
        self.device = MouseDevice(transport: transport, policy: policy)
        if let store {
            self.store = store
        } else if state.isDemo {
            // `AW620M_DEMO_STORE` names another folder, for a demo with prepared profiles.
            let folder = ProcessInfo.processInfo.environment["AW620M_DEMO_STORE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.temporaryDirectory.appendingPathComponent("AW620M-demo")
            self.store = SettingsStore(fileURL: folder.appendingPathComponent("settings.json"))
        } else {
            self.store = .standard()
        }
        let folder = self.store.fileURL.deletingLastPathComponent()
        preferencesFile = JSONFile(fileURL: folder.appendingPathComponent("preferences.json"))
        batteryFile = JSONFile(fileURL: folder.appendingPathComponent("battery.json"))
        do {
            if let stored = try self.store.load() {
                state.library = stored
            }
        } catch {
            state.lastError = "Could not read settings.json: \(error)"
        }
        do {
            state.preferences = try preferencesFile.load() ?? AppPreferences()
        } catch {
            state.lastError = "Could not read preferences.json: \(error)"
        }
        // A lost battery history only costs the chart; it fills up again.
        state.batteryHistory = state.isDemo ? .demo() : ((try? batteryFile.load()) ?? BatteryHistory())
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
        automationTask?.cancel()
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
                let base = Self.editable(profile)
                profile.settings = profile.settings.adoptingDeviceValues(of: onMouse)
                profile.isSynced = true
                state.library[slot] = profile
                state.deviceSettings = onMouse
                // The mouse was away: asleep, unplugged, or not read yet. Edits made before stay.
                state.draft = state.draft.rebased(from: base, onto: Self.editable(profile))
                showDraftLighting()
                state.lastSyncDate = Date()
                state.lastError = nil
                persistLibrary()
            }
        } catch {
            state.lastError = String(describing: error)
        }
        state.isLoadingSettings = false
        if let slotToFollow {
            await followMouse(to: slotToFollow)
        }
        await carryOutAutomation()
    }

    /// The mouse is on another slot than the app thought: a button with "Next profile", another
    /// tool, or a switch by the automation that was interrupted halfway.
    private func followMouse(to slot: Int) async {
        if slot != state.pendingAutomationSlot {
            state.automation.userSelectedProfile()
        }
        state.pendingAutomationSlot = nil
        await activateProfile(slot)
        if state.library.activeSlot == slot { announceProfile() }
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
                await followMouse(to: slot)
                return
            }
            let stageChanged = state.deviceSettings?.dpi.activeIndex != info.dpi.activeIndex
            state.deviceInformation = info
            state.deviceSettings?.dpi = info.dpi
            state.draft.dpi.activeIndex = info.dpi.activeIndex
            if state.library.active.settings.dpi.activeIndex != info.dpi.activeIndex {
                state.library.active.settings.dpi.activeIndex = info.dpi.activeIndex
                persistLibrary()
            }
            if stageChanged, state.preferences.showsOverlay {
                showOverlay?(.dpiStage(index: info.dpi.activeIndex, value: info.dpi.activeValue, accent: state.accentColor))
            }
        } catch {
            state.lastError = String(describing: error)
        }
        await carryOutAutomation()
    }

    // MARK: Write-through intents

    func selectDPIStage(_ index: Int) async {
        guard state.isLinked else {
            // Nothing to write to yet. The choice stays in the draft, for Apply.
            state.draft.dpi.activeIndex = index
            return
        }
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
        state.automation.userSelectedProfile()
        state.pendingAutomationSlot = nil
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
            shownLighting = activation.settings.lighting
            state.lastSyncDate = Date()
            state.lastError = nil
            persistLibrary()
        } catch {
            state.lastError = String(describing: error)
        }
    }

    private func announceProfile() {
        guard state.preferences.showsOverlay else { return }
        let profile = state.activeProfile
        showOverlay?(.profile(name: profile.displayName, detail: profile.summary(showing: profile.settings), lighting: profile.settings.lighting, finish: state.finish))
    }

    // MARK: Automation

    /// Another app came to the front. The app's own windows do not count, so the profile that is
    /// being edited does not change under the user.
    func appBecameActive(_ bundleIdentifier: String?) {
        automationTask?.cancel()
        guard state.preferences.isAutomationEnabled, !state.preferences.rules.isEmpty else { return }
        automationTask = Task { [weak self, automationDelay] in
            try? await Task.sleep(for: automationDelay)
            guard let self, !Task.isCancelled else { return }
            let target = self.state.automation.appBecameActive(
                bundleIdentifier, rules: self.state.preferences.rules, currentSlot: self.state.library.activeSlot)
            self.state.pendingAutomationSlot = target == self.state.library.activeSlot ? nil : target
            await self.carryOutAutomation()
        }
    }

    /// Selects the profile that the automation asked for, if the mouse can take it now. Called again
    /// whenever something that was in the way may be gone.
    private func carryOutAutomation() async {
        guard let slot = state.pendingAutomationSlot, state.isLinked, state.deviceSettings != nil, !isBusy,
              !state.hasUnappliedEdits else { return }
        await activateProfile(slot)
        // After a failure the slot stays pending; the next status report tries again.
        guard state.library.activeSlot == slot else { return }
        if state.pendingAutomationSlot == slot { state.pendingAutomationSlot = nil }
        announceProfile()
    }

    func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        var updated = state.preferences
        change(&updated)
        guard updated != state.preferences else { return }
        state.preferences = updated
        if !updated.isAutomationEnabled || updated.rules.isEmpty {
            automationTask?.cancel()
            state.automation.reset()
            state.pendingAutomationSlot = nil
        }
        do {
            try preferencesFile.save(updated)
        } catch {
            state.lastError = "Could not save preferences.json: \(error)"
        }
    }

    // MARK: Battery

    private func recordBattery(_ status: StatusReport) {
        let previous = state.batteryHistory.lowestSinceCharge
        guard state.batteryHistory.record(percent: status.batteryPercent, isCharging: status.isCharging, at: Date()) else { return }
        if !state.isDemo { try? batteryFile.save(state.batteryHistory) }
        if state.preferences.warnsAboutLowBattery, !status.isCharging,
           BatteryHistory.crossedAlertThreshold(from: previous, to: status.batteryPercent) != nil {
            showOverlay?(.lowBattery(percent: status.batteryPercent))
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
            state.automation.userSelectedProfile()
            state.pendingAutomationSlot = nil
            await activateProfile(target)
            if state.library.activeSlot == target { announceProfile() }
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
        // Not reachable: the draft still changes, and `showDraftLighting` writes it later.
        guard state.isLinked else { return }
        lightingPreviewTasks[zone] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            do {
                try await self.device.previewLighting(zone, setting)
                self.shownLighting[zone] = setting
            } catch DeviceError.notAttached, DeviceError.mouseAsleep {
                // Same as above: written when the mouse is back.
            } catch {
                self.state.lastError = String(describing: error)
            }
        }
    }

    /// Shows the draft's light on a mouse that came back, where it differs from what the mouse shows.
    private func showDraftLighting() {
        for (zone, setting) in state.draft.lighting where setting != shownLighting[zone] ?? state.library.active.settings.lighting[zone] {
            previewLighting(zone, setting)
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
        guard !isBusy else { return }
        let diff = MouseSettings.diff(from: current, to: state.draft)
        await write(diff)
        await carryOutAutomation()
    }

    private func write(_ diff: MouseSettings.Diff) async {
        // The mouse can already hold what the draft says while the library does not, for example
        // after a DPI stage was changed on the mouse. Then only the library needs the update.
        let written = state.draft
        state.isApplying = true
        defer { state.isApplying = false }
        do {
            // Write into the profile the mouse is using now. Windows always forces profile 1; a mouse
            // that never met AWCC runs on profile 0, and forcing 1 would change its look and DPI.
            let profile = state.deviceInformation?.currentProfile ?? state.library.activeSlot
            try await device.apply(diff, profileIndex: profile)
            state.deviceSettings = written
            shownLighting.merge(diff.lighting) { _, new in new }
            state.library.active.settings = written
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
        let previewed = state.draft.lighting
        // While the mouse is away, the stored profile is the best knowledge about it.
        var reverted = state.deviceSettings ?? Self.editable(state.library.active)
        // `current.lighting` is empty while the mouse's look is unknown; fall back to the saved look.
        reverted.lighting = Self.editable(state.library.active).lighting
        state.draft = reverted
        for (zone, setting) in reverted.lighting where previewed[zone] != setting {
            previewLighting(zone, setting)
        }
        Task { await carryOutAutomation() }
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
            shownLighting.removeAll()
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
            state.pressedButton = nil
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
            recordBattery(status)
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
                state.pressedButton = nil
                state.batteryPercent = nil
                state.isCharging = false
                state.deviceSettings = nil
            }
        case .report(_, let response):
            switch response {
            case .buttonEvent(let event):
                switch event.kind {
                case .pressed(let button):
                    state.pressedButton = button
                    handlePress(of: button)
                case .dpiUp, .dpiDown, .other:
                    // The mouse changed something by itself: the DPI stage, or the profile through
                    // a button with the firmware's "Next profile".
                    Task { await refreshDeviceInformation() }
                case .released:
                    state.pressedButton = nil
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
