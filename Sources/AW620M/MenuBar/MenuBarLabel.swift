import SwiftUI

/// Menu bar item: a mouse glyph, followed by the battery percentage of the mouse while it is
/// linked. The glyph is a mouse, not a battery, so the item cannot be mistaken for the Mac's own
/// battery indicator.
struct MenuBarLabel: View {
    let state: DeviceState

    var body: some View {
        switch state.connection {
        case .linked:
            Label {
                Text(MenuBarLabel.batteryText(percent: state.batteryPercent, charging: state.isCharging))
            } icon: {
                Image(systemName: BatterySymbol.linked)
            }
            .labelStyle(.titleAndIcon)
        case .waitingForStatus, .dongleOnlyMouseOff:
            Image(systemName: BatterySymbol.dongleOnly)
        case .permissionDenied, .busyElsewhere, .error:
            Image(systemName: BatterySymbol.permission)
        case .noDongle:
            Image(systemName: BatterySymbol.noDongle)
        }
    }

    /// "76%", "76% ⚡︎" while charging, "…" until the first status report arrives.
    static func batteryText(percent: Int?, charging: Bool) -> String {
        guard let percent else { return "…" }
        // U+FE0E asks for the text form of the lightning sign, so it stays monochrome.
        return charging ? "\(percent)% \u{26A1}\u{FE0E}" : "\(percent)%"
    }
}
