import AW620MKit
import SwiftUI

/// The mouse itself: its battery, its connection and what it says about itself.
struct DeviceTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var range = BatteryRange.twoWeeks
    @State private var isConfirmingReset = false
    @State private var showsDetails = false

    var body: some View {
        PanelScroll {
            battery
            PanelSection("Connection") {
                VStack(spacing: 7) {
                    FactRow("State", state.connectionDescription)
                    FactRow("Last read", state.lastSyncDate?.formatted(date: .omitted, time: .shortened))
                    if !state.isDemo { FactRow("Input Monitoring", permissionText) }
                }
                HStack(spacing: Space.small) {
                    Button("Read again") {
                        Task {
                            await coordinator.refreshStatus(); await coordinator.loadFromDevice()
                        }
                    }
                    .disabled(!state.isReady)
                    .help("Reads the battery and the settings from the mouse")
                    Button("Reconnect") { Task { await coordinator.reconnect() } }
                        .help("Closes the connection to the dongle and opens it again")
                }
                .buttonStyle(.quiet)
            }
            DisclosureGroup(isExpanded: $showsDetails) {
                VStack(spacing: 7) {
                    FactRow("Product", state.deviceInfo?.product)
                    FactRow("USB ID", state.deviceInfo.map { String(format: "%04x:%04x", $0.vendorID, $0.productID) })
                    FactRow("Serial", state.deviceInfo?.serialNumber)
                    FactRow("Firmware", state.deviceInformation?.firmwareVersion)
                    FactRow("Mouse radio firmware", state.deviceInformation?.rfMouseFirmwareVersion)
                    FactRow("Dongle radio firmware", state.deviceInformation?.rfDongleFirmwareVersion)
                    FactRow("Onboard slot", state.deviceInformation.map { "\($0.currentProfile)" })
                    FactRow("Lift-off distance", state.deviceInformation?.liftOffDescription)
                }
                .padding(.top, Space.small)
            } label: {
                Text("Details").font(.sectionTitle)
            }
            Button("Reset mouse to factory defaults…") { isConfirmingReset = true }
                .buttonStyle(.quietDestructive)
                .disabled(!state.isReady)
                .confirmationDialog("Reset the mouse to factory defaults?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) { Task { await coordinator.factoryReset() } }
                } message: {
                    Text("All DPI stages, light and buttons are erased, on the mouse and in this app. The names of the profiles stay. Export your profiles first if you want them back.")
                }
        }
    }

    private var battery: some View {
        PanelSection("Battery") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(state.batteryPercent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 40, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText())
                    .motion(Motion.standard, value: state.batteryPercent)
                Text(state.batteryForecast).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            if state.batteryHistory.samples.count > 1 {
                BatteryChart(history: state.batteryHistory, range: range)
                SegmentBar("Time range", selection: $range, options: BatteryRange.allCases.map { ($0, $0.label) })
                VStack(spacing: 7) {
                    FactRow("Average use", state.batteryHistory.dailyUse().map { $0 < 1 ? "Less than 1% per day" : "\(Int($0.rounded()))% per day" } ?? "Not enough data yet")
                    FactRow("Last charge", state.isCharging ? "Now" : state.batteryHistory.lastCharge.map(daysAgo) ?? "Not seen yet")
                }
                .padding(.top, Space.tight)
            } else {
                PanelNote("The chart fills up while you use the mouse.")
            }
            if state.isDemo { PanelNote("Sample data of the demo.") }
        }
    }

    private func daysAgo(_ date: Date) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: Date())).day ?? 0
        return switch days {
        case ...0: "Today"
        case 1: "Yesterday"
        default: "\(days) days ago"
        }
    }

    private var permissionText: String {
        switch state.permission {
        case .granted: "Allowed"
        case .denied: "Not allowed"
        case .unknown: "Not asked yet"
        }
    }
}

private extension DeviceInformation {
    /// Codes from `docs/protocol.md` §11. The app shows the value but does not change it, because
    /// that command was never tried on the mouse.
    var liftOffDescription: String {
        switch liftOffDistance {
        case 2: "Low"
        case 6: "High"
        default: "Code \(liftOffDistance)"
        }
    }
}
