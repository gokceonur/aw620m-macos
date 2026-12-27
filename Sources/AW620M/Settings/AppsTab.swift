import AW620MKit
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Rules of the form "while this app is in front, use that profile".
struct AppsTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var isDropTarget = false

    private var preferences: AppPreferences { state.preferences }

    var body: some View {
        PanelScroll {
            if preferences.rules.isEmpty {
                EmptyPanel(
                    symbol: "square.grid.2x2",
                    title: "A profile for each app",
                    message: "Give a game its own DPI, light and buttons. The mouse takes that profile while the game is in front, and goes back afterwards."
                ) {
                    AddRuleMenu(existing: [], add: addRule).buttonStyle(.accent)
                    Text("or drop an app here").font(.note).foregroundStyle(.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: Space.small) {
                    Toggle(
                        "Switch profiles by app",
                        isOn: Binding(
                            get: { preferences.isAutomationEnabled },
                            set: { value in coordinator.updatePreferences { $0.isAutomationEnabled = value } }
                        )
                    )
                    .toggleStyle(PanelToggleStyle())
                    .font(.sectionTitle)
                    PanelNote("An app from this list brings its profile while it is in front. A profile you pick yourself always wins.")
                }
                VStack(spacing: Space.small) {
                    ForEach(preferences.rules) { rule in
                        RuleRow(rule: rule, profiles: state.library.profiles, isActive: state.automation.activeRule == rule) { slot in
                            coordinator.updatePreferences { $0.setRule(ProfileRule(bundleIdentifier: rule.bundleIdentifier, appName: rule.appName, slot: slot)) }
                        } remove: {
                            coordinator.updatePreferences { $0.rules.removeAll { $0.id == rule.id } }
                        }
                    }
                    AddRuleMenu(existing: Set(preferences.rules.map(\.bundleIdentifier)), add: addRule)
                        .buttonStyle(.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Space.tight)
                }
                .disabled(!preferences.isAutomationEnabled)
                .opacity(preferences.isAutomationEnabled ? 1 : 0.5)
                .motion(Motion.standard, value: preferences.rules)
                if let slot = state.pendingSlot {
                    PanelNote("Switches to \(state.library[slot].displayName) as soon as the mouse is awake.")
                }
            }
        }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: Radius.card).strokeBorder(.tint, lineWidth: 2).padding(Space.small).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let apps = urls.filter { $0.pathExtension == "app" }
            for url in apps { addRule(at: url) }
            return !apps.isEmpty
        } isTargeted: {
            isDropTarget = $0
        }
    }

    private func addRule(_ identifier: String, _ name: String) {
        coordinator.updatePreferences {
            $0.setRule(ProfileRule(bundleIdentifier: identifier, appName: name, slot: state.library.activeSlot))
        }
    }

    private func addRule(at url: URL) {
        guard let identifier = Bundle(url: url)?.bundleIdentifier, identifier != Bundle.main.bundleIdentifier else { return }
        addRule(identifier, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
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
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(rule.appName).lineLimit(1)
                if applicationURL == nil {
                    Text("Not installed").font(.note).foregroundStyle(.secondary)
                } else if isActive {
                    Text("Holds the mouse now").font(.note).foregroundStyle(.tint)
                }
            }
            Spacer(minLength: Space.small)
            if let profile = profiles.first(where: { $0.slot == rule.slot }) {
                ProfileSwatch(lighting: profile.settings.lighting)
            }
            Picker("Profile for \(rule.appName)", selection: Binding(get: { rule.slot }, set: { setSlot($0) })) {
                ForEach(profiles) { Text($0.displayName).tag($0.slot) }
            }
            .labelsHidden()
            .frame(width: 118)
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove this rule")
                .accessibilityLabel("Remove the rule for \(rule.appName)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(ControlSurface(isSelected: isActive))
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
                    Button {
                        add(app.id, app.name)
                    } label: {
                        if let icon = app.icon { Image(nsImage: icon) }
                        Text(app.name)
                    }
                }
            }
            Divider()
            Button("Choose Another App…", action: choose)
        } label: {
            Label("Add an app", systemImage: "plus")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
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
