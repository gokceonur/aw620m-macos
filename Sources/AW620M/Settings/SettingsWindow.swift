import SwiftUI

struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var tab = Tab.launchSelection

    enum Tab: String {
        case dpi, lighting, buttons, device

        /// `--tab buttons` opens the window on that tab; used by scripts that take a snapshot.
        static var launchSelection: Tab {
            let arguments = CommandLine.arguments
            guard let index = arguments.firstIndex(of: "--tab"), arguments.count > index + 1 else { return .dpi }
            return Tab(rawValue: arguments[index + 1]) ?? .dpi
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            ProfileBar(state: state, coordinator: coordinator)
            tabs
        }
        .padding()
        .frame(width: 580, height: 720)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            DPITab(state: state, coordinator: coordinator)
                .tabItem { Label("DPI", systemImage: "speedometer") }
                .tag(Tab.dpi)
            LightingTab(state: state, coordinator: coordinator)
                .tabItem { Label("Lighting", systemImage: "lightbulb") }
                .tag(Tab.lighting)
            ButtonsTab(state: state, coordinator: coordinator)
                .tabItem { Label("Buttons", systemImage: "cursorarrow.click.2") }
                .tag(Tab.buttons)
            DeviceTab(state: state, coordinator: coordinator)
                .tabItem { Label("Device", systemImage: "computermouse") }
                .tag(Tab.device)
        }
    }
}

/// Apply / Revert row shared by the tabs that edit onboard memory.
struct ApplyBar: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    var note: String = "Changes are written to the active profile of the mouse and saved to its onboard memory when you click Apply."

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = state.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            if state.isApplying {
                ProgressView().controlSize(.small)
            }
            Button("Revert") { coordinator.revertDraft() }
                .disabled(!state.isDirty || state.isApplying)
            Button("Apply") { Task { await coordinator.applyDraft() } }
                .keyboardShortcut(.defaultAction)
                .disabled(!state.isDirty || state.isApplying || !state.isLinked)
        }
    }
}
