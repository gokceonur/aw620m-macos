import AW620MKit
import SwiftUI

struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection
    @Environment(\.colorScheme) private var colorScheme

    static let panelWidth: CGFloat = 400
    static let minimumSize = CGSize(width: 940, height: 680)

    var body: some View {
        HStack(spacing: 0) {
            MouseStage(state: state, coordinator: coordinator, selection: selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            panel
                .frame(width: Self.panelWidth)
        }
        .ignoresSafeArea()
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
    }

    private var panel: some View {
        let accent = state.accent(on: Theme.panel(colorScheme))
        return VStack(spacing: 0) {
            Picker("Section", selection: $selection.tab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)
            Group {
                switch selection.tab {
                case .dpi: DPITab(state: state, coordinator: coordinator)
                case .lighting: LightingTab(state: state, coordinator: coordinator, selection: selection)
                case .buttons: ButtonsTab(state: state, coordinator: coordinator, selection: selection)
                case .apps: AppsTab(state: state, coordinator: coordinator)
                case .device: DeviceTab(state: state, coordinator: coordinator)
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

/// The scrolling content of one tab.
struct PanelScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// A titled group. No card around it: only things to click get a surface.
struct PanelSection<Content: View, Accessory: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
            }
            content
        }
    }
}

/// Explanatory text below a control.
struct PanelNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Label on the left, switch at the right edge.
struct PanelToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

/// One option of a set, drawn as a tile: filled with the accent when it is the chosen one.
struct ChoiceTile<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @Environment(\.lightAccent) private var accent
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button(action: action) {
            label
                .frame(maxWidth: .infinity)
                .background(shape.fill(isSelected ? AnyShapeStyle(Color(accent).opacity(0.2)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.1 : 0.055))))
                .overlay(shape.strokeBorder(isSelected ? Color(accent) : .clear, lineWidth: 1.5))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct LightAccentKey: EnvironmentKey {
    static let defaultValue = RGB.alienwareBlue
}

extension EnvironmentValues {
    /// The accent of the panel, readable on its background.
    var lightAccent: RGB {
        get { self[LightAccentKey.self] }
        set { self[LightAccentKey.self] = newValue }
    }
}

/// Revert and Apply. It only takes space while there is something to apply or an error to read.
struct ApplyBar: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Environment(\.lightAccent) private var accent

    var body: some View {
        VStack(spacing: 0) {
            if state.needsApply || state.lastError != nil {
                Divider()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let error = state.lastError {
                            Text(error)
                                .font(.callout)
                                .foregroundStyle(.red)
                        } else {
                            Text(state.editSummary).font(.callout.weight(.medium))
                            Text(hint).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if state.needsApply {
                        if state.isApplying { ProgressView().controlSize(.small) }
                        Button("Revert") { coordinator.revertDraft() }
                            .disabled(!state.hasUnappliedEdits || state.isApplying)
                        Button("Apply") { Task { await coordinator.applyDraft() } }
                            .keyboardShortcut(.defaultAction)
                            .buttonStyle(AccentButtonStyle(accent: accent))
                            .disabled(!state.isLinked || state.deviceSettings == nil || state.isApplying)
                    } else {
                        Button("Dismiss") { state.lastError = nil }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.22), value: state.needsApply)
    }

    private var hint: String {
        if !state.isLinked { return "Kept here until the mouse is back" }
        return "Saves to slot \(state.library.activeSlot) of the mouse"
    }
}
