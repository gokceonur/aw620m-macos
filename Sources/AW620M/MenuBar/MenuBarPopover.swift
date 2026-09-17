import AppKit
import AW620MKit
import SwiftUI

struct MenuBarPopover: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()
            switch state.connection {
            case .permissionDenied:
                PermissionExplanationView(state: state, coordinator: coordinator)
            case .busyElsewhere:
                busyView
            default:
                batteryRow
                if state.isLinked, let settings = state.deviceSettings {
                    Divider()
                    quickControls(settings)
                }
            }
            Divider()
            footer
        }
        .padding(12)
        .frame(width: 280)
    }

    private var header: some View {
        HStack {
            Text("Alienware AW620M")
                .font(.headline)
            Spacer()
            if state.isDemo {
                Text("demo")
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
    }

    private var batteryRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: BatterySymbol.name(percent: state.batteryPercent, charging: state.isCharging))
                    .font(.title2)
                    .foregroundStyle(state.isAttached ? .primary : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    if let percent = state.batteryPercent {
                        Text("\(percent)%\(state.isCharging ? " · charging" : "")")
                            .font(.title3.monospacedDigit())
                    } else {
                        Text("—")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    Text(state.connectionDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await coordinator.refreshStatus() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(!state.isAttached)
                .help("Request a status report now")
            }
            if let date = state.lastStatusDate {
                Text("Updated \(date, style: .relative) ago")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if let error = state.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
        }
    }

    private func quickControls(_ settings: MouseSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("DPI stage")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("DPI stage", selection: Binding(
                    get: { settings.dpi.activeIndex },
                    set: { index in Task { await coordinator.selectDPIStage(index) } }
                )) {
                    ForEach(0..<DPIStages.count, id: \.self) { index in
                        Text("\(settings.dpi.values[index])").tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .font(.caption2)
            }
            HStack {
                Text("Profile")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Profile", selection: Binding(
                    get: { settings.profileIndex },
                    set: { index in Task { await coordinator.selectProfile(index) } }
                )) {
                    ForEach(Array(ProtocolConstants.selectableProfiles), id: \.self) { index in
                        Text("\(index)").tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    private var busyView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Interface in use", systemImage: "exclamationmark.triangle")
                .font(.subheadline.bold())
            Text("Another process holds the AW620M configuration interface. Quit other AW620M tools (a node-hid daemon opens it exclusively) and reconnect.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Reconnect") {
                Task { await coordinator.reconnect() }
            }
        }
    }

    private var footer: some View {
        HStack {
            SettingsLink {
                Text("Settings…")
            }
            .simultaneousGesture(TapGesture().onEnded {
                NSApp.activate(ignoringOtherApps: true)
            })
            Spacer()
            Button("Quit") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.link)
        .font(.callout)
    }
}
