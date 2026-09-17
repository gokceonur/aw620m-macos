import Foundation

/// A parsed `c0 0a` battery/status report. See `docs/protocol.md` §4.
public struct StatusReport: Sendable, Hashable {
    /// Battery level in percent, 0…100.
    public let batteryPercent: Int
    /// True when the dongle has an RF link to the mouse. A successful `c0 0a` reply implies it:
    /// without a link the dongle answers `fa 0d` instead (verified). The decompiled "connected"
    /// byte at wire[4] stays 0 on a linked mouse, so it is not used.
    public let isMouseLinked: Bool
    public let isCharging: Bool
    public let isQuickCharging: Bool
    public let isBatteryCritical: Bool
    public let isEnduranceMode: Bool
    /// The full report.
    public let raw: [UInt8]

    public init(
        batteryPercent: Int,
        isMouseLinked: Bool,
        isCharging: Bool,
        isQuickCharging: Bool = false,
        isBatteryCritical: Bool = false,
        isEnduranceMode: Bool = false,
        raw: [UInt8]
    ) {
        self.batteryPercent = batteryPercent
        self.isMouseLinked = isMouseLinked
        self.isCharging = isCharging
        self.isQuickCharging = isQuickCharging
        self.isBatteryCritical = isBatteryCritical
        self.isEnduranceMode = isEnduranceMode
        self.raw = raw
    }

    /// Parses a `c0 0a` report. Level offset verified on hardware (`01-readback-status.jsonl`);
    /// charging, critical and endurance offsets come from the Windows `GetRFBatteryStatus` reader.
    /// Returns nil for other reports, short reports, failed replies, or a level above 100.
    public static func parse(_ bytes: [UInt8]) -> StatusReport? {
        typealias O = ProtocolConstants.BatteryOffset
        guard bytes.count > O.enduranceMode,
              bytes[ProtocolConstants.Offset.family] == ProtocolConstants.Family.get,
              bytes[ProtocolConstants.Offset.sub] == ProtocolConstants.Sub.battery,
              bytes[ProtocolConstants.Offset.replyStatus] != ProtocolConstants.replyFailed
        else { return nil }
        let level = Int(bytes[O.level])
        guard level <= 100 else { return nil }
        let charging = bytes[O.charging]
        return StatusReport(
            batteryPercent: level,
            isMouseLinked: true,
            isCharging: charging == ProtocolConstants.ChargingCode.charging
                || charging == ProtocolConstants.ChargingCode.quickCharging
                || charging == ProtocolConstants.ChargingCode.quickCharging2,
            isQuickCharging: charging == ProtocolConstants.ChargingCode.quickCharging
                || charging == ProtocolConstants.ChargingCode.quickCharging2,
            isBatteryCritical: bytes[O.critical] == 1,
            isEnduranceMode: bytes[O.enduranceMode] == 1,
            raw: bytes
        )
    }

    public static func parse(_ data: Data) -> StatusReport? {
        parse([UInt8](data))
    }
}
