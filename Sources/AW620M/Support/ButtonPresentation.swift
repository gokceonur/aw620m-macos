import AW620MKit

extension ButtonID {
    /// The label for tight places; `label` in the kit is the full name.
    var shortLabel: String {
        switch self {
        case .left: "Left button"
        case .right: "Right button"
        case .wheel: "Wheel click"
        case .side1: "Rear side button"
        case .side2: "Front side button"
        case .dpiUp: "DPI button, front"
        case .dpiDown: "DPI button, rear"
        case .extra1, .extra2, .extra3: label
        }
    }

    /// What the button does while nothing is assigned to it.
    var factoryAction: ButtonAction {
        switch self {
        case .left: .mouse(.leftClick)
        case .right: .mouse(.rightClick)
        case .wheel: .mouse(.middleClick)
        case .side1: .mouse(.back)
        case .side2: .mouse(.forward)
        case .dpiUp: .dpiUp
        case .dpiDown: .dpiDown
        case .extra1, .extra2, .extra3: .disabled
        }
    }

    var factoryFunction: String { factoryAction.label }

    /// The button for a number of `NSEvent.buttonNumber`, as long as it has its factory function.
    init?(eventButtonNumber number: Int) {
        switch number {
        case 2: self = .wheel
        case 3: self = .side1
        case 4: self = .side2
        default: return nil
        }
    }
}

/// The groups of the Buttons tab.
enum ButtonCategory: String, CaseIterable {
    case mouse = "Mouse"
    case keyboard = "Keyboard"
    case media = "Media"
    case profiles = "Profiles"

    /// Where the user finds this action.
    init(_ action: ButtonAction?) {
        switch action {
        case .keyboard: self = .keyboard
        case .media: self = .media
        case .cycleProfile, .previousProfile: self = .profiles
        default: self = .mouse
        }
    }
}

extension ButtonAction {
    func title(for button: ButtonID) -> String {
        switch self {
        case .factoryDefault: button.factoryFunction
        case .keyboard(let key): KeyPreset.name(of: key) ?? HIDKeyboardUsage.describe(key)
        case .sniper: "Sniper"
        default: label
        }
    }

    var symbol: String {
        switch self {
        case .factoryDefault: "arrow.uturn.backward"
        case .disabled: "nosign"
        case .mouse(let function):
            switch function {
            case .leftClick: "cursorarrow.click"
            case .rightClick: "contextualmenu.and.cursorarrow"
            case .middleClick: "scroll"
            case .back: "chevron.backward"
            case .forward: "chevron.forward"
            }
        case .dpiUp: "hare"
        case .dpiDown: "tortoise"
        case .sniper: "scope"
        case .cycleProfile: "forward.end"
        case .previousProfile: "backward.end"
        case .fn1, .fn2: "fn"
        case .keyboard(let key): KeyPreset.preset(of: key)?.symbol ?? "keyboard"
        case .media(let key):
            switch key {
            case .playPause: "playpause.fill"
            case .nextTrack: "forward.fill"
            case .previousTrack: "backward.fill"
            case .volumeUp: "speaker.wave.3.fill"
            case .volumeDown: "speaker.wave.1.fill"
            case .mute: "speaker.slash.fill"
            }
        }
    }
}

extension DeviceState {
    func actionTitle(of button: ButtonID) -> String {
        action(of: button)?.title(for: button) ?? "Unknown macro"
    }

    /// What the button does, as a symbol. A button without an assignment shows its factory function.
    func actionSymbol(of button: ButtonID) -> String {
        switch action(of: button) {
        case .factoryDefault: button.factoryAction.symbol
        case let action?: action.symbol
        case nil: "questionmark"
        }
    }
}

/// Common macOS shortcuts, so that nobody has to record them. The usages name key positions of a
/// US keyboard; these letters sit in the same place on every QWERTY layout.
struct KeyPreset: Identifiable {
    struct Group: Identifiable {
        let title: String
        let presets: [KeyPreset]
        var id: String { title }
    }

    let name: String
    let symbol: String
    let key: KeyboardKey

    var id: String { name }

    private init(_ name: String, _ symbol: String, _ usage: UInt8, _ modifiers: HIDModifiers = []) {
        self.name = name
        self.symbol = symbol
        key = KeyboardKey(usage: usage, modifiers: modifiers)
    }

    static let groups: [Group] = [
        Group(
            title: "Editing",
            presets: [
                KeyPreset("Copy", "doc.on.doc", 0x06, .leftCommand),
                KeyPreset("Paste", "doc.on.clipboard", 0x19, .leftCommand),
                KeyPreset("Cut", "scissors", 0x1B, .leftCommand),
                KeyPreset("Select all", "selection.pin.in.out", 0x04, .leftCommand),
                KeyPreset("Undo", "arrow.uturn.left", 0x1D, .leftCommand),
                KeyPreset("Redo", "arrow.uturn.right", 0x1D, [.leftShift, .leftCommand]),
            ]),
        Group(
            title: "Windows and tabs",
            presets: [
                KeyPreset("New tab", "plus.square.on.square", 0x17, .leftCommand),
                KeyPreset("Reopen tab", "arrow.uturn.up.square", 0x17, [.leftShift, .leftCommand]),
                KeyPreset("Close", "xmark.square", 0x1A, .leftCommand),
                KeyPreset("Minimize", "minus.square", 0x10, .leftCommand),
                KeyPreset("Hide app", "eye.slash", 0x0B, .leftCommand),
                KeyPreset("Full screen", "arrow.up.left.and.arrow.down.right", 0x09, [.leftControl, .leftCommand]),
            ]),
        Group(
            title: "macOS",
            presets: [
                KeyPreset("Mission Control", "rectangle.3.group", 0x52, .leftControl),
                KeyPreset("App windows", "macwindow.on.rectangle", 0x51, .leftControl),
                KeyPreset("Space left", "arrow.left.square", 0x50, .leftControl),
                KeyPreset("Space right", "arrow.right.square", 0x4F, .leftControl),
                KeyPreset("Last app", "arrow.left.arrow.right.square", 0x2B, .leftCommand),
                KeyPreset("Spotlight", "magnifyingglass", 0x2C, .leftCommand),
                KeyPreset("Screenshot", "camera.viewfinder", 0x21, [.leftShift, .leftCommand]),
                KeyPreset("Lock screen", "lock", 0x14, [.leftControl, .leftCommand]),
            ]),
        Group(
            title: "Free keys, for shortcuts in other apps",
            presets: [
                // Not F14 and F15: macOS uses them for the brightness of the display.
                KeyPreset("F13", "keyboard", 0x68), KeyPreset("F16", "keyboard", 0x6B),
                KeyPreset("F17", "keyboard", 0x6C), KeyPreset("F18", "keyboard", 0x6D),
            ]),
    ]

    static func preset(of key: KeyboardKey) -> KeyPreset? {
        groups.lazy.flatMap(\.presets).first { $0.key == key }
    }

    static func name(of key: KeyboardKey) -> String? { preset(of: key)?.name }
}
