import AppKit
import AW620MKit
import SwiftUI

/// A control that records the next key press as a HID usage plus modifiers.
/// Click to focus, press a key, Escape cancels. Uses a local event monitor, which needs no extra permission.
struct KeyCaptureField: NSViewRepresentable {
    let key: KeyboardKey
    let onCapture: (KeyboardKey) -> Void

    func makeNSView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onCapture = onCapture
        view.key = key
        return view
    }

    func updateNSView(_ nsView: KeyCaptureView, context: Context) {
        nsView.key = key
        nsView.onCapture = onCapture
    }
}

@MainActor
final class KeyCaptureView: NSView {
    var onCapture: ((KeyboardKey) -> Void)?
    var key = KeyboardKey(usage: 0) { didSet { refreshLabel() } }
    private let label = NSTextField(labelWithString: "")
    private var monitor: Any?
    private var isCapturing = false { didSet { refreshLabel(); needsDisplay = true } }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 5
        label.alignment = .center
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
        ])
        refreshLabel()
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
        (isCapturing ? NSColor.controlAccentColor.withAlphaComponent(0.15) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isCapturing ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.lineWidth = isCapturing ? 2 : 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startCapturing()
    }

    override func becomeFirstResponder() -> Bool {
        startCapturing()
        return true
    }

    override func resignFirstResponder() -> Bool {
        stopCapturing()
        return true
    }

    private func startCapturing() {
        guard monitor == nil else { return }
        isCapturing = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
    }

    private func stopCapturing() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isCapturing = false
    }

    /// Returns true when the event was consumed.
    private func handle(_ event: NSEvent) -> Bool {
        if event.keyCode == 0x35 { // Escape cancels
            window?.makeFirstResponder(nil)
            return true
        }
        guard let usage = KeyCodeMap.hidUsage(forKeyCode: event.keyCode), !KeyCodeMap.isModifier(keyCode: event.keyCode) else {
            NSSound.beep()
            return true
        }
        let modifiers = KeyCodeMap.modifiers(fromFlags: event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
        key = KeyboardKey(usage: usage, modifiers: modifiers)
        onCapture?(key)
        window?.makeFirstResponder(nil)
        return true
    }

    private func refreshLabel() {
        label.stringValue = isCapturing ? "Press a key…" : (key.usage == 0 ? "Click to set" : HIDKeyboardUsage.describe(key))
        label.textColor = isCapturing ? .controlAccentColor : .labelColor
    }
}
