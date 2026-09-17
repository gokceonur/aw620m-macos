import Foundation

/// Decides whether an input report is the reply to a packet that was just written.
public struct ReplyMatcher: Sendable {
    public let description: String
    public let matches: @Sendable ([UInt8]) -> Bool

    public init(_ description: String, matches: @escaping @Sendable ([UInt8]) -> Bool) {
        self.description = description
        self.matches = matches
    }

    /// Matches reports whose first byte equals `value`.
    public static func firstByte(_ value: UInt8) -> ReplyMatcher {
        ReplyMatcher(String(format: "firstByte 0x%02x", value)) { $0.first == value }
    }

    /// Matches the echo the device sends for a command: same family and subcommand (§3).
    public static func echo(family: UInt8, sub: UInt8) -> ReplyMatcher {
        ReplyMatcher(String(format: "echo %02x %02x", family, sub)) { bytes in
            bytes.count > ProtocolConstants.Offset.sub
                && bytes[ProtocolConstants.Offset.family] == family
                && bytes[ProtocolConstants.Offset.sub] == sub
        }
    }

    /// Matches a `c0 0a` battery report.
    public static let status = ReplyMatcher.echo(family: ProtocolConstants.Family.get, sub: ProtocolConstants.Sub.battery)
}

/// One packet inside a command sequence.
public struct PacketStep: Sendable {
    public let packet: Packet
    /// Nil means fire-and-forget: no reply is awaited for this step.
    public let replyMatcher: ReplyMatcher?
    /// Pause after the packet (and its reply, if any) before the next step.
    public let delayAfter: Duration

    public init(_ packet: Packet, reply: ReplyMatcher? = nil, delayAfter: Duration = .zero) {
        self.packet = packet
        self.replyMatcher = reply
        self.delayAfter = delayAfter
    }
}

/// Every operation the app can ask the mouse to perform. Byte layouts live only here and in
/// `ProtocolConstants`; each case cites the section of `docs/protocol.md` that defines it.
///
/// Windows sends every packet with a 7 ms pause before it (`sendHid`); `delayAfter` reproduces that.
public enum Command: Sendable, Hashable {
    /// §4 `c0 0a`: battery, charging, RF link. Answered by the dongle even when the mouse sleeps.
    case requestStatus
    /// §4 `c0 09`: RF link state.
    case requestRFLink
    /// §5 `c0 00`: firmware versions, active profile, polling rate, DPI stages, LOD, modes.
    case readDeviceInformation
    /// §9 `c0 02`: function code of every button.
    case readButtonMap
    /// §10 `40 03`: select the active onboard profile (0 = default, 1…5).
    case selectProfile(UInt8)
    /// §7 `40 04`.
    case setPollingRate(PollingRate)
    /// §6 `40 06` with flag 1: write all five stages and the active index.
    case setDPI(DPIStages)
    /// §6 `40 06` with flag 0: change only the active stage.
    case setActiveDPIStage(UInt8)
    /// §11 `40 07`: lift-off distance code (Windows uses 2 or 6).
    case setLiftOffDistance(UInt8)
    /// §8 `40 11`/`40 12`/`40 13`: one zone.
    case setLighting(LightingZone, LightingSetting)
    /// §9 `40 1a`: raw button assignment.
    case setButton(ButtonID, function: UInt8, repeatMode: UInt8, redefinedType: UInt8, key1: UInt8, key2: UInt8)
    /// §9 `40 <0x1f+slot>`: one page of a macro slot.
    case writeMacroRow(slot: UInt8, page: UInt8, actions: [MacroAction])
    /// §10 `40 60` with profile flag: persist DPI/polling/LOD/modes of the current profile.
    case saveSettings
    /// §8 `40 60` with lighting flag: persist lighting of the current profile.
    case saveLighting
    /// §9 `40 60` with button flag: persist a button assignment (slot 0 for non-macro functions).
    case saveButton(slot: UInt8)
    /// §12 `40 62`: factory reset. Confirmed by the user, never sent by tools without `--i-know`.
    case resetDefaults

    /// True when the command touches the mouse itself and must not be sent while the mouse sleeps.
    /// Status and link queries are answered by the dongle, so they are allowed at any time.
    public var requiresMouseAwake: Bool {
        switch self {
        case .requestStatus, .requestRFLink: false
        default: true
        }
    }

    /// The `[0]`/`[1]` pair of the packet, used for reply matching and the guard list.
    public var familyAndSub: (family: UInt8, sub: UInt8) {
        typealias S = ProtocolConstants.Sub
        switch self {
        case .requestStatus: return (ProtocolConstants.Family.get, S.battery)
        case .requestRFLink: return (ProtocolConstants.Family.get, S.rfLink)
        case .readDeviceInformation: return (ProtocolConstants.Family.get, S.deviceInformation)
        case .readButtonMap: return (ProtocolConstants.Family.get, S.buttonMap)
        case .selectProfile: return (ProtocolConstants.Family.set, S.profile)
        case .setPollingRate: return (ProtocolConstants.Family.set, S.reportRate)
        case .setDPI, .setActiveDPIStage: return (ProtocolConstants.Family.set, S.dpi)
        case .setLiftOffDistance: return (ProtocolConstants.Family.set, S.liftOffDistance)
        case .setLighting(let zone, _): return (ProtocolConstants.Family.set, zone.subcommand)
        case .setButton: return (ProtocolConstants.Family.set, S.button)
        case .writeMacroRow(let slot, _, _): return (ProtocolConstants.Family.set, S.macroSlotBase + slot - 1)
        case .saveSettings, .saveLighting, .saveButton: return (ProtocolConstants.Family.set, S.save)
        case .resetDefaults: return (ProtocolConstants.Family.set, S.resetDefaults)
        }
    }

    /// Builds the packets for a given product ID (save packets embed it).
    public func steps(productID: Int) -> [PacketStep] {
        let (family, sub) = familyAndSub
        let matcher = ReplyMatcher.echo(family: family, sub: sub)
        let pidLow = UInt8(productID & 0xFF)
        let pidHigh = UInt8((productID >> 8) & 0xFF)

        func frame(_ payload: [UInt8], length: UInt8? = nil) -> Packet {
            var packet = Packet(prefix: [family, sub, length ?? UInt8(payload.count), 0x00])
            packet.write(payload, at: ProtocolConstants.Offset.payload)
            return packet
        }

        let packet: Packet
        switch self {
        case .requestStatus:
            // Windows `GetRFBatteryStatus`: length 0 and two zero payload bytes.
            packet = frame([0x00, 0x00], length: 0)
        case .requestRFLink:
            packet = frame([], length: 0)
        case .readDeviceInformation:
            packet = frame(ProtocolConstants.deviceInformationMagic)
        case .readButtonMap:
            packet = frame([0x00], length: 0)
        case .selectProfile(let profile):
            packet = frame([profile])
        case .setPollingRate(let rate):
            packet = frame([rate.rawValue])
        case .setDPI(let stages):
            var payload: [UInt8] = [UInt8(stages.activeIndex), 0x01]
            for value in stages.values {
                let units = UInt16(clamping: value / ProtocolConstants.dpiUnit)
                payload.append(UInt8(units & 0xFF))
                payload.append(UInt8(units >> 8))
            }
            packet = frame(payload, length: 12)
        case .setActiveDPIStage(let index):
            packet = frame([index, 0x00], length: 12)
        case .setLiftOffDistance(let code):
            packet = frame([code])
        case .setLighting(_, let setting):
            var payload: [UInt8] = [setting.effect.rawValue, UInt8(clamping: setting.brightness), setting.tempo.rawValue]
            for index in 0..<3 {
                let color = index < setting.colors.count ? setting.colors[index] : RGB.black
                payload += [color.red, color.green, color.blue]
            }
            packet = frame(payload, length: 12)
        case .setButton(let button, let function, let repeatMode, let redefinedType, let key1, let key2):
            packet = frame([button.rawValue, function, 0x00, repeatMode, redefinedType, key1, key2])
        case .writeMacroRow(_, let page, let actions):
            var payload: [UInt8] = []
            for index in 0..<ProtocolConstants.macroActionsPerRow {
                payload += index < actions.count ? actions[index].bytes : [0, 0, 0, 0, 0, 0]
            }
            let length = page == 0 ? ProtocolConstants.macroFirstRowLength : UInt8(actions.count * ProtocolConstants.macroActionSize)
            var row = Packet(prefix: [family, sub, length, page])
            row.write(payload, at: ProtocolConstants.Offset.payload)
            packet = row
        case .saveSettings:
            packet = frame([pidLow, pidHigh, 0x01, 0x00, 0x00, 0x00, 0x00])
        case .saveLighting:
            packet = frame([pidLow, pidHigh] + ProtocolConstants.saveLightingPayload, length: 7)
        case .saveButton(let slot):
            packet = frame([pidLow, pidHigh, 0x00, 0x00, 0x01, slot, slot])
        case .resetDefaults:
            packet = frame(ProtocolConstants.resetDefaultsMagic)
        }
        return [PacketStep(packet, reply: matcher, delayAfter: .milliseconds(7))]
    }

    /// Packets for the dongle product ID. Prefer `steps(productID:)` when the device is known.
    public var steps: [PacketStep] { steps(productID: ProtocolConstants.dongleProductID) }
}

/// One 6-byte key action inside a macro row (§9). Field meaning depends on `type`.
public struct MacroAction: Sendable, Hashable {
    public enum Kind: UInt8, Sendable {
        case mouse = 0
        case keyboard = 1
        case consumer = 2
    }

    public var type: UInt8
    public var byte1: UInt8
    public var byte2: UInt8
    public var byte3: UInt8
    public var delayMilliseconds: UInt16

    public init(type: UInt8, byte1: UInt8 = 0, byte2: UInt8 = 0, byte3: UInt8 = 0, delayMilliseconds: UInt16 = 0) {
        self.type = type
        self.byte1 = byte1
        self.byte2 = byte2
        self.byte3 = byte3
        self.delayMilliseconds = delayMilliseconds
    }

    /// The row header Windows inserts first: total action count and total byte size.
    public static func header(actionCount: Int) -> MacroAction {
        let size = UInt32(actionCount * ProtocolConstants.macroActionSize)
        return MacroAction(
            type: UInt8(actionCount),
            byte1: 0,
            byte2: UInt8(size & 0xFF),
            byte3: UInt8((size >> 8) & 0xFF),
            delayMilliseconds: UInt16((size >> 16) & 0xFFFF)
        )
    }

    /// A keyboard action: modifier bitmap plus up to two HID usages.
    public static func keyboard(modifiers: UInt8, usage1: UInt8, usage2: UInt8 = 0, delay: UInt16 = 0) -> MacroAction {
        MacroAction(type: Kind.keyboard.rawValue, byte1: modifiers, byte2: usage1, byte3: usage2, delayMilliseconds: delay)
    }

    /// A consumer-page action: `[1]` usage low byte, `[2]` usage high byte (`KeyActionData`
    /// `_consumerkeyLowByte` / `_consumerkeyHighByte`). Usage 0 releases the key.
    public static func consumer(usage: UInt16, delay: UInt16 = 0) -> MacroAction {
        MacroAction(type: Kind.consumer.rawValue, byte1: UInt8(usage & 0xFF), byte2: UInt8(usage >> 8), delayMilliseconds: delay)
    }

    public var bytes: [UInt8] {
        [type, byte1, byte2, byte3, UInt8(delayMilliseconds & 0xFF), UInt8(delayMilliseconds >> 8)]
    }
}
