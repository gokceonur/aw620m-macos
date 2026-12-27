import AppKit
import SwiftUI

extension View {
    /// Tells whether the window of this view can be seen: open, not minimized and not covered.
    /// Animations stop while it cannot. `onDisappear` is not enough, because the window of a menu
    /// bar item keeps its views while it is closed.
    func onWindowVisibility(_ change: @escaping @MainActor (Bool) -> Void) -> some View {
        background(WindowVisibilityReader(change: change))
    }
}

private struct WindowVisibilityReader: NSViewRepresentable {
    let change: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.change = change
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.change = change
    }

    final class Probe: NSView {
        var change: (@MainActor (Bool) -> Void)?
        private var observer: (any NSObjectProtocol)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let window {
                observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                }
            }
            // Not now: this runs in the middle of a view update.
            Task { @MainActor [weak self] in self?.report() }
        }

        private func report() {
            change?(window?.occlusionState.contains(.visible) ?? false)
        }
    }
}
