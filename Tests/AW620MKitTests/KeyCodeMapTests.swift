import Testing

@testable import AW620MKit

@Suite struct KeyCodeMapTests {
    static let pairs: [(keyCode: UInt16, usage: UInt8, name: String)] = [
        (0x00, 0x04, "A"), (0x0B, 0x05, "B"), (0x08, 0x06, "C"), (0x12, 0x1E, "1"), (0x1D, 0x27, "0"),
        (0x24, 0x28, "Return"), (0x31, 0x2C, "Space"), (0x35, 0x29, "Escape"), (0x33, 0x2A, "Backspace"),
        (0x30, 0x2B, "Tab"), (0x7A, 0x3A, "F1"), (0x6F, 0x45, "F12"), (0x69, 0x68, "F13"), (0x5A, 0x6F, "F20"),
        (0x7B, 0x50, "←"), (0x7E, 0x52, "↑"), (0x73, 0x4A, "Home"), (0x75, 0x4C, "Forward Delete"),
        (0x37, 0xE3, "Command"), (0x3C, 0xE5, "Right Shift"), (0x52, 0x62, "Keypad 0"), (0x4C, 0x58, "Keypad Enter"),
    ]

    @Test(arguments: pairs.map(\.keyCode))
    func mapsKnownKeys(keyCode: UInt16) throws {
        let pair = try #require(Self.pairs.first { $0.keyCode == keyCode })
        #expect(KeyCodeMap.hidUsage(forKeyCode: keyCode) == pair.usage)
        #expect(HIDKeyboardUsage.name(for: pair.usage) == pair.name)
    }

    @Test func tableHasNoDuplicateUsages() {
        let usages = KeyCodeMap.hidUsageByKeyCode.values
        #expect(Set(usages).count == usages.count)
        #expect(KeyCodeMap.hidUsageByKeyCode.count >= 110)
    }

    @Test func modifiersFromFlags() {
        let flags: UInt = (1 << 17) | (1 << 20)
        #expect(KeyCodeMap.modifiers(fromFlags: flags) == [.leftShift, .leftCommand])
        #expect(KeyCodeMap.isModifier(keyCode: 0x38))
        #expect(!KeyCodeMap.isModifier(keyCode: 0x00))
    }

    @Test func describesCombos() {
        let key = KeyboardKey(usage: 0x68, modifiers: [.leftCommand, .leftShift])
        #expect(HIDKeyboardUsage.describe(key) == "⇧⌘F13")
    }
}
