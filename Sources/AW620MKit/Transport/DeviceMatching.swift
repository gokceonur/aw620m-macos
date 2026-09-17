import Foundation
import IOKit.hid

/// IOHIDManager matching dictionaries. See `docs/protocol.md` §1–2.
public enum DeviceMatching {
    public static let vendorID = ProtocolConstants.vendorID
    public static let productIDs = [ProtocolConstants.dongleProductID, ProtocolConstants.wiredProductID]
    /// The configuration interface exposes a single usage pair {0xFF00, 1}.
    public static let vendorUsagePage = 0xFF00
    public static let vendorUsage = 1

    /// Matches only the vendor-defined configuration interface of the dongle or the wired mouse.
    /// Uses `DeviceUsagePage`/`DeviceUsage` (checked against every usage pair of the interface),
    /// not the `Primary*` keys, so the mouse and keyboard interfaces are never opened.
    public static func configurationInterface() -> [[String: Int]] {
        productIDs.map { pid in
            [
                kIOHIDVendorIDKey: vendorID,
                kIOHIDProductIDKey: pid,
                kIOHIDDeviceUsagePageKey: vendorUsagePage,
                kIOHIDDeviceUsageKey: vendorUsage,
            ]
        }
    }

    /// Matches every HID interface of the mouse and dongle (used by `hidprobe list`).
    public static func allInterfaces() -> [[String: Int]] {
        productIDs.map { pid in [kIOHIDVendorIDKey: vendorID, kIOHIDProductIDKey: pid] }
    }

    /// Matches the keyboard/consumer interface (usage page 1, usage 6) the mouse uses for remapped
    /// keys and macros (`hidprobe keys`).
    public static func keyboardInterface() -> [[String: Int]] {
        productIDs.map { pid in
            [
                kIOHIDVendorIDKey: vendorID,
                kIOHIDProductIDKey: pid,
                kIOHIDDeviceUsagePageKey: 0x01,
                kIOHIDDeviceUsageKey: 0x06,
            ]
        }
    }

    /// Matches the pointer interface (usage page 1, usage 2) of the mouse or dongle (`hidprobe pollrate`).
    public static func pointerInterface() -> [[String: Int]] {
        productIDs.map { pid in
            [
                kIOHIDVendorIDKey: vendorID,
                kIOHIDProductIDKey: pid,
                kIOHIDDeviceUsagePageKey: 0x01,
                kIOHIDDeviceUsageKey: 0x02,
            ]
        }
    }
}
