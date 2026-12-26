import AW620MKit
import SwiftUI

struct DeviceTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var confirmReset = false
    @State private var showsDetails = false

    var body: some View {
        PanelScroll {
            battery
            PanelSection("App") {
                VStack(alignment: .leading, spacing: 10) {
                    preference("Show DPI and profile changes on screen", \.showsOverlay)
                    preference("Warn when the battery falls to 20% and 10%", \.warnsAboutLowBattery)
                    Toggle("Launch at login", isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    ))
                    if let error = state.launchAtLoginError { PanelNote(error) }
                }
                .toggleStyle(PanelToggleStyle())
            }
            PanelSection("Connection") {
                rows([
                    ("State", state.connectionDescription),
                    ("Input Monitoring", permissionText),
                    ("Last sync", state.lastSyncDate?.formatted(date: .omitted, time: .shortened) ?? "—"),
                ])
                HStack {
                    Button("Reconnect") { Task { await coordinator.reconnect() } }
                    Button("Read again") { Task { await coordinator.refreshStatus(); await coordinator.loadFromDevice() } }
                        .disabled(!state.isLinked)
                        .help("Reads the battery and the settings from the mouse")
                    if !state.isDemo, state.permission != .granted {
                        Button("Open System Settings") { coordinator.openSystemSettings() }
                    }
                }
            }
            DisclosureGroup("Details", isExpanded: $showsDetails) {
                rows([
                    ("Product", state.deviceInfo?.product ?? "—"),
                    ("USB ID", usbID),
                    ("Serial", state.deviceInfo?.serialNumber ?? "—"),
                    ("Firmware", state.deviceInformation?.firmwareVersion ?? "—"),
                    ("Mouse RF firmware", state.deviceInformation?.rfMouseFirmwareVersion ?? "—"),
                    ("Dongle RF firmware", state.deviceInformation?.rfDongleFirmwareVersion ?? "—"),
                    ("Onboard slot", state.deviceInformation.map { "\($0.currentProfile)" } ?? "—"),
                ])
                .padding(.top, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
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
    }

    private var battery: some View {
        PanelSection("Battery") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(state.batteryPercent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 38, weight: .semibold).monospacedDigit())
                Text(state.batteryForecast)
                    .foregroundStyle(.secondary)
            }
            if state.batteryHistory.samples.count > 1 {
                BatteryChart(history: state.batteryHistory)
            }
            if state.isDemo { PanelNote("Sample data of the demo.") }
        }
    }

    private func preference(_ title: String, _ keyPath: WritableKeyPath<AppPreferences, Bool>) -> some View {
        Toggle(title, isOn: Binding(
            get: { state.preferences[keyPath: keyPath] },
            set: { value in coordinator.updatePreferences { $0[keyPath: keyPath] = value } }
        ))
    }

    private func rows(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 7) {
            ForEach(rows, id: \.0) { title, value in
                HStack(alignment: .firstTextBaseline) {
                    Text(title).foregroundStyle(.secondary)
                    Spacer()
                    Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
                }
            }
        }
        .font(.callout)
    }

    private var usbID: String {
        guard let info = state.deviceInfo else { return "—" }
        return String(format: "%04x:%04x", info.vendorID, info.productID)
    }

    private var permissionText: String {
        if state.isDemo { return "Not needed in the demo" }
        switch state.permission {
        case .granted: return "Allowed"
        case .denied: return "Not allowed"
        case .unknown: return "Not asked yet"
        }
    }
}
