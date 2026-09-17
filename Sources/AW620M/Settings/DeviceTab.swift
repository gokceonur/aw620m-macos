import AW620MKit
import SwiftUI

struct DeviceTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Device") {
                LabeledContent("Product", value: state.deviceInfo?.product ?? "—")
                LabeledContent("USB ID", value: usbID)
                LabeledContent("Serial", value: state.deviceInfo?.serialNumber ?? "—")
                LabeledContent("Firmware", value: state.deviceInformation?.firmwareVersion ?? "—")
                LabeledContent("Mouse RF firmware", value: state.deviceInformation?.rfMouseFirmwareVersion ?? "—")
                LabeledContent("Dongle RF firmware", value: state.deviceInformation?.rfDongleFirmwareVersion ?? "—")
                LabeledContent("Active profile", value: state.deviceInformation.map { "\(state.activeProfile.displayName) (onboard slot \($0.currentProfile))" } ?? "—")
            }
            Section("Connection") {
                LabeledContent("State", value: state.connectionDescription)
                LabeledContent("Battery", value: state.batteryPercent.map { "\($0)%\(state.isCharging ? " (charging)" : "")" } ?? "—")
                LabeledContent("Last status") {
                    if let date = state.lastStatusDate { Text(date, style: .time) } else { Text("—") }
                }
                LabeledContent("Last settings sync") {
                    if let date = state.lastSyncDate { Text(date, style: .time) } else { Text("—") }
                }
                HStack {
                    Button("Reconnect") { Task { await coordinator.reconnect() } }
                    Button("Refresh status") { Task { await coordinator.refreshStatus() } }
                        .disabled(!state.isAttached)
                    Button("Re-read settings") { Task { await coordinator.loadFromDevice() } }
                        .disabled(!state.isLinked)
                }
            }
            Section("Permissions") {
                LabeledContent("Input Monitoring", value: permissionText)
                HStack {
                    Button("Open System Settings") { coordinator.openSystemSettings() }
                    Button("Request access") { coordinator.requestAccess() }
                }
            }
            Section("App") {
                Toggle("Launch at login", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { coordinator.setLaunchAtLogin($0) }
                ))
                if let error = state.launchAtLoginError {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Danger zone") {
                Button("Reset mouse to factory defaults…", role: .destructive) { confirmReset = true }
                    .disabled(!state.isLinked)
                    .confirmationDialog(
                        "Reset the mouse to factory defaults?",
                        isPresented: $confirmReset,
                        titleVisibility: .visible
                    ) {
                        Button("Reset", role: .destructive) { Task { await coordinator.factoryReset() } }
                    } message: {
                        Text("All onboard profiles, DPI stages, lighting and button assignments on the mouse are erased. The five profiles in this app go back to their defaults; their names are kept.")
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
