import AW620MKit
import Foundation
import Observation

/// Everything the UI shows. Views only read it; every change goes through `DeviceCoordinator`.
@MainActor @Observable
final class DeviceState {
    enum Connection: Equatable {
        /// No dongle (or wired mouse) is plugged in.
        case noDongle
        /// The interface is open but no status report has arrived yet.
        case waitingForStatus
        /// The dongle is present but the mouse is off, asleep or out of range.
        case dongleOnlyMouseOff
        case linked
        /// macOS Input Monitoring permission is missing.
        case permissionDenied
        /// Another process (for example a node-hid daemon) holds the interface exclusively.
        case busyElsewhere
        /// The interface could not be opened for another reason; the log has the code.
        case error
    }

    // MARK: Mouse

    var connection: Connection = .noDongle
    var batteryPercent: Int?
    var isCharging = false
    var deviceInfo: DeviceInfo?
    /// Firmware versions, active profile and the rest of the `c0 00` block.
    var deviceInformation: DeviceInformation?
    /// What the mouse holds, as far as it can be read (lighting comes from the settings file).
    var deviceSettings: MouseSettings?
    /// A button that the mouse reports as held down, to light it up in the drawing.
    var pressedButton: ButtonID?
    var permission: InputMonitoringPermission.Status = .unknown
    var lastSyncDate: Date?
    var batteryHistory = BatteryHistory()

    // MARK: Profiles

    /// The five profiles with their names and settings, as stored in `settings.json`.
    var library: ProfileLibrary = .factoryDefault
    /// What the user is editing: the active profile plus the changes that were not applied.
    var draft: MouseSettings = .factoryDefault
    var history = EditHistory()
    /// Edits of the other profiles. They come back when their profile is active again.
    var heldEdits: [Int: HeldEdits] = [:]
    /// Which rule holds the mouse right now, and the profile to come back to.
    var automation = ProfileAutomation()
    /// A profile that was asked for but could not be selected yet, because the mouse is away or
    /// another operation runs.
    var pendingSlot: Int?

    // MARK: Activity

    var isLoadingSettings = false
    var isApplying = false
    /// The slot a profile switch is moving to, while the packets are on their way.
    var switchingToSlot: Int?
    /// Counts successful applies, so that a view can confirm each one.
    var appliedCount = 0
    /// True while the mouse erases itself. Nothing else may talk to it.
    var isResetting = false
    /// True after an Apply that failed halfway: the mouse holds a part of it. Until the next complete
    /// write, the stored profile is right and the mouse is not.
    var isMouseIncomplete = false
    var problem: Problem?
    /// A file that could not be read when the app started. It is about data of the user, so it waits
    /// until they dismiss it, whatever else goes wrong or right.
    var fileProblem: Problem?

    // MARK: App

    var preferences = AppPreferences()
    var isDemo = false
    var isFirstLaunch = false
    /// Set when another app already uses one of the global shortcuts.
    var shortcutProblem: String?
}

// MARK: - Derived values

extension DeviceState {
    var isLinked: Bool { connection == .linked }

    /// True when the mouse can take a change now.
    var isReady: Bool {
        isLinked && deviceSettings != nil && !isBusy
    }

    /// True while an operation of several packets runs.
    var isBusy: Bool { isLoadingSettings || isApplying || isResetting || switchingToSlot != nil }

    /// The slot that is active, or will be in a moment.
    var upcomingSlot: Int { switchingToSlot ?? library.activeSlot }

    var visibleProblem: Problem? { problem ?? fileProblem }

    var activeProfile: MouseProfile { library.active }

    /// The profile as the UI should draw it: with the edits that were not applied yet, so that a
    /// color appears in the profile list while the user drags the color picker.
    func displayedSettings(for profile: MouseProfile) -> MouseSettings {
        if profile.slot == library.activeSlot { return draft }
        guard let held = heldEdits[profile.slot] else { return profile.settings }
        // The profile can have changed since, for example through "Copy to all profiles".
        return held.draft.rebased(from: held.base, onto: profile.settings)
    }

    /// True when the user changed something that Apply did not write yet.
    var hasUnappliedEdits: Bool { draft != library.active.settings }

    func hasUnappliedEdits(slot: Int) -> Bool {
        slot == library.activeSlot ? hasUnappliedEdits : heldEdits[slot] != nil
    }

    /// True while there is something for Apply to do, now or as soon as the mouse is back. This
    /// includes a profile whose light was never written: the mouse may show something else.
    var needsApply: Bool {
        if hasUnappliedEdits { return true }
        guard let deviceSettings else { return false }
        return !MouseSettings.diff(from: deviceSettings, to: draft).isEmpty
    }

    /// What a button does in the draft. Nil when the mouse runs a macro on it that this app did not
    /// write and cannot read.
    func action(of button: ButtonID) -> ButtonAction? {
        if let action = draft.buttons[button] { return action }
        return deviceSettings != nil && deviceSettings?.buttons[button] == nil ? nil : .factoryDefault
    }

    /// The shell color that the mouse reports, for the drawing of it.
    var finish: MouseFinish { MouseFinish(skuColor: deviceInformation?.skuColor) }

    // MARK: Text

    /// What the battery history says about the time that is left.
    var batteryForecast: String {
        if isCharging { return batteryPercent == 100 ? "Fully charged" : "Charging" }
        guard batteryPercent != nil else { return "Unknown while the mouse is away" }
        return batteryHistory.timeRemaining().map(BatteryHistory.describe) ?? "Learning how long it lasts"
    }

    /// What Apply is going to write, for example "DPI and 2 buttons changed".
    var editSummary: String {
        let fields = draft.changedFields(from: library.active.settings)
        guard !fields.isEmpty else {
            if hasUnappliedEdits { return "DPI stage changed" }
            return onlyLightDiffers ? "The mouse may show another light" : "The mouse holds other values"
        }
        var parts: [String] = []
        if fields.contains(where: { if case .dpiStage = $0 { true } else { false } }) { parts.append("DPI") }
        if fields.contains(.pollingRate) { parts.append("polling rate") }
        if fields.contains(where: { if case .lighting = $0 { true } else { false } }) { parts.append("lighting") }
        let buttons = fields.count { if case .button = $0 { true } else { false } }
        if buttons > 0 { parts.append(buttons == 1 ? "1 button" : "\(buttons) buttons") }
        parts[0] = parts[0].prefix(1).uppercased() + parts[0].dropFirst()
        return parts.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) + " changed"
    }

    /// True when the mouse holds this profile except, perhaps, for its light.
    var onlyLightDiffers: Bool {
        guard let deviceSettings else { return true }
        let diff = MouseSettings.diff(from: deviceSettings, to: draft)
        return !diff.touchesProfileSettings && diff.buttons.isEmpty
    }

    var connectionDescription: String {
        switch connection {
        case .noDongle: "No mouse found"
        case .waitingForStatus: "Looking for the mouse…"
        case .dongleOnlyMouseOff: "Mouse asleep or off"
        case .linked: deviceInfo?.isWired == true ? "Connected by cable" : "Connected wirelessly"
        case .permissionDenied: "Input Monitoring is off"
        case .busyElsewhere: "In use by another app"
        case .error: "Could not open the mouse"
        }
    }
}
