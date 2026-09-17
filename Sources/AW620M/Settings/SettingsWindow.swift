import SwiftUI

struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        VStack(spacing: 12) {
            ProfileBar(state: state, coordinator: coordinator)
            tabs
        }
        .padding()
        .frame(width: 580, height: 720)
    }

    private var tabs: some View {
        TabView {
            DPITab(state: state, coordinator: coordinator)
                .tabItem { Label("DPI", systemImage: "speedometer") }
            LightingTab(state: state, coordinator: coordinator)
                .tabItem { Label("Lighting", systemImage: "lightbulb") }
            ButtonsTab(state: state, coordinator: coordinator)
                .tabItem { Label("Buttons", systemImage: "cursorarrow.click.2") }
            DeviceTab(state: state, coordinator: coordinator)
                .tabItem { Label("Device", systemImage: "computermouse") }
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
