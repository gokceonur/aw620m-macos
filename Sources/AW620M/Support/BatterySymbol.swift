import Foundation

/// SF Symbol names for the menu bar label.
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

    static let dongleOnly = "computermouse"
    static let noDongle = "computermouse.fill"
    static let permission = "exclamationmark.triangle"
}
