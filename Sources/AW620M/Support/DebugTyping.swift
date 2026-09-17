import AppKit

/// Development aid for the demo: types text into the first DPI field of the settings window, one
/// character at a time, the way a keyboard does. A script can then take a snapshot and check what
/// the field shows while the user is still typing.
@MainActor
enum DebugTyping {
    /// `--type-dpi 1850` types the text. `--then-return` presses Return after it; `--then-tab`
    /// presses Tab, which moves the focus to the next field.
    static func runIfRequested(after delay: Duration = .seconds(2.5)) {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--type-dpi"), arguments.count > index + 1 else { return }
        let text = arguments[index + 1]
        let pressesReturn = arguments.contains("--then-return")
        let pressesTab = arguments.contains("--then-tab")
        Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard let window = NSApp.windows.first(where: { $0.title == "AW620M Settings" }),
                  let field = firstNumberField(in: window.contentView) else { return }
            window.makeFirstResponder(field)
            guard let editor = window.fieldEditor(false, for: field) as? NSTextView else { return }
            editor.selectAll(nil)
            for character in text {
                editor.insertText(String(character), replacementRange: editor.selectedRange())
                try? await Task.sleep(for: .milliseconds(150))
            }
            if pressesReturn {
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            }
            if pressesTab {
                editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
            }
        }
    }

    private static func firstNumberField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable, Int(field.stringValue.filter(\.isNumber)) != nil {
            return field
        }
        for subview in view.subviews {
            if let found = firstNumberField(in: subview) { return found }
        }
        return nil
    }
}
