import AW620MKit
import Observation

enum SettingsTab: String, CaseIterable, Identifiable {
    case dpi, lighting, buttons, apps, device, general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dpi: "DPI"
        case .lighting: "Lighting"
        case .buttons: "Buttons"
        case .apps: "Apps"
        case .device: "Mouse"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .dpi: "gauge.with.dots.needle.67percent"
        case .lighting: "rays"
        case .buttons: "cursorarrow.click.2"
        case .apps: "square.grid.2x2"
        case .device: "computermouse"
        case .general: "gearshape"
        }
    }
}

/// What is selected in the settings window. The drawing of the mouse and the panel next to it share
/// it: a click on the drawing selects in the panel, and the other way around.
@MainActor @Observable
final class EditorSelection {
    var tab: SettingsTab = .dpi
    /// The zone whose light is edited; nil edits all three at once.
    var zone: LightingZone?
    var button: ButtonID = .side2
    /// False while the window is closed, minimized or covered. The drawing then stops moving.
    var isWindowVisible = false

    var zones: [LightingZone] { zone.map { [$0] } ?? LightingZone.allCases }

    func selectTab(offset: Int) {
        let tabs = SettingsTab.allCases
        let index = tabs.firstIndex(of: tab) ?? 0
        tab = tabs[(index + offset + tabs.count) % tabs.count]
    }
}
