import SwiftUI

struct MenuBarLabel: View {
    let state: DeviceState

    var body: some View {
        switch state.connection {
        case .linked:
            Label {
                Text(state.batteryPercent.map { "\($0)%" } ?? "…")
            } icon: {
                Image(systemName: BatterySymbol.name(percent: state.batteryPercent, charging: state.isCharging))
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
}
