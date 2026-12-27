import AW620MKit
import SwiftUI

/// The five profiles, each drawn as a small mouse in its own light. A click switches the mouse, so
/// the window always shows what the mouse is doing. Edits that were not applied stay with their
/// profile; a dot marks it.
struct ProfileDock: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(state.library.profiles) { profile in
                let isActive = profile.slot == state.library.activeSlot
                Button {
                    Task { await coordinator.selectProfile(profile.slot) }
                } label: {
                    DockItem(
                        name: profile.displayName,
                        lighting: state.displayedSettings(for: profile).lighting,
                        finish: state.finish,
                        isActive: isActive,
                        isSwitching: state.switchingToSlot == profile.slot,
                        hasEdits: state.hasUnappliedEdits(slot: profile.slot),
                        namespace: namespace
                    )
                }
                .buttonStyle(.plain)
                .disabled(!state.isReady && !isActive)
                .help(isActive ? "Active profile" : "Switch the mouse to \(profile.displayName)")
                .contextMenu {
                    if !isActive {
                        Button("Copy Its Settings to \(state.activeProfile.displayName)") { coordinator.copySettings(fromSlot: profile.slot) }
                    }
                    Button("Export…") { ProfileFiles.export(slots: [profile.slot], from: coordinator) }
                }
                .accessibilityLabel(profile.displayName)
                .accessibilityValue(state.hasUnappliedEdits(slot: profile.slot) ? "Has changes that are not applied" : "")
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(5)
        .floatingSurface(cornerRadius: Radius.dock)
        .motion(Motion.standard, value: state.library.activeSlot)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Profiles")
    }
}

private struct DockItem: View {
    let name: String
    let lighting: [LightingZone: LightingSetting]
    let finish: MouseFinish
    let isActive: Bool
    let isSwitching: Bool
    let hasEdits: Bool
    let namespace: Namespace.ID
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.dock - 5, style: .continuous)
        VStack(spacing: 5) {
            MouseArtwork.miniature(lighting, finish: finish, height: 48)
                .opacity(isSwitching ? 0.25 : 1)
                .overlay { if isSwitching { ProgressView().controlSize(.small) } }
            Text(name)
                .font(.subheadline.weight(isActive ? .semibold : .regular))
                .foregroundStyle(.white.opacity(isActive ? 1 : 0.76))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .background {
            if isActive {
                shape.fill(.white.opacity(0.14)).matchedGeometryEffect(id: "active", in: namespace)
            } else {
                shape.fill(.white.opacity(isHovered && isEnabled ? 0.07 : 0))
            }
        }
        .overlay(alignment: .topTrailing) {
            if hasEdits { EditDot().padding(9) }
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: isHovered)
    }
}

/// Marks a profile with changes that were not applied.
struct EditDot: View {
    @Environment(\.lightAccent) private var accent

    var body: some View {
        Circle()
            .fill(Color(accent))
            .frame(width: 7, height: 7)
            .help("Has changes that are not applied")
            .accessibilityHidden(true)
    }
}
