import AppKit
import AW620MKit
import SwiftUI

struct MenuBarPopover: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    @State private var isVisible = false
    @Environment(\.colorScheme) private var colorScheme

    static let width: CGFloat = 312

    var body: some View {
        VStack(spacing: 0) {
            hero
            Group {
                switch state.connection {
                case .permissionDenied:
                    PermissionExplanationView(state: state, coordinator: coordinator)
                        .padding(14)
                case .busyElsewhere:
                    busyView
                        .padding(14)
                default:
                    ProfileList(state: state, coordinator: coordinator)
                        .padding(8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let error = state.lastError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            Divider()
            footer
        }
        .frame(width: Self.width)
        .tint(Color(state.accent(on: Theme.panel(colorScheme))))
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }

    /// The mouse in its current light, with the facts one opens the menu for.
    private var hero: some View {
        HStack(spacing: 4) {
            MouseArtwork(
                lighting: state.isLinked ? state.draft.lighting : [:],
                finish: state.finish,
                isAnimating: isVisible,
                inset: CGSize(width: 26, height: 12)
            )
            .frame(width: 126, height: 138)
            .opacity(state.isLinked ? 1 : 0.7)
            VStack(alignment: .leading, spacing: 2) {
                if state.isLinked {
                    Text(state.activeProfile.displayName)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: "\(state.draft.dpi.activeValue) DPI · \(state.draft.pollingRate.label)")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let percent = state.batteryPercent {
                        HStack(spacing: 6) {
                            Image(systemName: BatterySymbol.name(percent: percent, charging: state.isCharging))
                            Text("\(percent)%").monospacedDigit().fontWeight(.medium)
                        }
                        .foregroundStyle(percent <= 10 && !state.isCharging ? .red : .primary)
                        .padding(.top, 10)
                        Text(state.batteryForecast)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("AW620M").font(.title3.weight(.semibold))
                    Text(state.connectionDescription)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 14)
        }
        .overlay(alignment: .topTrailing) {
            if state.isDemo {
                Text("Demo")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
        .background(Color(Theme.stage))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }

    private var busyView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Interface in use", systemImage: "exclamationmark.triangle")
                .font(.subheadline.bold())
            Text("Another process holds the AW620M configuration interface. Quit other AW620M tools (a node-hid daemon opens it exclusively) and reconnect.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Reconnect") {
                Task { await coordinator.reconnect() }
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…") { settings.show() }
                .keyboardShortcut(",")
            Spacer()
            if let rule = state.automation.activeRule {
                Label(rule.appName, systemImage: "app.connected.to.app.below.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("This profile is active because \(rule.appName) is in front")
                Spacer()
            }
            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        // Not in the accent: with a red light, "Quit" would look like a warning.
        .foregroundStyle(.primary)
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
        VStack(alignment: .leading, spacing: 1) {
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
            HStack(spacing: 10) {
                ProfileSwatch(lighting: settings.lighting)
                VStack(alignment: .leading, spacing: 0) {
                    Text(profile.displayName)
                        .font(.callout.weight(isActive ? .semibold : .regular))
                        .lineLimit(1)
                    Text(profile.summary(showing: settings))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if isSwitching {
                    ProgressView().controlSize(.small)
                } else if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                } else {
                    Text("⌘\(profile.slot)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(isActive ? 0.1 : isHovered && isEnabled ? 0.06 : 0))
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("\(profile.displayName)\(isActive ? ", active" : "")")
    }
}
