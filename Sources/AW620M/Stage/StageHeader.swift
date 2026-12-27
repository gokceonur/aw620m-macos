import AW620MKit
import SwiftUI

/// Names what stands on the stage: the active profile, its DPI and polling rate, and the battery.
struct StageHeader: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var isRenaming = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    ProfileTitle(
                        name: state.activeProfile.name,
                        displayName: state.activeProfile.displayName,
                        isRenaming: $isRenaming
                    ) { [slot = state.library.activeSlot] in
                        coordinator.renameProfile(slot, to: $0)
                    }
                    // A new field per profile, so that a rename cannot end up in another profile.
                    .id(state.library.activeSlot)
                    Menu {
                        Button("Rename…") { isRenaming = true }
                        ActiveProfileActions(state: state, coordinator: coordinator)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .tint(.white.opacity(0.6))
                    .accessibilityLabel("Profile actions")
                }
                Text(status)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .motion(Motion.standard, value: status)
            }
            Spacer()
            if state.isLinked, let percent = state.batteryPercent {
                BatteryBadge(percent: percent, isCharging: state.isCharging)
            }
        }
        .onChange(of: state.library.activeSlot) { isRenaming = false }
    }

    private var status: String {
        guard state.isLinked else { return state.connectionDescription }
        return "Slot \(state.library.activeSlot) · \(state.draft.dpi.activeValue) DPI · \(state.draft.pollingRate.label)"
    }
}

/// The name of the profile. It turns into a text field only when the user asks for it: a field that
/// is always there takes the focus when the window opens, and the next key press renames the profile.
private struct ProfileTitle: View {
    let name: String
    let displayName: String
    @Binding var isRenaming: Bool
    let rename: (String) -> Void
    @State private var text = ""
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isRenaming {
                TextField("Profile name", text: $text, prompt: Text(displayName))
                    .textFieldStyle(.plain)
                    .frame(width: 220)
                    .focused($isFocused)
                    .onAppear {
                        text = name
                        isFocused = true
                    }
                    .onSubmit(commit)
                    .onExitCommand { isRenaming = false }
                    .onChange(of: isFocused) { _, focused in if !focused, isRenaming { commit() } }
            } else {
                Button {
                    isRenaming = true
                } label: {
                    Text(displayName)
                        .lineLimit(1)
                        .underline(isHovered, pattern: .dot, color: .white.opacity(0.5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .help("Click to rename this profile")
                .accessibilityHint("Renames this profile")
            }
        }
        .font(.title.weight(.semibold))
    }

    private func commit() {
        rename(text.trimmingCharacters(in: .whitespacesAndNewlines))
        isRenaming = false
    }
}

/// What can be done with the active profile, for the menu next to its name and the menu bar.
struct ActiveProfileActions: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Menu("Copy Settings From") {
            ForEach(state.library.profiles.filter { $0.slot != state.library.activeSlot }) { profile in
                Button(profile.displayName) { coordinator.copySettings(fromSlot: profile.slot) }
            }
        }
        Button("Reset to Defaults") { coordinator.resetActiveProfile() }
        Divider()
        Button("Export Profile…") { ProfileFiles.exportActive(from: coordinator) }
        Button("Import Profile…") { ProfileFiles.chooseAndImport(into: coordinator) }
    }
}

struct BatteryBadge: View {
    let percent: Int
    let isCharging: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text("\(percent)%").monospacedDigit().contentTransition(.numericText())
            Image(systemName: BatterySymbol.name(percent: percent, charging: isCharging))
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(BatterySymbol.isLow(percent: percent, charging: isCharging) ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        .motion(Motion.standard, value: percent)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(percent) percent\(isCharging ? ", charging" : "")")
        .accessibilityAddTraits(.isStaticText)
    }
}
