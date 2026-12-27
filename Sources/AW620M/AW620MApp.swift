import AW620MKit
import SwiftUI

@main
struct AW620MApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopover(state: delegate.state, coordinator: delegate.coordinator, settings: delegate.settings)
        } label: {
            MenuBarLabel(state: delegate.state)
        }
        .menuBarExtraStyle(.window)
        .commands {
            AppCommands(state: delegate.state, coordinator: delegate.coordinator, settings: delegate.settings)
        }
    }
}
