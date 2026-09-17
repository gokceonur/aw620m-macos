import SwiftUI

struct SettingsWindow: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        TabView {
            DeviceTab(state: state, coordinator: coordinator)
                .tabItem { Label("Device", systemImage: "computermouse") }
        }
        .frame(width: 540)
        .padding()
    }
}
