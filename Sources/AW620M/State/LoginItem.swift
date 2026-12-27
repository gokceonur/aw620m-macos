import Observation
import ServiceManagement

/// "Launch at login", as macOS knows it. The system owns the setting, so it is read again every time
/// it is shown.
@MainActor @Observable
final class LoginItem {
    private(set) var isEnabled = false
    private(set) var note: String?

    init() { refresh() }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = status == .enabled || status == .requiresApproval
        note = status == .requiresApproval ? "macOS waits for your approval in System Settings › General › Login Items." : nil
    }

    func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            refresh()
        } catch {
            refresh()
            Log.app.error("login item: \(error.localizedDescription, privacy: .public)")
            note = "This works only for the app in the Applications folder, not for a copy started from a terminal."
        }
    }
}
