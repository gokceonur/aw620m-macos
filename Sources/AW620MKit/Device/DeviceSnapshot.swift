import Foundation

/// Everything one read pass gets out of the mouse: the `c0 00` block and the `c0 02` button map.
public struct DeviceSnapshot: Sendable, Hashable {
    public var information: DeviceInformation
    /// DPI, polling rate and the buttons whose function code describes the action completely.
    /// `lighting` is empty: the mouse cannot report it (§8).
    public var settings: MouseSettings
    /// Function codes that need the stored settings to be understood: a macro slot (1…40) or
    /// `redefinedKey` (64), whose key byte the map does not carry.
    public var opaqueFunctionCodes: [ButtonID: UInt8]

    public init(information: DeviceInformation, settings: MouseSettings, opaqueFunctionCodes: [ButtonID: UInt8]) {
        self.information = information
        self.settings = settings
        self.opaqueFunctionCodes = opaqueFunctionCodes
    }

    /// The snapshot completed with what the app stored for the same profile.
    ///
    /// - A stored keyboard or media key is trusted when the button points at the macro slot the app
    ///   uses for that profile and button. A stored mouse function is trusted when the code is
    ///   `redefinedKey`. Any other opaque code leaves the button out, so a diff against the stored
    ///   settings writes it again.
    /// - A stored action that the app carries out (`ButtonAction.isHandledByApp`) is trusted when
    ///   the mouse reports the button as disabled, because that is what the app wrote for it.
    /// - Lighting comes from `stored` only when `lightingIsOnMouse` says the mouse already shows it.
    public func merged(with stored: MouseSettings?, lightingIsOnMouse: Bool) -> MouseSettings {
        var result = settings
        for (button, code) in opaqueFunctionCodes {
            guard let action = stored?.buttons[button] else { continue }
            switch action {
            case .keyboard where code == ButtonAction.macroSlot(profile: settings.profileIndex, button: button),
                 .media where code == ButtonAction.macroSlot(profile: settings.profileIndex, button: button):
                result.buttons[button] = action
            case .mouse where code == ButtonFunctionCode.redefinedKey:
                result.buttons[button] = action
            default:
                break
            }
        }
        for (button, action) in stored?.buttons ?? [:] where action.isHandledByApp && result.buttons[button] == .disabled {
            result.buttons[button] = action
        }
        result.lighting = lightingIsOnMouse ? (stored?.lighting ?? [:]) : [:]
        return result
    }
}

/// The result of `MouseDevice.activateProfile`.
public struct ProfileActivation: Sendable, Hashable {
    /// The `c0 00` block read after the writes.
    public var information: DeviceInformation
    /// What the mouse holds now. Store this as the profile's settings.
    public var settings: MouseSettings
    /// What had to be written, lighting excluded (lighting is always written).
    public var written: MouseSettings.Diff
}
