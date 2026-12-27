import AppKit
import SwiftUI

/// Shows an `OverlayMessage` near the bottom of the screen, like the volume display of macOS.
///
/// The panel never becomes key, ignores the pointer, and shows up in every space and above
/// full-screen apps, because a game is where a DPI button gets pressed.
@MainActor
final class OverlayController {
    @Observable
    final class Model {
        var message: OverlayMessage?
        var isVisible = false
    }

    private let model = Model()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ message: OverlayMessage) {
        let panel = panel ?? makePanel()
        self.panel = panel
        position(panel)
        panel.orderFrontRegardless()
        let isUpdate = model.isVisible
        withAnimation(isUpdate ? Motion.standard : .spring(duration: 0.32, bounce: 0.25)) {
            model.message = message
            model.isVisible = true
        }
        // The panel never gets the focus, so VoiceOver would not notice it.
        AccessibilityNotification.Announcement(message.spokenText).post()
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: message.duration)
            guard let self, !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { self.model.isVisible = false }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            self.panel?.orderOut(nil)
            self.model.message = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 160),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "AW620M Overlay"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: OverlayHost(model: model))
        return panel
    }

    /// On the screen with the pointer: that is where the user looks after pressing a mouse button.
    private func position(_ panel: NSPanel) {
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 60))
    }
}

private struct OverlayHost: View {
    let model: OverlayController.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let message = model.message, model.isVisible {
                OverlayView(message: message)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
