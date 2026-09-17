import SwiftUI

/// Shown while macOS Input Monitoring access is missing.
struct PermissionExplanationView: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Input Monitoring needed", systemImage: "hand.raised")
                .font(.subheadline.bold())
            Text("macOS treats the dongle's configuration channel like a keyboard. The app only opens that vendor channel; it never reads keystrokes or pointer movement.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Request access") { coordinator.requestAccess() }
                Button("Open System Settings") { coordinator.openSystemSettings() }
            }
            .controlSize(.small)
            Button("Relaunch app") { coordinator.relaunch() }
                .controlSize(.small)
            Text("Status: \(statusText)")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var statusText: String {
        switch state.permission {
        case .granted: "granted"
        case .denied: "denied"
        case .unknown: "not asked yet"
        }
    }
}
