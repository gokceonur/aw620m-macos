import Foundation

/// The `c0 00` device information block. See `docs/protocol.md` §5–§7.
public struct DeviceInformation: Sendable, Hashable {
    public let firmwareVersion: String
    public let productID: Int
    public let currentProfile: Int
    public let pollingRate: PollingRate?
    public let rawReportRate: UInt8
    public let sensorSnap: UInt8
    public let dpi: DPIStages
    public let liftOffDistance: UInt8
    public let rfMouseFirmwareVersion: String
    public let rfDongleFirmwareVersion: String
    public let skuColor: UInt8
    public let isEnduranceMode: Bool
    public let isMotionDetection: Bool
    public let raw: [UInt8]

    /// False for the block the dongle answers while the mouse sleeps: it carries the dongle's own
    /// firmware and product ID, but every DPI stage is 0, which a real mouse never reports
    /// (`docs/captures/08-asleep-info-and-write.jsonl`).
    public var isMousePresent: Bool {
        let start = ProtocolConstants.DeviceInfoOffset.dpiLevels
        let end = start + ProtocolConstants.dpiStageCount * 2
        return raw.count >= end && raw[start..<end].contains { $0 != 0 }
    }

    /// Parses a `c0 00` reply. Returns nil for other reports or failed replies.
    public static func parse(_ bytes: [UInt8]) -> DeviceInformation? {
        typealias O = ProtocolConstants.DeviceInfoOffset
        guard bytes.count >= 36,
              bytes[ProtocolConstants.Offset.family] == ProtocolConstants.Family.get,
              bytes[ProtocolConstants.Offset.sub] == ProtocolConstants.Sub.deviceInformation,
              bytes[ProtocolConstants.Offset.replyStatus] != ProtocolConstants.replyFailed
        else { return nil }
        func version(at offset: Int) -> String {
            bytes[offset..<(offset + 4)].map { String($0, radix: 16, uppercase: true) }.joined(separator: ".")
        }
        var values: [Int] = []
        for stage in 0..<ProtocolConstants.dpiStageCount {
            let offset = O.dpiLevels + stage * 2
            let raw = Int(bytes[offset]) | Int(bytes[offset + 1]) << 8
            values.append(raw * ProtocolConstants.dpiUnit)
        }
        let active = min(Int(bytes[O.activeDPIIndex]), ProtocolConstants.dpiStageCount - 1)
        return DeviceInformation(
            firmwareVersion: version(at: O.firmwareVersion),
            productID: Int(bytes[O.productID]) | Int(bytes[O.productID + 1]) << 8,
            currentProfile: Int(bytes[O.currentProfile]),
            pollingRate: PollingRate(rawValue: bytes[O.reportRate]),
            rawReportRate: bytes[O.reportRate],
            sensorSnap: bytes[O.sensorSnap],
            dpi: DPIStages(values: values, activeIndex: active),
            liftOffDistance: bytes[O.liftOffDistance],
            rfMouseFirmwareVersion: version(at: O.rfMouseFirmware),
            rfDongleFirmwareVersion: version(at: O.rfDongleFirmware),
            skuColor: bytes[O.skuColor],
            isEnduranceMode: bytes[O.enduranceMode] == 1,
            isMotionDetection: bytes[O.motionDetection] == 1,
            raw: bytes
        )
    }
}

/// The `c0 02` button map: one function code per button ID (index 0 = button 1). §9.
public struct ButtonMap: Sendable, Hashable {
    public let functionCodes: [UInt8]
    public let raw: [UInt8]

    public static func parse(_ bytes: [UInt8]) -> ButtonMap? {
        guard bytes.count >= ProtocolConstants.Offset.payload + ProtocolConstants.buttonMapLength,
              bytes[ProtocolConstants.Offset.family] == ProtocolConstants.Family.get,
              bytes[ProtocolConstants.Offset.sub] == ProtocolConstants.Sub.buttonMap,
              bytes[ProtocolConstants.Offset.replyStatus] != ProtocolConstants.replyFailed
        else { return nil }
        let start = ProtocolConstants.Offset.payload
        return ButtonMap(functionCodes: Array(bytes[start..<(start + ProtocolConstants.buttonMapLength)]), raw: bytes)
    }

    public func functionCode(for button: ButtonID) -> UInt8 {
        functionCodes[Int(button.rawValue) - 1]
    }
}

/// A `c0 07` push: which physical button is held, or a DPI stage change. §9.
public struct ButtonEvent: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        /// A button whose function is "disabled" is held. The app may carry out its own action.
        case pressed(ButtonID)
        /// All button positions are zero.
        case released
        case dpiUp
        case dpiDown
        /// Any other non-zero content. Its meaning is not known; the app re-reads `c0 00` after it,
        /// because the mouse may have changed its DPI stage or its profile.
        case other
    }

    public let kind: Kind
    public let raw: [UInt8]

    public static func parse(_ bytes: [UInt8]) -> ButtonEvent? {
        guard bytes.count >= 14,
              bytes[ProtocolConstants.Offset.family] == ProtocolConstants.Family.get,
              bytes[ProtocolConstants.Offset.sub] == ProtocolConstants.Sub.buttonEvent
        else { return nil }
        if ProtocolConstants.dpiUpMarkers.contains(bytes[12]) {
            return ButtonEvent(kind: .dpiUp, raw: bytes)
        }
        if bytes[13] == ProtocolConstants.dpiDownMarker {
            return ButtonEvent(kind: .dpiDown, raw: bytes)
        }
        for index in 0..<10 where bytes[ProtocolConstants.Offset.payload + index] == ProtocolConstants.buttonPressedMarker {
            if let button = ButtonID(rawValue: UInt8(index + 1)) {
                return ButtonEvent(kind: .pressed(button), raw: bytes)
            }
        }
        let positions = bytes[ProtocolConstants.Offset.payload..<ProtocolConstants.Offset.payload + 10]
        return ButtonEvent(kind: positions.contains { $0 != 0 } ? .other : .released, raw: bytes)
    }
}

/// A `c0 09` push or reply: RF link state. §4.
public struct RFLinkReport: Sendable, Hashable {
    public let isLinked: Bool
    public let raw: [UInt8]

    public static func parse(_ bytes: [UInt8]) -> RFLinkReport? {
        guard bytes.count > ProtocolConstants.Offset.payload,
              bytes[ProtocolConstants.Offset.family] == ProtocolConstants.Family.get,
              bytes[ProtocolConstants.Offset.sub] == ProtocolConstants.Sub.rfLink
        else { return nil }
        return RFLinkReport(isLinked: bytes[ProtocolConstants.Offset.payload] == ProtocolConstants.rfLinkedMarker, raw: bytes)
    }
}
