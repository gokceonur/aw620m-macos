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
    var factoryFunction: String {
        switch self {
        case .left: "Left click"
        case .right: "Right click"
        case .wheel: "Middle click"
        case .side1: "Back"
        case .side2: "Forward"
        case .dpiUp: "DPI up"
        case .dpiDown: "DPI down"
        case .extra1, .extra2, .extra3: "None"
        }
    }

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
        case .keyboard(let key): KeyPreset.all.first { $0.key == key }?.symbol ?? "keyboard"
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

/// Common macOS shortcuts, so that nobody has to record them. The usages name key positions of a
/// US keyboard; these letters sit in the same place on every QWERTY layout.
struct KeyPreset: Identifiable {
    let name: String
    let symbol: String
    let key: KeyboardKey

    var id: String { name }

    static let all: [KeyPreset] = [
        KeyPreset(name: "Copy", symbol: "doc.on.doc", key: KeyboardKey(usage: 0x06, modifiers: .leftCommand)),
        KeyPreset(name: "Paste", symbol: "doc.on.clipboard", key: KeyboardKey(usage: 0x19, modifiers: .leftCommand)),
        KeyPreset(name: "Undo", symbol: "arrow.uturn.left", key: KeyboardKey(usage: 0x1D, modifiers: .leftCommand)),
        KeyPreset(name: "Close", symbol: "xmark.square", key: KeyboardKey(usage: 0x1A, modifiers: .leftCommand)),
        KeyPreset(name: "Mission Control", symbol: "rectangle.3.group", key: KeyboardKey(usage: 0x52, modifiers: .leftControl)),
        KeyPreset(name: "Screenshot", symbol: "camera.viewfinder", key: KeyboardKey(usage: 0x21, modifiers: [.leftCommand, .leftShift])),
    ]

    static func name(of key: KeyboardKey) -> String? {
        all.first { $0.key == key }?.name
    }
}
