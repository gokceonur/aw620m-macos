import AW620MKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Rules of the form "while this app is in front, use that profile".
struct AppsTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    private var preferences: AppPreferences { state.preferences }

    var body: some View {
        PanelScroll {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Switch profiles by app", isOn: Binding(
                    get: { preferences.isAutomationEnabled },
                    set: { value in coordinator.updatePreferences { $0.isAutomationEnabled = value } }
                ))
                .toggleStyle(PanelToggleStyle())
                .font(.headline)
                PanelNote("When an app from this list comes to the front, the mouse takes its profile. In every other app it goes back to the one you had before. A profile you pick yourself always wins.")
            }
            VStack(spacing: 2) {
                ForEach(preferences.rules) { rule in
                    RuleRow(rule: rule, profiles: state.library.profiles, isActive: state.automation.activeRule == rule) { slot in
                        coordinator.updatePreferences { $0.setRule(ProfileRule(bundleIdentifier: rule.bundleIdentifier, appName: rule.appName, slot: slot)) }
                    } remove: {
                        coordinator.updatePreferences { $0.rules.removeAll { $0.id == rule.id } }
                    }
                }
                AddRuleMenu(existing: Set(preferences.rules.map(\.bundleIdentifier))) { identifier, name in
                    coordinator.updatePreferences {
                        $0.setRule(ProfileRule(bundleIdentifier: identifier, appName: name, slot: state.library.activeSlot))
                    }
                }
                .padding(.top, preferences.rules.isEmpty ? 0 : 8)
            }
            .disabled(!preferences.isAutomationEnabled)
            .opacity(preferences.isAutomationEnabled ? 1 : 0.5)
            if let slot = state.pendingAutomationSlot {
                PanelNote(state.hasUnappliedEdits
                    ? "Waiting to switch to \(state.library[slot].displayName) until you apply or revert your changes."
                    : "Switches to \(state.library[slot].displayName) as soon as the mouse is awake.")
            }
        }
    }
}

private struct RuleRow: View {
    let rule: ProfileRule
    let profiles: [MouseProfile]
    let isActive: Bool
    let setSlot: (Int) -> Void
    let remove: () -> Void

    private var applicationURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: rule.bundleIdentifier)
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let url = applicationURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                } else {
                    Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary).padding(3)
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                Text(rule.appName).lineLimit(1)
                if applicationURL == nil {
                    Text("Not installed").font(.caption).foregroundStyle(.secondary)
                } else if isActive {
                    Text("In front now").font(.caption).foregroundStyle(.tint)
                }
            }
            Spacer(minLength: 8)
            Picker("Profile for \(rule.appName)", selection: Binding(get: { rule.slot }, set: { setSlot($0) })) {
                ForEach(profiles) { Text($0.displayName).tag($0.slot) }
            }
            .labelsHidden()
            .frame(width: 130)
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove this rule")
                .accessibilityLabel("Remove the rule for \(rule.appName)")
        }
        .padding(.vertical, 5)
    }
}

/// Running apps first, because the app in question is usually open; any other one through a panel.
private struct AddRuleMenu: View {
    let existing: Set<String>
    let add: (_ bundleIdentifier: String, _ name: String) -> Void

    private var runningApps: [(id: String, name: String, icon: NSImage?)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current }
            .compactMap { app in
                guard let id = app.bundleIdentifier, let name = app.localizedName, !existing.contains(id) else { return nil }
                return (id, name, app.icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Menu {
            Section("Open apps") {
                ForEach(runningApps, id: \.id) { app in
                    Button { add(app.id, app.name) } label: {
                        if let icon = app.icon { Image(nsImage: icon) }
                        Text(app.name)
                    }
                }
            }
            Divider()
            Button("Choose another app…", action: choose)
        } label: {
            Label("Add an app", systemImage: "plus")
        }
        .fixedSize()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK, let url = panel.url, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return }
        add(id, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
    }
}
