import Foundation

public enum DeviceError: Error, Sendable, Hashable {
    /// No configuration interface is attached.
    case notAttached
    /// The reply did not arrive within the retry policy's timeout, after every attempt.
    case timeout
    /// The last status report said the mouse has no RF link; wake it (move it) and retry.
    case mouseAsleep
    /// The transport failed; permission and exclusive-access errors are not retried.
    case transport(TransportError)
    /// The packet is on the never-send list (`docs/protocol.md` §12).
    case refused(String)
    /// The device answered but the reply could not be parsed.
    case badReply([UInt8])
    /// The echo carried the `0xFA` failure marker; `code` is the device's error byte.
    case deviceRejected(command: Command, code: UInt8)
}

extension DeviceError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notAttached: "device not attached"
        case .timeout: "no reply from device"
        case .mouseAsleep: "mouse is asleep or out of range; move it and retry"
        case .transport(let error): error.description
        case .refused(let reason): "refused: \(reason)"
        case .badReply(let bytes): "unexpected reply: \(Packet.hex(bytes.prefix(16)))"
        case .deviceRejected(let command, let code): "device rejected \(command) with error code \(code)"
        }
    }
}
