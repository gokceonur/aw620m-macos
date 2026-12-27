import AW620MKit
import AppKit
import SwiftUI

struct MenuBarPopover: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController
    @State private var isVisible = false
    @Environment(\.colorScheme) private var colorScheme

    static let width: CGFloat = 320

    var body: some View {
        let accent = state.accent(on: Theme.panel(colorScheme))
        VStack(spacing: 0) {
            hero
            if let notice = coordinator.notice, !notice.actions.isEmpty {
                // Nothing works until this is solved, so it takes the place of the profiles.
                NoticeView(notice: notice).padding(14)
            } else {
                ProfileList(state: state, coordinator: coordinator).padding(Space.small)
            }
            if let problem = state.visibleProblem { ProblemRow(problem: problem) { coordinator.dismissProblem() } }
            Divider()
            footer
        }
        .frame(width: Self.width)
        .tint(Color(accent))
        .environment(\.lightAccent, accent)
        .onWindowVisibility { isVisible = $0 }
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
            .opacity(state.isLinked ? 1 : 0.6)
            VStack(alignment: .leading, spacing: 2) {
                if state.isLinked { linkedFacts } else { awayFacts }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 14)
        }
        .overlay(alignment: .topTrailing) {
            if state.isDemo { Text("Demo").font(.subheadline).foregroundStyle(.secondary).padding(10) }
        }
        .background(Color(Theme.stage))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var linkedFacts: some View {
        Text(state.activeProfile.displayName)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
        Text(verbatim: "\(state.draft.dpi.activeValue) DPI · \(state.draft.pollingRate.label)")
            .font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
            .motion(Motion.standard, value: state.draft.dpi.activeValue)
        if let percent = state.batteryPercent {
            let isLow = BatterySymbol.isLow(percent: percent, charging: state.isCharging)
            HStack(spacing: 6) {
                Image(systemName: BatterySymbol.name(percent: percent, charging: state.isCharging))
                Text("\(percent)%").monospacedDigit().fontWeight(.medium)
            }
            .foregroundStyle(isLow ? .red : .primary)
            .padding(.top, 10)
            Text(isLow ? "Time to plug in the cable" : state.batteryForecast)
                .font(.note)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var awayFacts: some View {
        Text("AW620M").font(.title3.weight(.semibold))
        // With an action, the whole notice stands below.
        if let notice = coordinator.notice, notice.actions.isEmpty {
            Text(notice.title).font(.callout)
            Text(notice.message)
                .font(.note)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
                    .font(.note)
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

private struct ProblemRow: View {
    let problem: Problem
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(problem.title).font(.callout.weight(.medium))
                Text(problem.advice).font(.note).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, Space.medium)
    }
}

/// The five profiles. A click makes the mouse switch to that profile; ⌘1…⌘5 do the same.
private struct ProfileList: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(state.library.profiles) { profile in
                ProfileRow(
                    profile: profile,
                    settings: state.displayedSettings(for: profile),
                    isActive: profile.slot == state.library.activeSlot,
                    isSwitching: profile.slot == state.switchingToSlot,
                    hasEdits: state.hasUnappliedEdits(slot: profile.slot)
                ) {
                    Task { await coordinator.selectProfile(profile.slot) }
                }
                .keyboardShortcut(KeyEquivalent(Character("\(profile.slot)")), modifiers: .command)
                .disabled(!state.isReady)
            }
        }
    }
}

private struct ProfileRow: View {
    let profile: MouseProfile
    let settings: MouseSettings
    let isActive: Bool
    let isSwitching: Bool
    let hasEdits: Bool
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
                    Text(profile.summary(showing: settings) + (hasEdits ? " · Edited" : ""))
                        .font(.note.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if isSwitching {
                    ProgressView().controlSize(.small)
                } else if isActive {
                    Image(systemName: "checkmark").font(.callout.weight(.bold)).foregroundStyle(.tint)
                } else {
                    Text("⌘\(profile.slot)")
                        .font(.note.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                    .fill(.primary.opacity(isActive ? 0.1 : isHovered && isEnabled ? 0.06 : 0))
            )
        }
        .buttonStyle(.plain)
        .opacity(isEnabled || isActive ? 1 : 0.55)
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: isHovered)
        .accessibilityLabel(profile.displayName)
        .accessibilityValue(profile.summary(showing: settings) + (hasEdits ? ", edited" : ""))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}
