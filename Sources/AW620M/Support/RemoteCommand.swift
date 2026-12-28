import AW620MKit
import Foundation

/// What another program can ask for with a link, for example from Shortcuts, a Stream Deck or
/// `open aw620m://profile/2`.
///
/// Any program and any web page can open a link, so there are only commands that are harmless and
/// easy to take back: nothing here changes or deletes a setting.
enum RemoteCommand: Equatable {
    /// `aw620m://profile/1` … `/5`
    case selectProfile(Int)
    /// `aw620m://profile/next` and `aw620m://profile/previous`
    case stepProfile(Int)
    /// `aw620m://dpi/1` … `/5`
    case selectStage(Int)
    /// `aw620m://settings` or, for example, `aw620m://settings/lighting`
    case openSettings(SettingsTab?)

    static let scheme = "aw620m"

    init?(url: URL) {
        guard url.scheme?.lowercased() == RemoteCommand.scheme, let command = url.host()?.lowercased() else { return nil }
        let arguments = url.pathComponents.filter { $0 != "/" }.map { $0.lowercased() }
        guard arguments.count <= 1 else { return nil }
        let argument = arguments.first
        switch (command, argument) {
        case ("profile", "next"): self = .stepProfile(1)
        case ("profile", "previous"): self = .stepProfile(-1)
        case ("profile", let argument?):
            guard let slot = Int(argument), ProfileLibrary.slots.contains(slot) else { return nil }
            self = .selectProfile(slot)
        case ("dpi", let argument?):
            guard let stage = Int(argument), (1...DPIStages.count).contains(stage) else { return nil }
            self = .selectStage(stage - 1)
        case ("settings", nil): self = .openSettings(nil)
        case ("settings", let argument?):
            guard let tab = SettingsTab.allCases.first(where: { $0.rawValue == argument || $0.title.lowercased() == argument }) else { return nil }
            self = .openSettings(tab)
        default: return nil
        }
    }
}
