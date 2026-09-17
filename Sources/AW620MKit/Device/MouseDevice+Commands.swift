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

    /// Reads everything the device can report: DPI, polling rate, buttons. Lighting cannot be read
    /// back (§8), so `lighting` stays empty.
    func readSettings(information: DeviceInformation? = nil) async throws -> MouseSettings {
        let info: DeviceInformation
        if let information { info = information } else { info = try await readDeviceInformation() }
        let map = try await readButtonMap()
        var buttons: [ButtonID: ButtonAction] = [:]
        for button in ButtonID.allCases {
            if let action = ButtonAction.from(functionCode: map.functionCode(for: button)) {
                buttons[button] = action
            }
        }
        return MouseSettings(
            profileIndex: info.currentProfile,
            dpi: info.dpi,
            pollingRate: info.pollingRate ?? .hz1000,
            lighting: [:],
            buttons: buttons
        )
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
    func apply(_ diff: MouseSettings.Diff, profileIndex: Int) async throws {
        guard !diff.isEmpty else { return }
        // Profile 0 (a mouse that never met AWCC) cannot be selected; writes go to it directly.
        if ProtocolConstants.selectableProfiles.contains(profileIndex) {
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
        for (button, action) in diff.buttons.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for command in action.commands(for: button) {
                try await run(command)
            }
            try await run(.saveButton(slot: action.macroSlot(button)))
        }
    }

    /// §12: factory reset. Callers must confirm with the user first.
    func factoryReset() async throws {
        try await run(.resetDefaults)
    }
}
