import AppKit

/// Reports which app is in front, and when the Mac wakes up. `NSWorkspace` needs no permission.
@MainActor
final class AppWatcher {
    private var observers: [any NSObjectProtocol] = []

    /// Calls `appActivated` with the bundle identifier of the app in front, now and on every change.
    /// This app's own windows and helpers without a Dock icon do not count.
    func start(appActivated: @escaping @MainActor (String?) -> Void, macWokeUp: @escaping @MainActor () -> Void) {
        let report: @MainActor (NSRunningApplication?) -> Void = { app in
            guard let app, app.activationPolicy == .regular, app != .current else { return }
            appActivated(app.bundleIdentifier)
        }
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { report(app) }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { macWokeUp() }
            },
        ]
        report(NSWorkspace.shared.frontmostApplication)
    }
}
