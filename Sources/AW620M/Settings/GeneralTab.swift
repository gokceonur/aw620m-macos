import AW620MKit
import SwiftUI

/// Choices about the app itself. None of them reaches the mouse.
struct GeneralTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var loginItem = LoginItem()
    @State private var didCopyDiagnostics = false

    var body: some View {
        PanelScroll {
            PanelSection("Menu bar") {
                SegmentBar("Menu bar shows", selection: preference(\.menuBarItem), options: [(.symbol, "Symbol"), (.battery, "Battery"), (.batteryAndDPI, "Battery and DPI")])
                PanelNote("A battery at 20% or less always shows its level.")
            }
            PanelSection("On screen") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Show DPI and profile changes", isOn: preference(\.showsOverlay))
                    Toggle("Warn when the battery falls to 20% and 10%", isOn: preference(\.warnsAboutLowBattery))
                }
                .toggleStyle(PanelToggleStyle())
            }
            PanelSection("Shortcuts") {
                Toggle(isOn: preference(\.usesGlobalShortcuts)) {
                    HStack(spacing: 6) {
                        Text("Switch profiles with")
                        KeyCaps(["⌃", "⌥", "1"])
                        Text("to")
                        KeyCaps(["5"])
                    }
                }
                .toggleStyle(PanelToggleStyle())
                .accessibilityLabel("Switch profiles with Control, Option and 1 to 5")
                PanelNote(state.shortcutProblem ?? "Works in every app. The five shortcuts are then not available to other apps.")
            }
            PanelSection("Links") {
                VStack(spacing: 7) {
                    FactRow("Switch to profile 2", "aw620m://profile/2")
                    FactRow("Next or previous profile", "aw620m://profile/next")
                    FactRow("Use DPI stage 3", "aw620m://dpi/3")
                }
                PanelNote("Open them from Shortcuts, a Stream Deck or a script.")
            }
            PanelSection("Startup") {
                Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                    .toggleStyle(PanelToggleStyle())
                if let note = loginItem.note { PanelNote(note) }
            }
            PanelSection("Backup") {
                PanelNote("The mouse cannot report its light and its keyboard keys. A file keeps them, and brings them to another Mac.")
                HStack(spacing: Space.small) {
                    Button("Export all profiles…") { ProfileFiles.exportAll(from: coordinator) }
                    Button("Import…") { ProfileFiles.chooseAndImport(into: coordinator) }
                }
                .buttonStyle(.quiet)
            }
            PanelSection("About") {
                VStack(spacing: 7) {
                    FactRow("Version", Diagnostics.appVersion)
                }
                Button(didCopyDiagnostics ? "Copied" : "Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Diagnostics.report(state), forType: .string)
                    didCopyDiagnostics = true
                }
                .buttonStyle(.quiet)
                .task(id: didCopyDiagnostics) {
                    try? await Task.sleep(for: .seconds(2))
                    didCopyDiagnostics = false
                }
                PanelNote("For a bug report: versions, the connection and the last messages of the app. No serial number and no names.")
            }
        }
        .onAppear { loginItem.refresh() }
    }

    private func preference<Value>(_ keyPath: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(
            get: { state.preferences[keyPath: keyPath] },
            set: { value in coordinator.updatePreferences { $0[keyPath: keyPath] = value } }
        )
    }
}
