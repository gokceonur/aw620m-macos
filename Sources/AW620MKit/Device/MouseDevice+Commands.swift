import Foundation

public extension MouseDevice {
    /// Asks the dongle for a status report and returns it. Also updates `lastStatus`.
    @discardableResult
    func requestStatus() async throws -> StatusReport {
        // While the mouse is off or asleep the dongle answers `fa 0d`; `run` turns that into `mouseAsleep`.
        let replies = try await run(.requestStatus)
        guard let bytes = replies.last, let status = StatusReport.parse(bytes) else {
            throw DeviceError.badReply(replies.last ?? [])
        }
        return status
    }

    func requestRFLink() async throws -> RFLinkReport {
        let replies = try await run(.requestRFLink)
        guard let bytes = replies.last, let link = RFLinkReport.parse(bytes) else {
            throw DeviceError.badReply(replies.last ?? [])
        }
        return link
    }

    /// §5: firmware versions, active profile, polling rate and DPI stages.
    func readDeviceInformation() async throws -> DeviceInformation {
        let replies = try await run(.readDeviceInformation)
        guard let bytes = replies.last, let info = DeviceInformation.parse(bytes) else {
            throw DeviceError.badReply(replies.last ?? [])
        }
        return info
    }

    /// §9: function code per button.
    func readButtonMap() async throws -> ButtonMap {
        let replies = try await run(.readButtonMap)
        guard let bytes = replies.last, let map = ButtonMap.parse(bytes) else {
            throw DeviceError.badReply(replies.last ?? [])
        }
        return map
    }

    /// Reads everything the device can report: DPI, polling rate, buttons, and the function codes
    /// that only the stored settings can explain. Lighting cannot be read back (§8), so `lighting`
    /// stays empty.
    func readSnapshot() async throws -> DeviceSnapshot {
        let info = try await readDeviceInformation()
        // While the mouse sleeps the dongle answers `c0 00` itself, with every DPI stage at 0.
        guard info.isMousePresent else { throw DeviceError.mouseAsleep }
        let map = try await readButtonMap()
        var buttons: [ButtonID: ButtonAction] = [:]
        var opaque: [ButtonID: UInt8] = [:]
        for button in ButtonAction.physicalButtons {
            let code = map.functionCode(for: button)
            if let action = ButtonAction.from(functionCode: code) {
                buttons[button] = action
            } else {
                opaque[button] = code
            }
        }
        let settings = MouseSettings(
            profileIndex: info.currentProfile,
            dpi: info.dpi,
            pollingRate: info.pollingRate ?? .hz1000,
            lighting: [:],
            buttons: buttons
        )
        return DeviceSnapshot(information: info, settings: settings, opaqueFunctionCodes: opaque)
    }

    // MARK: Write-through actions (no save)

    func selectProfile(_ index: Int) async throws {
        try await run(.selectProfile(UInt8(clamping: index)))
    }

    /// §6: switch the active DPI stage without touching the stage values.
    func selectDPIStage(_ index: Int) async throws {
        try await run(.setActiveDPIStage(UInt8(clamping: index)))
    }

    /// §8: show a lighting setting on one zone without saving it.
    func previewLighting(_ zone: LightingZone, _ setting: LightingSetting) async throws {
        try await run(.setLighting(zone, setting))
    }

    // MARK: Apply + commit

    /// Writes only what changed, then saves each touched area once (§10 "Apply").
    /// Windows selects profile 1 before every batch; we select `profileIndex`, the active one.
    /// Keyboard keys go to the macro slot that belongs to `profileIndex` and the button.
    func apply(_ diff: MouseSettings.Diff, profileIndex: Int, selectingProfile: Bool = true) async throws {
        guard !diff.isEmpty else { return }
        // Profile 0 (a mouse that never met AWCC) cannot be selected; writes go to it directly.
        if selectingProfile, ProtocolConstants.selectableProfiles.contains(profileIndex) {
            try await selectProfile(profileIndex)
        }
        if let dpi = diff.dpi {
            try await run(.setDPI(dpi))
        }
        if let rate = diff.pollingRate {
            try await run(.setPollingRate(rate))
        }
        if diff.touchesProfileSettings {
            try await run(.saveSettings)
        }
        if !diff.lighting.isEmpty {
            for (zone, setting) in diff.lighting.sorted(by: { $0.key.ledIndex < $1.key.ledIndex }) {
                try await run(.setLighting(zone, setting))
            }
            try await run(.saveLighting)
        }
        // Never the left button (§9), whatever the settings say.
        let buttons = diff.buttons.filter { ButtonID.assignable.contains($0.key) }
        for (button, action) in buttons.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for command in action.commands(for: button, profile: profileIndex) {
                try await run(command)
            }
            try await run(.saveButton(slot: action.macroSlot(for: button, profile: profileIndex)))
        }
    }

    // MARK: Profiles

    /// Selects onboard profile `profile.slot` and makes the mouse match it (§10).
    ///
    /// It is not verified that the firmware keeps separate DPI, button and lighting data per slot,
    /// so the result must not depend on it:
    /// 1. select the slot and read what the mouse reports for it;
    /// 2. a profile that never met the mouse (`isSynced == false`) takes DPI, polling rate and
    ///    buttons from the mouse; a synced profile wins, and the difference is written and saved;
    /// 3. the three lighting zones are always written, because lighting cannot be read back. They
    ///    are not saved with `40 60`: zone writes persist without it, and a switch should be cheap.
    func activateProfile(_ profile: MouseProfile) async throws -> ProfileActivation {
        try await selectProfile(profile.slot)
        let snapshot = try await readSnapshot()
        let target =
            profile.isSynced
            ? profile.settings
            : profile.settings.adoptingDeviceValues(
                of: snapshot.merged(with: profile.settings, lightingIsOnMouse: false),
                keepingStoredButtons: true
            )
        let current = snapshot.merged(with: profile.settings, lightingIsOnMouse: false)
        var diff = MouseSettings.diff(from: current, to: target)
        diff.lighting = [:]
        try await apply(diff, profileIndex: profile.slot, selectingProfile: false)
        try await writeLighting(target.lighting)
        let information = diff.touchesProfileSettings ? try await readDeviceInformation() : snapshot.information
        var settings = target
        settings.profileIndex = profile.slot
        // A button that the profile says nothing about does what the mouse reports for it.
        settings.buttons.merge(current.buttons) { stored, _ in stored }
        return ProfileActivation(information: information, settings: settings, written: diff)
    }

    /// Writes lighting zones in LED order without the save packet.
    func writeLighting(_ lighting: [LightingZone: LightingSetting]) async throws {
        for (zone, setting) in lighting.sorted(by: { $0.key.ledIndex < $1.key.ledIndex }) {
            try await run(.setLighting(zone, setting))
        }
    }

    /// §12: factory reset. Callers must confirm with the user first.
    func factoryReset() async throws {
        try await run(.resetDefaults)
    }
}
