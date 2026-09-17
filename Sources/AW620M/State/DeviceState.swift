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
