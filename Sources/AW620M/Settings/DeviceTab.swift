import AW620MKit
import SwiftUI

struct DeviceTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Form {
            Section("Device") {
                LabeledContent("Product", value: state.deviceInfo?.product ?? "—")
                LabeledContent("Manufacturer", value: state.deviceInfo?.manufacturer ?? "—")
                LabeledContent("USB ID", value: usbID)
                LabeledContent("Hardware revision", value: state.deviceInfo?.versionString ?? "—")
                LabeledContent("Serial", value: state.deviceInfo?.serialNumber ?? "—")
            }
            Section("Connection") {
                LabeledContent("State", value: state.connectionDescription)
                LabeledContent("Battery", value: state.batteryPercent.map { "\($0)%\(state.isCharging ? " (charging)" : "")" } ?? "—")
                LabeledContent("Last status") {
                    if let date = state.lastStatusDate {
                        Text(date, style: .time)
                    } else {
                        Text("—")
                    }
                }
                HStack {
                    Button("Reconnect") { Task { await coordinator.reconnect() } }
                    Button("Refresh status") { Task { await coordinator.refreshStatus() } }
                        .disabled(!state.isAttached)
                }
            }
            Section("Permissions") {
                LabeledContent("Input Monitoring", value: permissionText)
                HStack {
                    Button("Open System Settings") { coordinator.openSystemSettings() }
                    Button("Request access") { coordinator.requestAccess() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var usbID: String {
        guard let info = state.deviceInfo else { return "—" }
        return String(format: "%04x:%04x", info.vendorID, info.productID)
    }

    private var permissionText: String {
        if state.isDemo { return "not needed (demo)" }
        switch state.permission {
        case .granted: return "granted"
        case .denied: return "denied"
        case .unknown: return "not asked yet"
        }
    }
}
