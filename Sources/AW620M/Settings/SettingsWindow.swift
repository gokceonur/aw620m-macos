import AW620MKit
import SwiftUI

/// The mouse on its stage, and the panel that changes it.
struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection
    @Environment(\.colorScheme) private var colorScheme
    @State private var isDropTarget = false

    static let panelWidth: CGFloat = 416
    static let defaultSize = CGSize(width: 1060, height: 740)
    /// The window keeps to this. A minimum height in the view would count the title bar twice.
    static let minimumSize = CGSize(width: 940, height: 660)

    var body: some View {
        HStack(spacing: 0) {
            MouseStage(state: state, coordinator: coordinator, selection: selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            panel
                .frame(width: Self.panelWidth)
        }
        .ignoresSafeArea()
        .onWindowVisibility { selection.isWindowVisible = $0 }
        .background(WindowShortcuts(state: state, coordinator: coordinator))
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension == ProfileDocument.fileExtension }) else { return false }
            ProfileFiles.open(url, into: coordinator)
            return true
        } isTargeted: {
            isDropTarget = $0
        }
        .overlay {
            if isDropTarget {
                Rectangle().strokeBorder(Color(state.accentColor), lineWidth: 3).ignoresSafeArea().allowsHitTesting(false)
            }
        }
    }

    private var panel: some View {
        let accent = state.accent(on: Theme.panel(colorScheme))
        return VStack(spacing: 0) {
            PanelTabBar(selection: $selection.tab)
                .padding(.horizontal, Space.medium)
                .padding(.top, Space.medium)
                .padding(.bottom, Space.small)
            Group {
                switch selection.tab {
                case .dpi: DPITab(state: state, coordinator: coordinator)
                case .lighting: LightingTab(state: state, coordinator: coordinator, selection: selection)
                case .buttons: ButtonsTab(state: state, coordinator: coordinator, selection: selection)
                case .apps: AppsTab(state: state, coordinator: coordinator)
                case .device: DeviceTab(state: state, coordinator: coordinator)
                case .general: GeneralTab(state: state, coordinator: coordinator)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            ApplyBar(state: state, coordinator: coordinator)
        }
        .background(Color(Theme.panel(colorScheme)))
        .tint(Color(accent))
        .environment(\.lightAccent, accent)
    }
}

/// The shortcuts of the menus once more, for the window itself. SwiftUI brings the items of the menu
/// bar up to date when a menu opens; until then ⌘Z would meet an item that is still switched off.
private struct WindowShortcuts: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Group {
            Button("Undo") { coordinator.undo() }
                .keyboardShortcut("z")
                .disabled(!state.history.canUndo)
            Button("Redo") { coordinator.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!state.history.canRedo)
            Button("Apply") { Task { await coordinator.applyDraft() } }
                .keyboardShortcut("s")
                .disabled(!state.needsApply || !state.isReady)
            ForEach(ProfileLibrary.slots, id: \.self) { slot in
                Button("Profile \(slot)") { Task { await coordinator.selectProfile(slot) } }
                    .keyboardShortcut(KeyEquivalent(Character("\(slot)")))
                    .disabled(!state.isReady)
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The sections of the panel, as symbols with names.
private struct PanelTabBar: View {
    @Binding var selection: SettingsTab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases) { tab in
                PanelTabItem(tab: tab, isSelected: tab == selection, namespace: namespace) { selection = tab }
            }
        }
        .motion(Motion.standard, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }
}

private struct PanelTabItem: View {
    let tab: SettingsTab
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.lightAccent) private var accent

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .frame(height: 20)
                Text(tab.title).font(.subheadline.weight(isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(Color(accent)) : AnyShapeStyle(isHovered ? .primary : .secondary))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
                        .fill(Color(accent).opacity(0.14))
                        .matchedGeometryEffect(id: "tab", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Revert and Apply. It takes space only while there is something to apply, to confirm or to read.
struct ApplyBar: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    /// True for a moment after a successful Apply.
    @State private var isConfirming = false

    private enum Content: Equatable { case nothing, problem, edits, confirmation }

    private var content: Content {
        if state.visibleProblem != nil { return .problem }
        if state.needsApply { return .edits }
        return isConfirming ? .confirmation : .nothing
    }

    var body: some View {
        VStack(spacing: 0) {
            if content != .nothing {
                Divider()
                HStack(spacing: 10) {
                    message
                    Spacer(minLength: Space.tight)
                    actions
                }
                .frame(minHeight: 34)
                .padding(.horizontal, Space.large)
                .padding(.vertical, Space.medium)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .motion(Motion.standard, value: content)
        .task(id: state.appliedCount) {
            guard state.appliedCount > 0 else { return }
            isConfirming = true
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { isConfirming = false }
        }
    }

    @ViewBuilder private var message: some View {
        switch content {
        case .problem:
            if let problem = state.visibleProblem {
                text(problem.title, problem.advice, symbol: "exclamationmark.triangle.fill", color: .orange)
            }
        case .edits:
            text(state.editSummary, hint)
        case .confirmation:
            text("Saved on the mouse", "Slot \(state.library.activeSlot) holds this profile", symbol: "checkmark.circle.fill", color: .green)
        case .nothing:
            EmptyView()
        }
    }

    private func text(_ title: String, _ detail: String, symbol: String? = nil, color: Color = .primary) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            if let symbol { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.note).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var actions: some View {
        if state.isApplying { ProgressView().controlSize(.small) }
        if content == .problem {
            Button("Dismiss") { coordinator.dismissProblem() }.buttonStyle(.quiet)
        } else if state.hasUnappliedEdits {
            Button("Revert") { coordinator.revertDraft() }
                .buttonStyle(.quiet)
                .disabled(state.isApplying)
        }
        if state.needsApply {
            Button("Apply") { Task { await coordinator.applyDraft() } }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.accent)
                .disabled(!state.isReady)
        }
    }

    private var hint: String {
        if !state.isLinked { return "Kept here until the mouse is back" }
        if !state.hasUnappliedEdits {
            return state.onlyLightDiffers ? "It cannot report its light. Apply writes this one." : "Apply writes this profile again."
        }
        return "Not saved on the mouse yet"
    }
}
