/// Names for HID keyboard/keypad usages (usage page 0x07), for display in the buttons UI.
public enum HIDKeyboardUsage {
    public static let names: [UInt8: String] = {
        var table: [UInt8: String] = [:]
        for (index, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() {
            table[UInt8(0x04 + index)] = String(letter).uppercased()
        }
        for digit in 1...9 { table[UInt8(0x1D + digit)] = "\(digit)" }
        table[0x27] = "0"
        let named: [UInt8: String] = [
            0x28: "Return", 0x29: "Escape", 0x2A: "Backspace", 0x2B: "Tab", 0x2C: "Space",
            0x2D: "-", 0x2E: "=", 0x2F: "[", 0x30: "]", 0x31: "\\", 0x33: ";", 0x34: "'",
            0x35: "`", 0x36: ",", 0x37: ".", 0x38: "/", 0x39: "Caps Lock",
            0x46: "Print Screen", 0x47: "Scroll Lock", 0x48: "Pause", 0x49: "Insert", 0x4A: "Home",
            0x4B: "Page Up", 0x4C: "Forward Delete", 0x4D: "End", 0x4E: "Page Down",
            0x4F: "→", 0x50: "←", 0x51: "↓", 0x52: "↑", 0x53: "Clear", 0x54: "Keypad /",
            0x55: "Keypad *", 0x56: "Keypad -", 0x57: "Keypad +", 0x58: "Keypad Enter",
            0x62: "Keypad 0", 0x63: "Keypad .", 0x64: "§", 0x65: "Menu", 0x67: "Keypad =",
            0x75: "Help", 0x85: "Keypad ,", 0x87: "_ (JIS)", 0x89: "¥ (JIS)", 0x90: "Kana", 0x91: "Eisu",
            0xE0: "Control", 0xE1: "Shift", 0xE2: "Option", 0xE3: "Command",
            0xE4: "Right Control", 0xE5: "Right Shift", 0xE6: "Right Option", 0xE7: "Right Command",
        ]
        table.merge(named) { _, new in new }
        for f in 1...12 { table[UInt8(0x39 + f)] = "F\(f)" }
        for f in 13...24 { table[UInt8(0x68 + f - 13)] = "F\(f)" }
        for k in 1...9 { table[UInt8(0x58 + k)] = "Keypad \(k)" }
        return table
    }()

    public static func name(for usage: UInt8) -> String {
        names[usage] ?? String(format: "Usage 0x%02X", usage)
    }

    /// The symbols of a shortcut in the order macOS shows them: "⌃", "⌥", "⇧", "⌘", then the key.
    public static func symbols(of key: KeyboardKey) -> [String] {
        let modifiers: [(HIDModifiers, String)] = [
            ([.leftControl, .rightControl], "⌃"), ([.leftAlt, .rightAlt], "⌥"),
            ([.leftShift, .rightShift], "⇧"), ([.leftCommand, .rightCommand], "⌘"),
        ]
        return modifiers.filter { !key.modifiers.isDisjoint(with: $0.0) }.map(\.1) + [name(for: key.usage)]
    }

    public static func describe(_ key: KeyboardKey) -> String {
        symbols(of: key).joined()
    }
}
