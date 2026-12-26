import AW620MKit
import Foundation
import Observation

/// Everything the UI shows. Owned by the main actor; written only by `DeviceCoordinator`.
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
        case error(String)
    }

    var connection: Connection = .noDongle
    var batteryPercent: Int?
    var isCharging = false
    var lastStatusDate: Date?
    var deviceInfo: DeviceInfo?
    var permission: InputMonitoringPermission.Status = .unknown
    var isDemo = false
    var lastError: String?
    /// A button that the mouse reports as held down, to light it up in the drawing.
    var pressedButton: ButtonID?

    // MARK: Settings

    /// The five profiles with their names and settings, as stored in `settings.json`.
    var library: ProfileLibrary = .factoryDefault
    /// The slot a profile switch is moving to, while the packets are on their way.
    var switchingToSlot: Int?
    /// Firmware versions, active profile and the rest of the `c0 00` block.
    var deviceInformation: DeviceInformation?
    /// What the mouse holds, as far as it can be read (lighting comes from the settings file).
    var deviceSettings: MouseSettings?
    /// What the user is editing. Written to the mouse on Apply, except write-through actions.
    var draft: MouseSettings = .factoryDefault
    var isApplying = false
    var isLoadingSettings = false
    var lastSyncDate: Date?
    var launchAtLogin = false
    var launchAtLoginError: String?

    // MARK: App

    var preferences = AppPreferences()
    var batteryHistory = BatteryHistory()
    /// Which rule holds the mouse right now, and the profile to come back to.
    var automation = ProfileAutomation()
    /// The profile that the automation wants but could not select yet, because the mouse sleeps or
    /// the user has edits that are not applied.
    var pendingAutomationSlot: Int?

    var isAttached: Bool {
        switch connection {
        case .waitingForStatus, .dongleOnlyMouseOff, .linked: true
        default: false
        }
    }

    var isLinked: Bool { connection == .linked }

    var activeProfile: MouseProfile { library.active }

    /// The profile as the UI should draw it: the active one shows the draft, so that color edits
    /// appear in the profile list while the user drags the color picker.
    func displayedSettings(for profile: MouseProfile) -> MouseSettings {
        profile.slot == library.activeSlot ? draft : profile.settings
    }

    var isDirty: Bool {
        guard let deviceSettings else { return false }
        return !MouseSettings.diff(from: deviceSettings, to: draft).isEmpty
    }

    /// True when the user changed something that Apply did not write yet. Unlike `isDirty`, this
    /// stays false for a profile whose lighting was never written, where `isDirty` is always true.
    var hasUnappliedEdits: Bool { draft != library.active.settings }

    /// True while there is something for Apply to do, now or as soon as the mouse is back.
    var needsApply: Bool { isDirty || hasUnappliedEdits }

    /// What the battery history says about the time that is left.
    var batteryForecast: String {
        if isCharging { return "Charging" }
        guard batteryPercent != nil else { return isAttached ? "Mouse off or asleep" : "Not connected" }
        return batteryHistory.timeRemaining().map(BatteryHistory.describe) ?? "Learning how long it lasts"
    }

    /// What Apply is going to write, for example "DPI and 2 buttons changed".
    var editSummary: String {
        guard hasUnappliedEdits else { return "This look is not on the mouse yet" }
        let diff = MouseSettings.diff(from: library.active.settings, to: draft)
        var parts: [String] = []
        if diff.dpi != nil { parts.append("DPI") }
        if diff.pollingRate != nil { parts.append("polling rate") }
        if !diff.lighting.isEmpty { parts.append("lighting") }
        if !diff.buttons.isEmpty { parts.append(diff.buttons.count == 1 ? "1 button" : "\(diff.buttons.count) buttons") }
        guard let first = parts.first else { return "Changes to apply" }
        parts[0] = first.prefix(1).uppercased() + first.dropFirst()
        return parts.formatted(.list(type: .and).locale(Locale(identifier: "en_US"))) + " changed"
    }

    /// The shell color that the mouse reports, for the drawing of it.
    var finish: MouseFinish { MouseFinish(skuColor: deviceInformation?.skuColor) }

    var connectionDescription: String {
        switch connection {
        case .noDongle: "No dongle connected"
        case .waitingForStatus: "Dongle connected, waiting for status"
        case .dongleOnlyMouseOff: "Dongle connected, mouse off or asleep"
        case .linked: "Mouse connected"
        case .permissionDenied: "Input Monitoring permission required"
        case .busyElsewhere: "Interface in use by another app"
        case .error(let message): "Error: \(message)"
        }
    }
}
