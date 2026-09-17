import AppKit
import AW620MKit
import SwiftUI

struct MenuBarPopover: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController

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
                Divider()
                ProfileList(state: state, coordinator: coordinator)
                if state.isLinked, let settings = state.deviceSettings {
                    Divider()
                    quickControls(settings)
                }
            }
            Divider()
            footer
        }
        .padding(12)
        .frame(width: 300)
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
            Button("Settings…") {
                settings.show()
            }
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

/// The five profiles. A click makes the mouse switch to that profile; ⌘1…⌘5 do the same.
struct ProfileList: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    private var canSwitch: Bool {
        state.isLinked && state.deviceSettings != nil && state.switchingToSlot == nil && !state.isApplying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Profiles")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
            ForEach(state.library.profiles) { profile in
                ProfileRow(
                    profile: profile,
                    settings: state.displayedSettings(for: profile),
                    isActive: profile.slot == state.library.activeSlot,
                    isSwitching: profile.slot == state.switchingToSlot
                ) {
                    Task { await coordinator.selectProfile(profile.slot) }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(profile.slot)")), modifiers: .command)
                .disabled(!canSwitch)
            }
        }
    }
}

private struct ProfileRow: View {
    let profile: MouseProfile
    let settings: MouseSettings
    let isActive: Bool
    let isSwitching: Bool
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProfileSwatch(lighting: settings.lighting)
                VStack(alignment: .leading, spacing: 0) {
                    Text(profile.displayName)
                        .font(.callout.weight(isActive ? .semibold : .regular))
                        .lineLimit(1)
                    Text(profile.summary(showing: settings))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if isSwitching {
                    ProgressView().controlSize(.small)
                } else if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tint)
                } else {
                    Text("⌘\(profile.slot)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isActive ? AnyShapeStyle(.tint.opacity(0.15)) : AnyShapeStyle(.quaternary.opacity(isHovered && isEnabled ? 1 : 0)))
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .opacity(isEnabled || isActive ? 1 : 0.55)
        .accessibilityLabel("\(profile.displayName)\(isActive ? ", active" : "")")
    }
}
