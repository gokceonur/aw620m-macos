import AW620MKit
import Observation

enum SettingsTab: String, CaseIterable, Identifiable {
    case dpi, lighting, buttons, apps, device

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dpi: "DPI"
        case .lighting: "Lighting"
        case .buttons: "Buttons"
        case .apps: "Apps"
        case .device: "Mouse"
        }
    }

    /// `--tab buttons` opens the window on that tab; used by scripts that take a snapshot.
    static var launchSelection: SettingsTab {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--tab"), arguments.count > index + 1 else { return .dpi }
        return SettingsTab(rawValue: arguments[index + 1]) ?? .dpi
    }
}

/// What is selected in the settings window. The drawing of the mouse and the panel next to it share
/// it: a click on the drawing selects in the panel, and the other way around.
@MainActor @Observable
final class EditorSelection {
    var tab = SettingsTab.launchSelection
    /// The zone whose light is edited; nil edits all three at once.
    var zone: LightingZone?
    var button: ButtonID = .side2
    /// False while the window is closed, minimized or covered. The drawing then stops moving.
    var isWindowVisible = true

    var zones: [LightingZone] { zone.map { [$0] } ?? LightingZone.allCases }
}
