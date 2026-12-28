import AW620MKit
import SwiftUI

/// The menus of the app. They show while the settings window is open, and their shortcuts work in it.
///
/// The items that depend on the state are views of their own, so that each group follows only what it
/// shows.
struct AppCommands: Commands {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    let settings: SettingsWindowController

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { settings.show(tab: .general) }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .saveItem) { FileItems(state: state, coordinator: coordinator) }
        CommandGroup(replacing: .undoRedo) { UndoItems(state: state, coordinator: coordinator) }
        CommandGroup(replacing: .toolbar) { SectionItems(settings: settings) }
        CommandMenu("Profile") { ProfileItems(state: state, coordinator: coordinator) }
        CommandGroup(replacing: .help) {}
    }
}

private struct FileItems: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Button("Apply Changes") { Task { await coordinator.applyDraft() } }
            .keyboardShortcut("s")
            .disabled(!state.needsApply || !state.isReady)
        Button("Revert Changes") { coordinator.revertDraft() }
            .disabled(!state.hasUnappliedEdits || state.isApplying)
        Divider()
        Button("Export All Profiles…") { ProfileFiles.exportAll(from: coordinator) }
        Button("Import…") { ProfileFiles.chooseAndImport(into: coordinator) }
            .keyboardShortcut("o")
        Divider()
        // `.saveItem` holds the standard item too, so replacing the group took it away.
        Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
            .keyboardShortcut("w")
    }
}

private struct UndoItems: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Button("Undo") { coordinator.undo() }
            .keyboardShortcut("z")
            .disabled(!state.history.canUndo)
        Button("Redo") { coordinator.redo() }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!state.history.canRedo)
    }
}

private struct SectionItems: View {
    let settings: SettingsWindowController

    var body: some View {
        ForEach(Array(SettingsTab.allCases.enumerated()), id: \.element) { index, tab in
            Button(tab.title) { settings.show(tab: tab) }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
        }
        Divider()
        Button("Next Section") { settings.selection.selectTab(offset: 1) }
            .keyboardShortcut(.tab, modifiers: .control)
        Button("Previous Section") { settings.selection.selectTab(offset: -1) }
            .keyboardShortcut(.tab, modifiers: [.control, .shift])
    }
}

private struct ProfileItems: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        ForEach(state.library.profiles) { profile in
            Toggle(
                profile.displayName,
                isOn: Binding(
                    get: { profile.slot == state.library.activeSlot },
                    set: { _ in Task { await coordinator.selectProfile(profile.slot) } }
                )
            )
            .keyboardShortcut(KeyEquivalent(Character("\(profile.slot)")))
            .disabled(!state.isReady)
        }
        Divider()
        ActiveProfileActions(state: state, coordinator: coordinator)
    }
}
