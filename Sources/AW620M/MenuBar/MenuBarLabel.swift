import AW620MKit
import SwiftUI

/// Menu bar item: a mouse glyph, followed by what the user wants to see there. The glyph is a mouse,
/// not a battery, so the item cannot be mistaken for the Mac's own battery indicator.
struct MenuBarLabel: View {
    let state: DeviceState

    var body: some View {
        switch state.connection {
        case .linked:
            if let text {
                Label {
                    Text(text)
                } icon: {
                    Image(systemName: BatterySymbol.linked)
                }
                .labelStyle(.titleAndIcon)
            } else {
                Image(systemName: BatterySymbol.linked).accessibilityLabel("Mouse connected")
            }
        case .waitingForStatus, .dongleOnlyMouseOff:
            Image(systemName: BatterySymbol.dongleOnly).accessibilityLabel(state.connectionDescription)
        case .permissionDenied, .busyElsewhere, .error:
            Image(systemName: BatterySymbol.permission).accessibilityLabel(state.connectionDescription)
        case .noDongle:
            Image(systemName: BatterySymbol.noDongle).accessibilityLabel(state.connectionDescription)
        }
    }

    private var text: String? {
        MenuBarLabel.text(for: state.preferences.menuBarItem, percent: state.batteryPercent, charging: state.isCharging, dpi: state.draft.dpi.activeValue)
    }

    /// "76%", "76% ⚡︎" while charging, "76% · 1600" with the DPI. Nil when only the symbol shows. A low
    /// battery always shows its level: that is the moment the number matters.
    static func text(for item: AppPreferences.MenuBarItem, percent: Int?, charging: Bool, dpi: Int) -> String? {
        // U+FE0E asks for the text form of the lightning sign, so it stays monochrome.
        let battery = percent.map { charging ? "\($0)% \u{26A1}\u{FE0E}" : "\($0)%" } ?? "…"
        switch item {
        case .symbol: return percent.map { BatterySymbol.isLow(percent: $0, charging: charging) } == true ? battery : nil
        case .battery: return battery
        case .batteryAndDPI: return "\(battery) · \(dpi)"
        }
    }
}
