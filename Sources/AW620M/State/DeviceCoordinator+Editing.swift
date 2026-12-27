import AW620MKit
import Foundation

/// Changing the draft, undo and redo, and writing it to the mouse.
extension DeviceCoordinator {
    /// Every change that the user makes to the active profile goes through here, so that it can be
    /// undone, shows its light on the mouse and is still there after a restart.
    /// - Parameter isWhole: True for a change of many things at once, such as Revert or a file. It is
    ///   a step of its own for undo; quick changes of one control are merged into one step.
    func edit(isWhole: Bool = false, _ change: (inout MouseSettings) -> Void) {
        let before = state.draft
        var after = before
        change(&after)
        guard after != before else { return }
        if isWhole { state.history.endStep() }
        state.history.record(from: before, to: after, at: Date())
        if isWhole { state.history.endStep() }
        replaceDraft(with: after)
    }

    func undo() {
        guard let settings = state.history.undo(state.draft) else { return }
        replaceDraft(with: settings)
    }

    func redo() {
        guard let settings = state.history.redo(state.draft) else { return }
        replaceDraft(with: settings)
    }

    /// Back to the profile as it was applied last. This is an edit too, so it can be undone.
    func revertDraft() {
        let active = state.library.active
        edit(isWhole: true) { $0 = Self.editable(active) }
    }

    private func replaceDraft(with settings: MouseSettings) {
        let old = state.draft.lighting
        state.draft = namingButtons(of: settings)
        for (zone, setting) in settings.lighting where setting != old[zone] { preview(setting, on: zone) }
        saveEditsTask?.cancel()
        saveEditsTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.saveEdits() }
        }
    }

    /// A button without an entry is one that the app knows nothing about. Undo can lead back there from
    /// an action that is on the mouse by now. The mouse needs a command to give that action up, so the
    /// button gets the factory function.
    private func namingButtons(of settings: MouseSettings) -> MouseSettings {
        var result = settings
        let known = (state.deviceSettings ?? state.library.active.settings).buttons
        for button in ButtonID.assignable where result.buttons[button] == nil && known[button] ?? .factoryDefault != .factoryDefault {
            result.buttons[button] = .factoryDefault
        }
        return result
    }

    private func preview(_ setting: LightingSetting, on zone: LightingZone) {
        // Not reachable, or on its way to another slot, which must not get this light. The draft
        // still changes, and `showDraftLighting` writes it later.
        guard state.isLinked, state.switchingToSlot == nil else { return }
        previews.show(setting, on: zone)
    }

    /// Shows the draft's light on the mouse, where the mouse shows something else.
    func showDraftLighting() {
        for (zone, setting) in state.draft.lighting where setting != previews.shown[zone] ?? state.library.active.settings.lighting[zone] {
            preview(setting, on: zone)
        }
    }

    // MARK: DPI stage

    /// The stage in use is not an edit: the mouse changes it at once, like its own DPI buttons do.
    func selectDPIStage(_ index: Int) async {
        guard DPIStages(values: state.draft.dpi.values, activeIndex: index).activeIndex == index else { return }
        guard state.isLinked else {
            // Nothing to write to yet. The choice stays in the draft, for Apply.
            state.draft.dpi.activeIndex = index
            return
        }
        do {
            try await device.selectDPIStage(index)
            state.deviceSettings?.dpi.activeIndex = index
            state.draft.dpi.activeIndex = index
            state.library.active.settings.dpi.activeIndex = index
            clearProblem()
            saveLibrary()
        } catch {
            report(error, while: .selectingStage)
        }
    }

    /// The user asked for a stage from another program. Like a press of the DPI button, it shows a
    /// note on screen.
    func requestDPIStage(_ index: Int) async {
        guard state.isReady else { return }
        await selectDPIStage(index)
        guard state.draft.dpi.activeIndex == index, state.preferences.showsOverlay else { return }
        showOverlay?(.dpiStage(index: index, value: state.draft.dpi.activeValue, accent: state.accentColor))
    }

    // MARK: Apply

    func applyDraft() async {
        guard let current = state.deviceSettings, !state.isBusy else { return }
        // The mouse can already hold what the draft says while the library does not, for example
        // after a DPI stage was changed on the mouse. Then only the library needs the update.
        let written = state.draft
        let diff = MouseSettings.diff(from: current, to: written)
        state.isApplying = true
        previews.cancel()
        do {
            // Write into the profile the mouse is using now. Windows always forces profile 1; a mouse
            // that never met AWCC runs on profile 0, and forcing 1 would change its look and DPI.
            let profile = state.deviceInformation?.currentProfile ?? state.library.activeSlot
            try await device.apply(diff, profileIndex: profile)
            state.deviceSettings = written
            previews.didWrite(diff.lighting)
            state.library.active.settings = written
            // The diff of a profile that was never written holds all three zones, so from here on
            // the mouse holds the whole profile.
            state.library.active.isSynced = true
            state.library.active.isLightingOnMouse = true
            state.isMouseIncomplete = false
            state.lastSyncDate = Date()
            state.appliedCount += 1
            clearProblem()
            saveLibrary()
        } catch {
            report(error, while: .applying)
            // Some of the packets may have arrived. Nobody knows which, so the mouse is read again.
            state.isMouseIncomplete = true
            state.deviceSettings = nil
        }
        state.isApplying = false
        saveEdits()
        // An edit made while the packets were on their way.
        showDraftLighting()
        if state.isMouseIncomplete, state.isLinked { await loadFromDevice() }
        await selectPendingProfile()
    }

    // MARK: Edits that wait

    /// Puts the edits of the active profile aside, before another profile becomes active.
    func holdEdits() {
        let active = state.library.active
        guard state.hasUnappliedEdits else { return }
        state.heldEdits[active.slot] = HeldEdits(base: Self.editable(active), draft: state.draft)
    }

    /// Brings back the edits that wait for the active profile.
    func restoreEdits() {
        guard let held = state.heldEdits.removeValue(forKey: state.library.activeSlot) else { return }
        state.draft = held.draft.rebased(from: held.base, onto: Self.editable(state.library.active))
    }

    func saveEdits() {
        saveEditsTask?.cancel()
        var all = state.heldEdits
        if state.hasUnappliedEdits {
            all[state.library.activeSlot] = HeldEdits(base: Self.editable(state.library.active), draft: state.draft)
        }
        do {
            try files.save(edits: all)
        } catch {
            report(error, while: .saving)
        }
    }
}
