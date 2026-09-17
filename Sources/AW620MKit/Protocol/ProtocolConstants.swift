/// Byte-level constants for the AW620M configuration protocol.
///
/// Every constant cites the section of `docs/protocol.md` that documents it. Values come from the
/// decompiled Windows plugin (`AW620M_VID_413C_PID_302D.dll`, class `MouseDevice`) unless marked
/// `verified`, which means a capture in `docs/captures/` confirmed them on hardware.
///
/// Offsets are wire offsets of the 64-byte report. The Windows code uses 65-byte buffers with a
/// leading report-ID byte, so every Windows index is one larger than the wire offset here.
public enum ProtocolConstants {
    // MARK: §1 Device identity

    public static let vendorID: Int = 0x413C
    public static let dongleProductID: Int = 0x302D
    public static let wiredProductID: Int = 0x302E

    // MARK: §3 Packet framing

    /// `[0]` command family.
    public enum Family {
        /// Writes a setting. Reply echoes `[0]` and `[1]`.
        public static let set: UInt8 = 0x40
        /// Reads a value. Also the first byte of unsolicited notifications.
        public static let get: UInt8 = 0xC0
    }

    /// `[1]` subcommand.
    public enum Sub {
        // get family (0xC0)
        public static let deviceInformation: UInt8 = 0x00
        public static let buttonMap: UInt8 = 0x02
        public static let buttonEvent: UInt8 = 0x07
        public static let calibrationStatus: UInt8 = 0x08
        public static let rfLink: UInt8 = 0x09
        public static let battery: UInt8 = 0x0A
        // set family (0x40)
        public static let profile: UInt8 = 0x03
        public static let reportRate: UInt8 = 0x04
        public static let dpi: UInt8 = 0x06
        public static let liftOffDistance: UInt8 = 0x07
        public static let sensorCalibration: UInt8 = 0x08
        public static let lightingAll: UInt8 = 0x10
        public static let lightingLogo: UInt8 = 0x11
        public static let lightingSide: UInt8 = 0x12
        public static let lightingScrollWheel: UInt8 = 0x13
        public static let enduranceMode: UInt8 = 0x15
        public static let motionDetection: UInt8 = 0x16
        public static let button: UInt8 = 0x1A
        /// Macro slot n (1…40) is subcommand `macroSlotBase + n - 1`, for both families.
        public static let macroSlotBase: UInt8 = 0x20
        public static let macroSlotLast: UInt8 = 0x47
        public static let save: UInt8 = 0x60
        public static let resetDefaults: UInt8 = 0x62
    }

    public enum Offset {
        public static let family = 0
        public static let sub = 1
        public static let length = 2
        public static let reserved = 3
        public static let payload = 4
        /// In a reply, `0xFA` here means the device rejected the command.
        public static let replyStatus = 5
        public static let replyErrorCode = 6
    }

    public static let replyFailed: UInt8 = 0xFA
    /// `[5]` of the echo of an accepted write: `<cmd> <sub> 03 00 ec ac ff`. `verified`.
    public static let replySucceeded: UInt8 = 0xAC
    /// Error code for a rejected parameter; seen for `40 03` with profile 0. `verified`.
    public static let errorInvalidParameter: UInt8 = 0x04
    /// Profiles the firmware accepts in `40 03`. A mouse that never met AWCC reports profile 0,
    /// but selecting 0 is rejected with `fa 04` (`03-polling-profile-roundtrip.jsonl`).
    public static let selectableProfiles = 1...5

    // MARK: §4 Status & battery

    /// Wire offsets in a `c0 0a` reply or push (Windows `GetRFBatteryStatus`, `inData[n]` → n-1).
    ///
    /// Verified reply with the mouse linked: `c0 0a 09 00 00 46 00 00 e3 01 46 00 00` — the level
    /// (0x46 = 70 %) appears at both `[5]` and `[10]`; `[8…9]` looks like a raw voltage reading.
    /// `connected` is 0 even when linked, so nothing reads it.
    public enum BatteryOffset {
        public static let connected = 4
        public static let levelCopy = 5
        public static let critical = 7
        public static let level = 10
        public static let charging = 11
        public static let enduranceMode = 12
    }

    public enum ChargingCode {
        public static let none: UInt8 = 0
        public static let charging: UInt8 = 1
        public static let quickCharging: UInt8 = 2
        public static let quickCharging2: UInt8 = 3
    }

    /// `c0 09` reply/push: payload byte at wire[4] equals this when the mouse is linked.
    public static let rfLinkedMarker: UInt8 = 0xCC
    /// `c0 09` reply while the mouse is off or asleep. `verified` (01-readback-rflink.jsonl).
    public static let rfNotLinkedMarker: UInt8 = 0xDD
    /// Error code after `0xFA` when a command needs the mouse but the dongle has no RF link.
    /// `verified`: `c0 0a` answers `c0 0a 03 00 ec fa 0d` in that state (01-readback-status.jsonl).
    public static let errorMouseNotLinked: UInt8 = 0x0D

    /// `c0 07` push: a button slot at wire[4…13] equals this while that button is held.
    public static let buttonPressedMarker: UInt8 = 0xB0
    /// `c0 07` push: wire[12] is one of these after a DPI-up press, wire[13] `dpiDown` after DPI-down.
    public static let dpiUpMarkers: [UInt8] = [66, 71]
    public static let dpiDownMarker: UInt8 = 67

    // MARK: §5 Device information (`c0 00`)

    public static let deviceInformationMagic: [UInt8] = [0x18, 0x25, 0x51, 0x32]

    /// Wire offsets in the `c0 00` reply (struct `MouseDeviceInfo` starting at wire[4]).
    public enum DeviceInfoOffset {
        public static let firmwareVersion = 4      // 4 bytes
        public static let productID = 8            // 2 bytes
        public static let currentProfile = 10
        public static let reportRate = 11
        public static let sensorSnap = 12
        public static let activeDPIIndex = 13
        public static let dpiLevels = 14           // 5 × UInt16 little-endian, value = dpi / 100
        public static let liftOffDistance = 24
        public static let rfMouseFirmware = 25     // 4 bytes
        public static let rfDongleFirmware = 29    // 4 bytes
        public static let skuColor = 33
        public static let enduranceMode = 34
        public static let motionDetection = 35
    }

    // MARK: §6 DPI

    /// DPI values travel as `dpi / 100` in a little-endian UInt16.
    public static let dpiUnit = 100
    public static let dpiMinimum = 100
    /// From the AWCC settings UI (`MouseSettingsUserControl`).
    public static let dpiMaximum = 26000
    public static let dpiStageCount = 5

    // MARK: §8 Lighting

    public static let brightnessMaximum = 100
    /// `40 60 07 00 <pid lo> <pid hi> 00 01` saves the lighting of the current profile.
    public static let saveLightingPayload: [UInt8] = [0x00, 0x01]

    // MARK: §9 Buttons

    /// `c0 02` reply: one function code per button, 30 bytes starting at wire[4].
    public static let buttonMapLength = 30
    /// A macro row carries this many 6-byte key actions.
    public static let macroActionsPerRow = 10
    public static let macroActionSize = 6
    /// The first macro row always declares 60 bytes, whatever it holds (Windows `WriteMacroData`).
    public static let macroFirstRowLength: UInt8 = 60

    // MARK: §12 Never send

    public static let resetDefaultsMagic: [UInt8] = [0x36, 0x31, 0x18, 0x38, 0x27, 0x98, 0x10, 0x94]
}
