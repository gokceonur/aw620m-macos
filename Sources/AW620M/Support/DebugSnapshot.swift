import AppKit
import SwiftUI

/// Development aid: writes PNG pictures of the app's views, so the layout can be checked from a
/// script without Screen Recording permission.
///
/// Enabled only when the environment variable `AW620M_SNAPSHOT_DIR` names a directory. Then
/// `kill -USR2 <pid>` writes `settings.png` (the settings window, if it is open) and `popover.png`
/// (the menu bar popover, hosted in a window of its own).
@MainActor
final class DebugSnapshot {
    private let directory: URL
    private let popover: () -> AnyView
    private var signalSource: DispatchSourceSignal?
    private var popoverWindow: NSWindow?

    init?(popover: @escaping () -> AnyView) {
        guard let path = ProcessInfo.processInfo.environment["AW620M_SNAPSHOT_DIR"], !path.isEmpty else { return nil }
        directory = URL(fileURLWithPath: path, isDirectory: true)
        self.popover = popover
        signal(SIGUSR2, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGUSR2, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.writeAll() }
        }
        source.resume()
        signalSource = source
    }

    private func writeAll() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for window in NSApp.windows where window.title == "AW620M Settings" {
            write(window.contentView, to: "settings.png")
        }
        if popoverWindow == nil {
            let hosting = NSHostingController(rootView: popover())
            let window = NSWindow(contentViewController: hosting)
            window.styleMask = [.borderless]
            window.title = "AW620M Popover"
            window.backgroundColor = .windowBackgroundColor
            // On screen: macOS keeps no picture of a window that is outside of every display.
            window.setFrameOrigin(NSPoint(x: 40, y: 120))
            window.orderFrontRegardless()
            popoverWindow = window
        }
        popoverWindow?.layoutIfNeeded()
        popoverWindow?.displayIfNeeded()
        write(popoverWindow?.contentView, to: "popover.png")
    }

    private func write(_ view: NSView?, to name: String) {
        guard let view, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        // The cached picture has no window background; paint one so that light text stays readable.
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            || UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
        let image = NSImage(size: view.bounds.size, flipped: false) { rect in
            NSColor(white: isDark ? 0.16 : 0.93, alpha: 1).setFill()
            rect.fill()
            bitmap.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
        guard let tiff = image.tiffRepresentation, let flattened = NSBitmapImageRep(data: tiff) else { return }
        try? flattened.representation(using: .png, properties: [:])?.write(to: directory.appendingPathComponent(name))
    }
}
