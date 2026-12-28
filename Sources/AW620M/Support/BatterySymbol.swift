import Foundation

/// SF Symbol names for the menu bar label and the battery row of the popover.
enum BatterySymbol {
    static func name(percent: Int?, charging: Bool) -> String {
        guard let percent else { return "battery.0percent" }
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    /// Time to charge: the level of the first warning.
    static func isLow(percent: Int, charging: Bool) -> Bool { percent <= 20 && !charging }

    /// Mouse linked: filled mouse glyph, shown next to the battery percentage.
    static let linked = "computermouse.fill"
    /// Dongle present, mouse off or asleep: outlined mouse glyph.
    static let dongleOnly = "computermouse"
    /// Nothing plugged in.
    static let noDongle = "cable.connector.slash"
    static let permission = "exclamationmark.triangle"
}
