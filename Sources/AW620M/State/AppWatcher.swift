import AppKit

/// Reports which app is in front. `NSWorkspace` needs no permission for this.
@MainActor
final class AppWatcher {
    private var observer: (any NSObjectProtocol)?

    /// Calls `handler` with the bundle identifier of every app that comes to the front. This app's
    /// own windows and helpers without a Dock icon do not count.
    func start(_ handler: @escaping @MainActor (String?) -> Void) {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, app.activationPolicy == .regular, app != .current else { return }
                handler(app.bundleIdentifier)
            }
        }
    }
}
