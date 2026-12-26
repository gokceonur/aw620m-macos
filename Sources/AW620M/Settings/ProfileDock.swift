import AW620MKit
import SwiftUI

/// The five profiles, each drawn as a small mouse in its own light. A click switches the mouse, so
/// the window always shows what the mouse is doing.
struct ProfileDock: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    /// The slot the user clicked while the draft had edits; the dialog asks what to do with them.
    @State private var pendingSlot: Int?

    private var canSwitch: Bool {
        state.isLinked && state.deviceSettings != nil && state.switchingToSlot == nil && !state.isApplying
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(state.library.profiles) { profile in
                item(profile)
            }
        }
        .padding(5)
        .floatingSurface(cornerRadius: 20)
        .confirmationDialog(
            "Apply your changes to \"\(state.activeProfile.displayName)\" first?",
            isPresented: Binding(get: { pendingSlot != nil }, set: { if !$0 { pendingSlot = nil } }),
            titleVisibility: .visible,
            presenting: pendingSlot
        ) { slot in
            Button("Apply and switch") {
                Task {
                    await coordinator.applyDraft()
                    // A failed Apply leaves the edits in the draft; stay on the profile then, so
                    // that they are not lost. The error shows in the Apply bar.
                    if !state.hasUnappliedEdits {
                        await coordinator.selectProfile(slot)
                    }
                }
            }
            Button("Discard changes", role: .destructive) {
                Task { await coordinator.selectProfile(slot) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Changes that are not applied are lost when you switch to another profile.")
        }
    }

    private func item(_ profile: MouseProfile) -> some View {
        let isActive = profile.slot == state.library.activeSlot
        return Button {
            guard !isActive else { return }
            if state.hasUnappliedEdits {
                pendingSlot = profile.slot
            } else {
                Task { await coordinator.selectProfile(profile.slot) }
            }
        } label: {
            DockItem(
                name: profile.displayName,
                lighting: state.displayedSettings(for: profile).lighting,
                finish: state.finish,
                isActive: isActive,
                isSwitching: state.switchingToSlot == profile.slot
            )
        }
        .buttonStyle(.plain)
        .disabled(!canSwitch && !isActive)
        .help(isActive ? "Active profile" : "Switch the mouse to \(profile.displayName)")
        .accessibilityLabel("\(profile.displayName)\(isActive ? ", active" : "")")
    }
}

private struct DockItem: View {
    let name: String
    let lighting: [LightingZone: LightingSetting]
    let finish: MouseFinish
    let isActive: Bool
    let isSwitching: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: 5) {
            MouseArtwork.miniature(lighting, finish: finish, height: 48)
                .opacity(isSwitching ? 0.25 : 1)
                .overlay { if isSwitching { ProgressView().controlSize(.small) } }
            Text(name)
                .font(.caption.weight(isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(.white.opacity(isActive ? 0.14 : isHovered && isEnabled ? 0.06 : 0))
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isActive)
    }
}
