import AW620MKit
import SwiftUI

/// Top of the settings window: which profile the tabs below edit. Selecting a profile also
/// switches the mouse to it, so the tabs always show what the mouse is doing.
struct ProfileBar: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    /// The slot the user clicked while the draft had edits; the dialog asks what to do with them.
    @State private var pendingSlot: Int?

    private var canSwitch: Bool {
        state.isLinked && state.deviceSettings != nil && state.switchingToSlot == nil && !state.isApplying
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(state.library.profiles) { profile in
                    chip(profile)
                }
            }
            HStack(spacing: 8) {
                Text("Name")
                    .foregroundStyle(.secondary)
                TextField(
                    "Profile \(state.library.activeSlot)",
                    text: Binding(
                        get: { state.activeProfile.name },
                        set: { coordinator.renameProfile(state.library.activeSlot, to: $0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .frame(width: 180)
                if state.switchingToSlot != nil {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Menu("Copy settings from") {
                    ForEach(state.library.profiles.filter { $0.slot != state.library.activeSlot }) { profile in
                        Button(profile.displayName) { coordinator.copySettings(fromSlot: profile.slot) }
                    }
                }
                .fixedSize()
                .help("Loads another profile's DPI, lighting and buttons into this profile. Click Apply to keep them.")
            }
            if !state.isLinked {
                Text("Connect the mouse to switch profiles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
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

    private func chip(_ profile: MouseProfile) -> some View {
        let isActive = profile.slot == state.library.activeSlot
        return Button {
            guard !isActive else { return }
            if state.hasUnappliedEdits {
                pendingSlot = profile.slot
            } else {
                Task { await coordinator.selectProfile(profile.slot) }
            }
        } label: {
            VStack(spacing: 4) {
                ProfileSwatch(lighting: state.displayedSettings(for: profile).lighting, diameter: 14)
                Text(profile.displayName)
                    .font(.callout.weight(isActive ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isActive ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(0.5)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSwitch && !isActive)
        .help(isActive ? "Active profile" : "Switch the mouse to \(profile.displayName)")
    }
}
