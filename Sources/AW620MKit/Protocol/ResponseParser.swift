/// Classifies a 64-byte input report from the configuration interface.
public enum Response: Sendable, Hashable {
    case status(StatusReport)
    case deviceInformation(DeviceInformation)
    case buttonMap(ButtonMap)
    case buttonEvent(ButtonEvent)
    case rfLink(RFLinkReport)
    /// Echo of a `0x40` write, or an unrecognised `0xC0` report.
    case ack(family: UInt8, sub: UInt8, failed: Bool, errorCode: UInt8)
    case unknown([UInt8])
}

public enum ResponseParser {
    public static func parse(_ bytes: [UInt8]) -> Response {
        guard bytes.count >= ProtocolConstants.Offset.replyErrorCode + 1 else { return .unknown(bytes) }
        let family = bytes[ProtocolConstants.Offset.family]
        let sub = bytes[ProtocolConstants.Offset.sub]
        if family == ProtocolConstants.Family.get {
            switch sub {
            case ProtocolConstants.Sub.battery:
                if let status = StatusReport.parse(bytes) { return .status(status) }
            case ProtocolConstants.Sub.deviceInformation:
                if let info = DeviceInformation.parse(bytes) { return .deviceInformation(info) }
            case ProtocolConstants.Sub.buttonMap:
                if let map = ButtonMap.parse(bytes) { return .buttonMap(map) }
            case ProtocolConstants.Sub.buttonEvent:
                if let event = ButtonEvent.parse(bytes) { return .buttonEvent(event) }
            case ProtocolConstants.Sub.rfLink:
                if let link = RFLinkReport.parse(bytes) { return .rfLink(link) }
            default:
                break
            }
        }
        if family == ProtocolConstants.Family.get || family == ProtocolConstants.Family.set {
            let failed = bytes[ProtocolConstants.Offset.replyStatus] == ProtocolConstants.replyFailed
            return .ack(family: family, sub: sub, failed: failed, errorCode: failed ? bytes[ProtocolConstants.Offset.replyErrorCode] : 0)
        }
        return .unknown(bytes)
    }
}
