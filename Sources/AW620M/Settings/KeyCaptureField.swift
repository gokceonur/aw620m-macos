import AW620MKit
import AppKit
import SwiftUI

/// A control that records the next key press as a HID usage plus modifiers.
/// Click it (or focus it and press Space), then press a key; Escape cancels. Uses a local event
/// monitor, which needs no extra permission.
struct KeyCaptureField: NSViewRepresentable {
    let key: KeyboardKey
    let onCapture: (KeyboardKey) -> Void
    @Environment(\.lightAccent) private var accent

    func makeNSView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: KeyCaptureView, context: Context) {
        update(nsView)
    }

    private func update(_ view: KeyCaptureView) {
        view.accent = NSColor(Color(accent))
        view.key = key
        view.onCapture = onCapture
    }
}

@MainActor
final class KeyCaptureView: NSView {
    var onCapture: ((KeyboardKey) -> Void)?
    var key = KeyboardKey(usage: 0) { didSet { refreshLabel() } }
    var accent = NSColor.controlAccentColor { didSet { refreshLabel(); needsDisplay = true } }
    private let label = NSTextField(labelWithString: "")
    private var monitor: Any?
    private var isCapturing = false { didSet { refreshLabel(); needsDisplay = true } }
    private static let cornerRadius = Radius.tile

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.alignment = .center
        label.font = .preferredFont(forTextStyle: .body)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 4),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityEnabled(true)
        refreshLabel()
    }

    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), xRadius: Self.cornerRadius, yRadius: Self.cornerRadius)
        (isCapturing ? accent.withAlphaComponent(0.2) : NSColor.labelColor.withAlphaComponent(0.055)).setFill()
        path.fill()
        // The dashed border says "put something in here"; it turns solid while the field listens.
        (isCapturing ? accent : NSColor.labelColor.withAlphaComponent(0.28)).setStroke()
        path.lineWidth = isCapturing ? 1.5 : 1
        if !isCapturing { path.setLineDash([4, 3], count: 2, phase: 0) }
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        startCapturing()
    }

    /// Focus alone does not record: the window gives the focus to this view when it opens, and the
    /// next key press would become the assignment of a button.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 0x31 { // Space
            startCapturing()
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        window?.makeFirstResponder(self)
        startCapturing()
        return true
    }

    override func resignFirstResponder() -> Bool {
        stopCapturing()
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { stopCapturing() }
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
        label.stringValue = isCapturing ? "Press a key, or Escape to cancel" : (key.usage == 0 ? "Record a key or shortcut" : "\(HIDKeyboardUsage.symbols(of: key).joined(separator: " "))   ·   click to change")
        label.textColor = isCapturing ? accent : .labelColor
        setAccessibilityLabel("Keyboard key: \(label.stringValue)")
    }
}
