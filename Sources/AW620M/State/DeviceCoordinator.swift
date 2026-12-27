import AW620MKit
import AppKit
import Foundation

/// Bridges `MouseDevice` events into `DeviceState` and turns what the user wants into device calls.
///
/// This file holds the connection and the reading. `DeviceCoordinator+Editing.swift` changes the
/// draft and applies it; `DeviceCoordinator+Profiles.swift` switches between the five profiles.
///
/// Sync policy (`docs/architecture.md`): the active DPI stage, the profile and the light are written
/// at once. DPI values, polling rate and buttons wait for Apply, which writes the difference and
/// saves once per area, because every write may wear the memory of the mouse.
@MainActor
final class DeviceCoordinator {
    let state: DeviceState
    let device: MouseDevice
    let files: DataFolder
    let previews: LightingPreviewer
    /// Shows a change on screen that was not made in the app's own windows. Set by `AppDelegate`.
    var showOverlay: ((OverlayMessage) -> Void)?
    /// Called after the user changed a preference. Set by `AppDelegate`.
    var preferencesChanged: ((AppPreferences) -> Void)?

    let automationDelay: Duration
    var automationTask: Task<Void, Never>?
    /// Profile steps asked for by button presses that were not carried out yet.
    var pendingProfileSteps = 0
    var profileStepTask: Task<Void, Never>?
    var saveEditsTask: Task<Void, Never>?
    private var eventTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?

    /// - Parameter automationDelay: How long an app must stay in front before its profile is selected.
    ///   Each switch writes to the mouse, so passing through apps with ⌘Tab must not cause one.
    init(state: DeviceState, transport: any HIDTransport, policy: RetryPolicy = .default, files: DataFolder, automationDelay: Duration = .milliseconds(700)) {
        self.state = state
        self.files = files
        self.automationDelay = automationDelay
        device = MouseDevice(transport: transport, policy: policy)
        previews = LightingPreviewer(device: device)
        let contents = files.load()
        state.library = contents.library
        state.preferences = contents.preferences
        state.batteryHistory = contents.battery
        state.isFirstLaunch = contents.isNew
        state.fileProblem = contents.problem
        state.heldEdits = contents.edits
        state.draft = Self.editable(state.library.active)
        restoreEdits()
        previews.onResult = { [weak self] error in
            if let error { self?.report(error, while: .showingLight) } else { self?.clearProblem(of: .showingLight) }
        }
    }

    // MARK: Lifecycle

    func start() async {
        if !state.isDemo {
            state.permission = InputMonitoringPermission.check()
            if state.permission == .denied {
                state.connection = .permissionDenied
                pollPermission()
                return
            }
        }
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
            Log.mouse.error("start: \(String(describing: error), privacy: .public)")
            state.connection = .error
        }
    }

    /// Closes and reopens the interface; used after a permission grant or an exclusive-access error.
    func reconnect() async {
        await device.stop()
        eventTask?.cancel()
        state.connection = .noDongle
        forgetMouse()
        await start()
    }

    func refreshStatus() async {
        await device.refreshLinkAndStatus()
    }

    private func forgetMouse() {
        previews.cancel()
        state.pressedButton = nil
        state.batteryPercent = nil
        state.isCharging = false
        state.deviceInfo = nil
        state.deviceInformation = nil
        state.deviceSettings = nil
    }

    // MARK: Problems

    func report(_ error: any Error, while activity: Problem.Activity) {
        Log.mouse.error("\(String(describing: activity), privacy: .public): \(String(describing: error), privacy: .public)")
        state.problem = Problem(error, while: activity)
    }

    /// A read that nobody asked for failed. While the mouse is away that is expected.
    private func reportInBackground(_ error: any Error) {
        if let error = error as? DeviceError, error.meansMouseIsAway {
            Log.mouse.info("read skipped: \(error, privacy: .public)")
        } else if state.problem == nil {
            // Never in place of the answer to something that the user did.
            report(error, while: .readingMouse)
        }
    }

    /// - Parameter activity: Clears only a message about this activity. Nil clears any.
    func clearProblem(of activity: Problem.Activity? = nil) {
        if activity == nil || state.problem?.activity == activity { state.problem = nil }
    }

    /// The user read the message. The one about a file comes last.
    func dismissProblem() {
        if state.problem != nil { state.problem = nil } else { state.fileProblem = nil }
    }

    // MARK: Reading

    /// The settings of a profile with all three lighting zones present, as the editor expects.
    static func editable(_ profile: MouseProfile) -> MouseSettings {
        var settings = profile.settings
        let defaults = MouseProfile.factoryDefault(slot: profile.slot).settings.lighting
        for zone in LightingZone.allCases where settings.lighting[zone] == nil {
            settings.lighting[zone] = defaults[zone] ?? .factoryDefault
        }
        return settings
    }

    /// Reads what the mouse can report for the profile it is on. Nothing is written, unless the
    /// mouse turns out to be on another slot than the app thought: then that profile is activated.
    func loadFromDevice() async {
        guard !state.isBusy else { return }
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
                if !state.isMouseIncomplete {
                    profile.settings = profile.settings.adoptingDeviceValues(of: onMouse)
                    profile.isSynced = true
                }
                state.library[slot] = profile
                state.deviceSettings = onMouse
                // The mouse was away: asleep, unplugged, or not read yet. Edits made before stay.
                state.draft = state.draft.rebased(from: base, onto: Self.editable(profile))
                showDraftLighting()
                state.lastSyncDate = Date()
                clearProblem(of: .readingMouse)
                saveLibrary()
            }
        } catch {
            reportInBackground(error)
        }
        state.isLoadingSettings = false
        if let slotToFollow { await followMouse(to: slotToFollow) }
        await selectPendingProfile()
    }

    /// Re-reads only the device information block. Cheap: used after a button notification and after
    /// each periodic status report. It also notices a profile change made on the mouse
    /// (a button assigned to "Next profile").
    func refreshDeviceInformation() async {
        guard !state.isBusy, state.deviceSettings != nil else { return }
        do {
            let info = try await device.readDeviceInformation()
            // While the mouse sleeps the dongle answers with an empty block; ignore it.
            guard info.isMousePresent, !state.isBusy else { return }
            let slot = ProfileLibrary.slot(forDeviceProfile: info.currentProfile)
            if slot != state.library.activeSlot {
                await followMouse(to: slot)
                return
            }
            let stageChanged = state.deviceSettings?.dpi.activeIndex != info.dpi.activeIndex
            state.deviceInformation = info
            state.deviceSettings?.dpi = info.dpi
            // A stage that the user picked while the mouse slept, or that moved with "Sort", waits in
            // the draft for Apply. Only a new choice on the mouse replaces it.
            if stageChanged { state.draft.dpi.activeIndex = Self.stage(for: info.dpi, in: state.draft.dpi) }
            clearProblem(of: .readingMouse)
            if state.library.active.settings.dpi.activeIndex != info.dpi.activeIndex {
                state.library.active.settings.dpi.activeIndex = info.dpi.activeIndex
                saveLibrary()
            }
            if stageChanged, state.preferences.showsOverlay {
                showOverlay?(.dpiStage(index: info.dpi.activeIndex, value: info.dpi.activeValue, accent: state.accentColor))
            }
        } catch {
            reportInBackground(error)
        }
        await selectPendingProfile()
    }

    /// Where the draft finds the speed that the mouse uses now. "Sort" may have moved it.
    private static func stage(for mouse: DPIStages, in draft: DPIStages) -> Int {
        if draft.values[mouse.activeIndex] == mouse.activeValue { return mouse.activeIndex }
        return draft.values.firstIndex(of: mouse.activeValue) ?? mouse.activeIndex
    }

    // MARK: Files

    func saveLibrary() {
        do {
            try files.settings.save(state.library)
        } catch {
            report(error, while: .saving)
        }
    }

    func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        var updated = state.preferences
        change(&updated)
        guard updated != state.preferences else { return }
        state.preferences = updated
        if !updated.isAutomationEnabled || updated.rules.isEmpty { stopAutomation() }
        do {
            try files.preferences.save(updated)
        } catch {
            report(error, while: .saving)
        }
        preferencesChanged?(updated)
    }

    private func recordBattery(_ status: StatusReport) {
        let previous = state.batteryHistory.lowestSinceCharge
        guard state.batteryHistory.record(percent: status.batteryPercent, isCharging: status.isCharging, at: Date()) else { return }
        try? files.battery.save(state.batteryHistory)
        if state.preferences.warnsAboutLowBattery, !status.isCharging,
            BatteryHistory.crossedAlertThreshold(from: previous, to: status.batteryPercent) != nil
        {
            showOverlay?(.lowBattery(percent: status.batteryPercent))
        }
    }

    // MARK: Permission

    func requestAccess() {
        InputMonitoringPermission.request()
        state.permission = InputMonitoringPermission.check()
        if state.permission == .granted {
            Task { await reconnect() }
        }
    }

    func openInputMonitoringSettings() {
        NSWorkspace.shared.open(InputMonitoringPermission.settingsURL)
    }

    /// Some grants only take effect in a new process.
    func relaunch() {
        let process = Process()
        let bundle = Bundle.main.bundleURL
        if bundle.pathExtension == "app" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-n", bundle.path]
        } else {
            process.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
            process.arguments = Array(CommandLine.arguments.dropFirst())
        }
        try? process.run()
        NSApp.terminate(nil)
    }

    private func pollPermission() {
        permissionPollTask?.cancel()
        permissionPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                self.state.permission = InputMonitoringPermission.check()
                if self.state.permission == .granted {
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
            clearProblem()
        case .detached:
            forgetMouse()
            if state.connection != .permissionDenied, state.connection != .busyElsewhere {
                state.connection = .noDongle
            }
        case .status(let status):
            state.batteryPercent = status.batteryPercent
            state.isCharging = status.isCharging
            state.connection = .linked
            recordBattery(status)
            // The status report arrives about every 30 s: a cheap moment to notice a DPI stage or
            // profile change that was made on the mouse.
            Task {
                if state.deviceSettings == nil { await loadFromDevice() } else { await refreshDeviceInformation() }
            }
        case .link(true):
            state.connection = .linked
            clearProblem()
            if state.deviceSettings == nil { Task { await loadFromDevice() } }
        case .link(false):
            state.connection = .dongleOnlyMouseOff
            state.pressedButton = nil
            state.batteryPercent = nil
            state.isCharging = false
            state.deviceSettings = nil
        case .report(_, .buttonEvent(let event)):
            handle(event.kind)
        case .report:
            break
        case .openFailed(let error):
            Log.mouse.error("open: \(error, privacy: .public)")
            switch error {
            case .permissionDenied:
                state.permission = .denied
                state.connection = .permissionDenied
                if !state.isDemo { pollPermission() }
            case .exclusiveAccess:
                state.connection = .busyElsewhere
            default:
                state.connection = .error
            }
        }
    }

    private func handle(_ event: ButtonEvent.Kind) {
        switch event {
        case .pressed(let button):
            state.pressedButton = button
            carryOutAction(of: button)
        case .released:
            state.pressedButton = nil
        case .dpiUp, .dpiDown, .other:
            // The mouse changed something by itself: the DPI stage, or the profile through a button
            // with the firmware's "Next profile".
            Task { await refreshDeviceInformation() }
        }
    }
}
