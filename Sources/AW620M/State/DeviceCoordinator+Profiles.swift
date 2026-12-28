import AW620MKit
import Foundation

/// Switching between the five profiles, by hand, by button, by app or from another program.
///
/// The app keeps one `MouseProfile` per onboard slot. Switching makes the mouse match the stored
/// profile (`MouseDevice.activateProfile`). Edits that were not applied stay with their profile and
/// come back with it.
extension DeviceCoordinator {
    // MARK: Switching

    /// The user picked a profile in one of the app's own windows.
    func selectProfile(_ slot: Int) async {
        state.automation.userSelectedProfile()
        state.pendingSlot = nil
        guard slot != state.upcomingSlot else { return }
        guard !state.isBusy else {
            state.pendingSlot = slot
            return
        }
        await activateProfile(slot)
        await selectPendingProfile()
    }

    /// The user asked for a profile from somewhere else: a global shortcut or a link. When the mouse
    /// cannot take it now, it gets the profile as soon as it can. The last request wins.
    func requestProfile(_ slot: Int) async {
        guard ProfileLibrary.slots.contains(slot) else { return }
        state.automation.userSelectedProfile()
        guard slot != state.upcomingSlot else {
            state.pendingSlot = nil
            if state.switchingToSlot == nil { announceProfile() }
            return
        }
        state.pendingSlot = slot
        await selectPendingProfile()
    }

    func requestProfile(stepping offset: Int) async {
        await requestProfile(ProfileLibrary.slot(stepping: state.pendingSlot ?? state.upcomingSlot, by: offset))
    }

    /// Makes the mouse match the profile. Callers follow with `selectPendingProfile`, because another
    /// profile may have been asked for in the meantime.
    private func activateProfile(_ slot: Int) async {
        guard ProfileLibrary.slots.contains(slot), !state.isBusy else { return }
        previews.cancel()
        state.switchingToSlot = slot
        do {
            let activation = try await device.activateProfile(state.library[slot])
            holdEdits()
            var profile = state.library[slot]
            profile.settings = activation.settings
            profile.isSynced = true
            profile.isLightingOnMouse = true
            state.library[slot] = profile
            state.library.activeSlot = slot
            state.deviceInformation = activation.information
            state.deviceSettings = activation.settings
            state.isMouseIncomplete = false
            state.draft = Self.editable(profile)
            state.history.removeAll()
            previews.didWrite(activation.settings.lighting)
            restoreEdits()
            state.lastSyncDate = Date()
            clearProblem()
            saveLibrary()
            saveEdits()
        } catch {
            report(error, while: .switchingProfile)
        }
        state.switchingToSlot = nil
        showDraftLighting()
    }

    /// Selects `pendingSlot`, if the mouse can take it now. Called again whenever something that was
    /// in the way may be gone: the mouse woke up, or another operation ended.
    func selectPendingProfile() async {
        while let slot = state.pendingSlot, state.isReady {
            if slot != state.library.activeSlot { await activateProfile(slot) }
            // After a failure the slot stays pending; the next status report tries again.
            guard state.library.activeSlot == slot else { return }
            // Another profile may have been asked for during the switch. Then this one was not the last.
            if state.pendingSlot == slot {
                state.pendingSlot = nil
                announceProfile()
            }
        }
    }

    /// The mouse is on another slot than the app thought: a button with "Next profile", another
    /// tool, or a switch that was interrupted halfway.
    func followMouse(to slot: Int) async {
        if slot != state.pendingSlot { state.automation.userSelectedProfile() }
        state.pendingSlot = nil
        await activateProfile(slot)
        if state.library.activeSlot == slot, state.pendingSlot == nil { announceProfile() }
        await selectPendingProfile()
    }

    private func announceProfile() {
        guard state.preferences.showsOverlay else { return }
        let profile = state.activeProfile
        let settings = state.displayedSettings(for: profile)
        showOverlay?(.profile(name: profile.displayName, detail: profile.summary(showing: settings), lighting: settings.lighting, finish: state.finish))
    }

    // MARK: By app

    /// Another app came to the front. The app's own windows do not count, so the profile that is
    /// being edited does not change under the user.
    func appBecameActive(_ bundleIdentifier: String?) {
        automationTask?.cancel()
        guard state.preferences.isAutomationEnabled, !state.preferences.rules.isEmpty else { return }
        automationTask = Task { [weak self, automationDelay] in
            try? await Task.sleep(for: automationDelay)
            guard let self, !Task.isCancelled else { return }
            // Only the waiting can be cancelled. The switch runs in a task of its own: a switch that
            // stops halfway leaves the mouse on a slot that the app does not know about.
            Task { await self.follow(bundleIdentifier) }
        }
    }

    private func follow(_ bundleIdentifier: String?) async {
        // A profile that the user asked for while the mouse slept counts as the current one.
        let current = state.pendingSlot ?? state.upcomingSlot
        let target = state.automation.appBecameActive(bundleIdentifier, rules: state.preferences.rules, currentSlot: current)
        state.pendingSlot = target == state.upcomingSlot ? nil : target
        await selectPendingProfile()
    }

    func stopAutomation() {
        automationTask?.cancel()
        // A profile that the user asked for still comes; one that a rule asked for does not.
        if state.automation.activeRule != nil { state.pendingSlot = nil }
        state.automation.reset()
    }

    // MARK: Buttons the app carries out

    /// A button whose function on the mouse is "disabled" was pressed. When the active profile gives
    /// it an action that the app carries out (`ButtonAction.isHandledByApp`), do it now.
    func carryOutAction(of button: ButtonID) {
        guard state.library.active.settings.buttons[button] == .previousProfile else { return }
        // Presses can arrive faster than a profile switch takes, so they are counted and carried out
        // one switch at a time: three fast presses move three profiles, in at most three switches.
        pendingProfileSteps -= 1
        guard profileStepTask == nil else { return }
        profileStepTask = Task { [weak self] in
            while let self, self.pendingProfileSteps != 0 {
                let steps = self.pendingProfileSteps
                self.pendingProfileSteps = 0
                await self.stepProfile(by: steps)
            }
            self?.profileStepTask = nil
        }
    }

    private func stepProfile(by steps: Int) async {
        guard state.deviceSettings != nil, !state.isBusy else { return }
        do {
            // Count from the slot the mouse is on. It can be ahead of the app when a button with the
            // firmware's "Next profile" was pressed a moment ago.
            let info = try await device.readDeviceInformation()
            guard info.isMousePresent else { return }
            state.automation.userSelectedProfile()
            state.pendingSlot = nil
            let target = ProfileLibrary.slot(stepping: info.currentProfile, by: steps)
            await activateProfile(target)
            if state.library.activeSlot == target, state.pendingSlot == nil { announceProfile() }
            await selectPendingProfile()
        } catch {
            report(error, while: .switchingProfile)
        }
    }

    // MARK: Changing profiles

    func renameProfile(_ slot: Int, to name: String) {
        guard state.library[slot].name != name else { return }
        state.library[slot].name = name
        saveLibrary()
    }

    /// Loads settings into the draft of the active profile. The user still has to apply them; the
    /// light shows on the mouse right away, like every edit of it.
    private func loadIntoDraft(_ settings: MouseSettings) {
        let slot = state.library.activeSlot
        edit(isWhole: true) { draft in
            var new = Self.editable(MouseProfile(slot: slot, settings: settings))
            new.dpi.activeIndex = draft.dpi.activeIndex
            // A button that the source does not mention has its factory function there. That needs an
            // entry only where the button does something else now.
            for button in ButtonID.assignable where new.buttons[button] == nil && state.action(of: button) != .factoryDefault {
                new.buttons[button] = .factoryDefault
            }
            for button in ButtonID.assignable where new.buttons[button] == nil { new.buttons[button] = draft.buttons[button] }
            new.buttons[.left] = draft.buttons[.left]
            draft = new
        }
    }

    func copySettings(fromSlot slot: Int) {
        loadIntoDraft(state.library[slot].settings)
    }

    /// The default look and speed of this slot, and the factory function on every button.
    func resetActiveProfile() {
        loadIntoDraft(MouseProfile.factoryDefault(slot: state.library.activeSlot).settings)
    }

    /// Gives every other profile the button assignments of the active profile. The mouse keeps one
    /// button map per onboard slot, so each profile receives them when it becomes active.
    func copyButtonsToAllProfiles() {
        let buttons = state.library.active.settings.buttons
        for slot in ProfileLibrary.slots where slot != state.library.activeSlot {
            state.library[slot].settings.buttons = buttons
        }
        saveLibrary()
    }

    /// Erases the mouse and puts the app's profiles back to their defaults. Names are kept.
    func factoryReset() async {
        guard !state.isBusy else { return }
        // A status report in the middle must not bring an old profile back.
        state.isResetting = true
        previews.forget()
        do {
            try await device.factoryReset()
            try? await Task.sleep(for: .milliseconds(500))
            let names = state.library.profiles.map { ($0.slot, $0.name) }
            state.library = .factoryDefault
            for (slot, name) in names { state.library[slot].name = name }
            previews.forget()
            state.history.removeAll()
            state.heldEdits.removeAll()
            state.pendingSlot = nil
            state.isMouseIncomplete = false
            state.deviceSettings = nil
            state.draft = Self.editable(state.library.active)
            saveLibrary()
            saveEdits()
        } catch {
            report(error, while: .resetting)
        }
        state.isResetting = false
        if state.deviceSettings == nil { await loadFromDevice() }
    }

    // MARK: Files

    /// The profiles as they look in the window, edits included.
    func document(slots: [Int]) -> ProfileDocument {
        ProfileDocument(
            slots.map { slot in
                var profile = state.library[slot]
                profile.settings = state.displayedSettings(for: profile)
                return profile
            })
    }

    /// Puts a file into the app. One profile goes into the draft of the active profile. A backup
    /// replaces the other profiles at once, because nothing is written to the mouse for them, and
    /// the active one becomes a draft too: the user sees it before it is applied.
    func load(_ document: ProfileDocument) {
        let active = state.library.activeSlot
        if document.profiles.count > 1 {
            for entry in document.profiles where entry.slot != active {
                state.library[entry.slot] = MouseProfile(slot: entry.slot, name: entry.name, settings: entry.settings, isSynced: true)
                state.heldEdits[entry.slot] = nil
            }
            saveEdits()
        }
        guard let entry = document.profiles.count == 1 ? document.profiles.first : document.profiles.first(where: { $0.slot == active }) else {
            saveLibrary()
            return
        }
        if document.profiles.count > 1 || state.activeProfile.name.isEmpty { state.library[active].name = entry.name }
        saveLibrary()
        loadIntoDraft(entry.settings)
    }
}
