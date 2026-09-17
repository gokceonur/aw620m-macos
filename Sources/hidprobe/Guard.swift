import AW620MKit
import Foundation

/// Refuses packets that could change firmware, pairing or onboard state in ways the user did not ask for.
/// The list mirrors `docs/protocol.md` §12.
enum PacketGuard {
    enum Verdict {
        case allowed
        /// Refused unless `--i-know` is passed.
        case denied(reason: String)
        /// Refused always.
        case forbidden(reason: String)
    }

    /// Subcommands of the `0x40` family that need `--i-know`.
    private static let deniedSet: [(sub: ClosedRange<UInt8>, reason: String)] = [
        (ProtocolConstants.Sub.resetDefaults...ProtocolConstants.Sub.resetDefaults, "40 62 is the factory reset"),
        (ProtocolConstants.Sub.sensorCalibration...ProtocolConstants.Sub.sensorCalibration, "40 08 starts sensor calibration"),
        (ProtocolConstants.Sub.macroSlotBase...ProtocolConstants.Sub.macroSlotLast, "40 20…47 overwrite a macro slot"),
        (ProtocolConstants.Sub.enduranceMode...ProtocolConstants.Sub.motionDetection, "40 15/16 change power modes"),
        (ProtocolConstants.Sub.liftOffDistance...ProtocolConstants.Sub.liftOffDistance, "40 07 changes lift-off distance"),
        (ProtocolConstants.Sub.lightingAll...ProtocolConstants.Sub.lightingAll, "40 10 is the legacy all-zone lighting command (not used by AWCC for this mouse)"),
    ]

    static func check(_ packet: Packet) -> Verdict {
        let family = packet[ProtocolConstants.Offset.family]
        let sub = packet[ProtocolConstants.Offset.sub]
        switch family {
        case ProtocolConstants.Family.get:
            return .allowed
        case ProtocolConstants.Family.set:
            if let hit = deniedSet.first(where: { $0.sub.contains(sub) }) {
                return .denied(reason: hit.reason)
            }
            let known: Set<UInt8> = [
                ProtocolConstants.Sub.profile, ProtocolConstants.Sub.reportRate, ProtocolConstants.Sub.dpi,
                ProtocolConstants.Sub.lightingLogo, ProtocolConstants.Sub.lightingSide, ProtocolConstants.Sub.lightingScrollWheel,
                ProtocolConstants.Sub.button, ProtocolConstants.Sub.save,
            ]
            if known.contains(sub) {
                return .allowed
            }
            return .denied(reason: String(format: "40 %02x is not a subcommand seen in the decompiled plugin", sub))
        case 0x00:
            // All-zero and `01 00…` probes used by the AW620M-Battery project; harmless.
            return .allowed
        case 0x01:
            return .allowed
        default:
            return .forbidden(reason: String(format: "first byte 0x%02x is outside the 0x40/0xC0 families; could be a bootloader or pairing command", family))
        }
    }
}
