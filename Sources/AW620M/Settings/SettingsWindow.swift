import SwiftUI

struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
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
        .padding()
        .frame(width: 580, height: 620)
    }
}

/// Apply / Revert row shared by the tabs that edit onboard memory.
struct ApplyBar: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    var note: String = "Changes are written to the mouse and saved to its onboard memory when you click Apply."

    var body: some View {
        HStack {
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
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
