import Foundation

/// Physical button IDs as the firmware numbers them (`MouseButtonNames` in AWCC). §9.
public enum ButtonID: UInt8, Sendable, CaseIterable, Codable, Hashable {
    case left = 1
    case right = 2
    case wheel = 3
    case side1 = 4
    case side2 = 5
    case extra1 = 6
    case extra2 = 7
    case extra3 = 8
    case dpiUp = 9
    case dpiDown = 10

    public var label: String {
        switch self {
        case .left: "Left button"
        case .right: "Right button"
        case .wheel: "Wheel click"
        case .side1: "Side button 1 (back)"
        case .side2: "Side button 2 (forward)"
        case .extra1: "Extra button 1"
        case .extra2: "Extra button 2"
        case .extra3: "Extra button 3"
        case .dpiUp: "DPI up"
        case .dpiDown: "DPI down"
        }
    }

    /// Buttons the app lets the user reassign. The left button is never remapped (§9).
    /// The AW620M has seven buttons; `c0 02` reports IDs 6…8 as absent (verified).
    public static let assignable: [ButtonID] = [.right, .wheel, .side1, .side2, .dpiUp, .dpiDown]
}

/// Function codes of the `40 1a` command (`MouseButtonFunction` in AWCC). §9.
public enum ButtonFunctionCode {
    public static let disabled: UInt8 = 0
    /// 1…40 select a macro slot directly; 41 is AWCC's "macro" marker.
    public static let macroSlotMax: UInt8 = 40
    public static let redefinedKey: UInt8 = 64
    public static let changeProfile: UInt8 = 65
    public static let dpiUp: UInt8 = 66
    public static let dpiDown: UInt8 = 67
    public static let sniper: UInt8 = 68
    public static let fn1: UInt8 = 69
    public static let fn2: UInt8 = 70
    public static let factoryDefault: UInt8 = 255
}

/// Mouse functions reachable through `redefinedKey` (`redefinedKeyCode_1` 1…5). §9.
public enum MouseFunction: UInt8, Sendable, CaseIterable, Codable {
    case leftClick = 1
    case rightClick = 2
    case middleClick = 3
    case back = 4
    case forward = 5

    public var label: String {
        switch self {
        case .leftClick: "Left click"
        case .rightClick: "Right click"
        case .middleClick: "Middle click"
        case .back: "Back"
        case .forward: "Forward"
        }
    }
}

/// HID keyboard modifier bitmap used in macro actions (`ModifierBitMap` in AWCC).
public struct HIDModifiers: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let leftControl = HIDModifiers(rawValue: 0x01)
    public static let leftShift = HIDModifiers(rawValue: 0x02)
    public static let leftAlt = HIDModifiers(rawValue: 0x04)
    public static let leftCommand = HIDModifiers(rawValue: 0x08)
    public static let rightControl = HIDModifiers(rawValue: 0x10)
    public static let rightShift = HIDModifiers(rawValue: 0x20)
    public static let rightAlt = HIDModifiers(rawValue: 0x40)
    public static let rightCommand = HIDModifiers(rawValue: 0x80)
}

/// A keyboard key as a HID usage (page 0x07) plus modifiers.
public struct KeyboardKey: Sendable, Hashable, Codable {
    public var usage: UInt8
    public var modifiers: HIDModifiers

    public init(usage: UInt8, modifiers: HIDModifiers = []) {
        self.usage = usage
        self.modifiers = modifiers
    }
}

/// Media keys: usages of the HID consumer page (0x0C). §9.
///
/// The mouse sends them itself, on the consumer control collection of its keyboard interface
/// (report ID 2, one 16-bit usage, range 0…0x2FF), so they work without this app.
public enum MediaKey: String, Sendable, CaseIterable, Codable {
    case playPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
    case mute

    /// HID Usage Tables, consumer page.
    public var usage: UInt16 {
        switch self {
        case .playPause: 0x00CD
        case .nextTrack: 0x00B5
        case .previousTrack: 0x00B6
        case .volumeUp: 0x00E9
        case .volumeDown: 0x00EA
        case .mute: 0x00E2
        }
    }

    public var label: String {
        switch self {
        case .playPause: "Play / Pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        }
    }
}

/// What a button does. Encoded by `ButtonAction.commands(for:profile:)`.
public enum ButtonAction: Sendable, Hashable {
    case factoryDefault
    case disabled
    case mouse(MouseFunction)
    case dpiUp
    case dpiDown
    case sniper
    /// "Next profile": the firmware's own function (code 65). It works without this app.
    case cycleProfile
    /// "Previous profile": the firmware has no such function. The button is written as disabled,
    /// the mouse then reports each press (`c0 07`), and the app switches the profile. It works only
    /// while the app runs. See `isHandledByApp`.
    case previousProfile
    case fn1
    case fn2
    /// A key press, stored in a macro slot. Each (profile, button) pair owns one slot, see
    /// `ButtonAction.macroSlot(profile:button:)`.
    case keyboard(KeyboardKey)
    /// A media key, stored in the same macro slot as a consumer-page action.
    case media(MediaKey)

    public var label: String {
        switch self {
        case .factoryDefault: "Default"
        case .disabled: "Disabled"
        case .mouse(let function): function.label
        case .dpiUp: "DPI up"
        case .dpiDown: "DPI down"
        case .sniper: "Sniper (hold)"
        case .cycleProfile: "Next profile"
        case .previousProfile: "Previous profile"
        case .fn1: "Fn 1"
        case .fn2: "Fn 2"
        case .keyboard(let key): String(format: "Key 0x%02X%@", key.usage, key.modifiers.isEmpty ? "" : " + modifiers")
        case .media(let key): key.label
        }
    }

    /// True when the mouse only reports the press and this app carries out the action.
    /// On the wire such a button is `disabled` (function code 0), which is how the Windows software
    /// runs its own host-side actions (`SettingsDevice.getKeyActionCallbackHid`).
    public var isHandledByApp: Bool {
        switch self {
        case .previousProfile: true
        default: false
        }
    }

    /// The packets that assign this action to `button` of onboard profile `profile`, excluding
    /// profile selection and save.
    public func commands(for button: ButtonID, profile: Int = 1) -> [Command] {
        switch self {
        case .factoryDefault:
            return [.setButton(button, function: ButtonFunctionCode.factoryDefault, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .disabled:
            return [.setButton(button, function: ButtonFunctionCode.disabled, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .mouse(let function):
            return [.setButton(button, function: ButtonFunctionCode.redefinedKey, repeatMode: 0, redefinedType: 0, key1: function.rawValue, key2: 0)]
        case .dpiUp:
            return [.setButton(button, function: ButtonFunctionCode.dpiUp, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .dpiDown:
            return [.setButton(button, function: ButtonFunctionCode.dpiDown, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .sniper:
            return [.setButton(button, function: ButtonFunctionCode.sniper, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .cycleProfile:
            return [.setButton(button, function: ButtonFunctionCode.changeProfile, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .previousProfile:
            return [.setButton(button, function: ButtonFunctionCode.disabled, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .fn1:
            return [.setButton(button, function: ButtonFunctionCode.fn1, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .fn2:
            return [.setButton(button, function: ButtonFunctionCode.fn2, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)]
        case .keyboard(let key):
            let slot = ButtonAction.macroSlot(profile: profile, button: button)
            return [
                .writeMacroRow(slot: slot, page: 0, actions: ButtonAction.macroActions(for: key)),
                .setButton(button, function: slot, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0),
            ]
        case .media(let key):
            let slot = ButtonAction.macroSlot(profile: profile, button: button)
            return [
                .writeMacroRow(slot: slot, page: 0, actions: ButtonAction.macroActions(for: key)),
                .setButton(button, function: slot, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0),
            ]
        }
    }

    /// The macro slot the assignment writes, for the save packet (0 = none).
    public func macroSlot(for button: ButtonID, profile: Int = 1) -> UInt8 {
        switch self {
        case .keyboard, .media: ButtonAction.macroSlot(profile: profile, button: button)
        default: 0
        }
    }

    /// The buttons the AW620M has, in the order used to number macro slots (§9).
    public static let physicalButtons: [ButtonID] = [.left, .right, .wheel, .side1, .side2, .dpiUp, .dpiDown]

    /// The macro slot (1…35 of 40) that holds the key of `button` in `profile`.
    ///
    /// Function codes 1…40 point into one macro table. It is not known whether the firmware keeps
    /// one table per profile, so every (profile, button) pair gets its own slot: two profiles can
    /// then put different keys on the same button in both cases. Profile 0 shares profile 1's slots.
    public static func macroSlot(profile: Int, button: ButtonID) -> UInt8 {
        let ordinal = physicalButtons.firstIndex(of: button) ?? 0
        let profileOffset = (ProfileLibrary.slot(forDeviceProfile: profile) - 1) * physicalButtons.count
        return UInt8(profileOffset + ordinal + 1)
    }

    /// Windows builds "press key, release key, 250 ms" for a keystroke remap (`MacroDevice`).
    public static func macroActions(for key: KeyboardKey) -> [MacroAction] {
        let press = MacroAction.keyboard(modifiers: key.modifiers.rawValue, usage1: key.usage)
        let release = MacroAction.keyboard(modifiers: 0, usage1: 0, delay: 250)
        return [MacroAction.header(actionCount: 2), press, release]
    }

    /// The same shape for a media key: "press usage, release, 250 ms" as consumer actions.
    public static func macroActions(for key: MediaKey) -> [MacroAction] {
        let press = MacroAction.consumer(usage: key.usage)
        let release = MacroAction.consumer(usage: 0, delay: 250)
        return [MacroAction.header(actionCount: 2), press, release]
    }

    /// Decodes a function code from the `c0 02` map into the closest action; nil when the code
    /// means a macro slot or something this app does not model.
    public static func from(functionCode code: UInt8, redefinedKey: UInt8 = 0) -> ButtonAction? {
        switch code {
        case ButtonFunctionCode.factoryDefault: return .factoryDefault
        case ButtonFunctionCode.disabled: return .disabled
        case ButtonFunctionCode.redefinedKey: return MouseFunction(rawValue: redefinedKey).map { .mouse($0) }
        case ButtonFunctionCode.dpiUp: return .dpiUp
        case ButtonFunctionCode.dpiDown: return .dpiDown
        case ButtonFunctionCode.sniper: return .sniper
        case ButtonFunctionCode.changeProfile: return .cycleProfile
        case ButtonFunctionCode.fn1: return .fn1
        case ButtonFunctionCode.fn2: return .fn2
        default: return nil
        }
    }
}

extension ButtonAction: Codable {
    private enum CodingKeys: String, CodingKey { case type, function, usage, modifiers, media }
    private enum Kind: String, Codable {
        case factoryDefault, disabled, mouse, dpiUp, dpiDown, sniper, cycleProfile, previousProfile, fn1, fn2, keyboard, media
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .factoryDefault: self = .factoryDefault
        case .disabled: self = .disabled
        case .mouse: self = .mouse(try container.decode(MouseFunction.self, forKey: .function))
        case .dpiUp: self = .dpiUp
        case .dpiDown: self = .dpiDown
        case .sniper: self = .sniper
        case .cycleProfile: self = .cycleProfile
        case .previousProfile: self = .previousProfile
        case .fn1: self = .fn1
        case .fn2: self = .fn2
        case .keyboard:
            let usage = try container.decode(UInt8.self, forKey: .usage)
            let modifiers = try container.decodeIfPresent(UInt8.self, forKey: .modifiers) ?? 0
            self = .keyboard(KeyboardKey(usage: usage, modifiers: HIDModifiers(rawValue: modifiers)))
        case .media: self = .media(try container.decode(MediaKey.self, forKey: .media))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .factoryDefault: try container.encode(Kind.factoryDefault, forKey: .type)
        case .disabled: try container.encode(Kind.disabled, forKey: .type)
        case .mouse(let function):
            try container.encode(Kind.mouse, forKey: .type)
            try container.encode(function, forKey: .function)
        case .dpiUp: try container.encode(Kind.dpiUp, forKey: .type)
        case .dpiDown: try container.encode(Kind.dpiDown, forKey: .type)
        case .sniper: try container.encode(Kind.sniper, forKey: .type)
        case .cycleProfile: try container.encode(Kind.cycleProfile, forKey: .type)
        case .previousProfile: try container.encode(Kind.previousProfile, forKey: .type)
        case .fn1: try container.encode(Kind.fn1, forKey: .type)
        case .fn2: try container.encode(Kind.fn2, forKey: .type)
        case .keyboard(let key):
            try container.encode(Kind.keyboard, forKey: .type)
            try container.encode(key.usage, forKey: .usage)
            try container.encode(key.modifiers.rawValue, forKey: .modifiers)
        case .media(let key):
            try container.encode(Kind.media, forKey: .type)
            try container.encode(key, forKey: .media)
        }
    }
}
