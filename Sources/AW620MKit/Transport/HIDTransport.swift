import Foundation

/// Identity of one attached configuration interface.
public struct DeviceInfo: Sendable, Hashable {
    public let vendorID: Int
    public let productID: Int
    public let product: String?
    public let manufacturer: String?
    public let serialNumber: String?
    /// USB `bcdDevice`, e.g. 0x0300.
    public let versionNumber: Int?
    public let locationID: Int?
    public let transport: String?
    public let maxInputReportSize: Int?
    public let maxOutputReportSize: Int?

    public init(
        vendorID: Int,
        productID: Int,
        product: String? = nil,
        manufacturer: String? = nil,
        serialNumber: String? = nil,
        versionNumber: Int? = nil,
        locationID: Int? = nil,
        transport: String? = nil,
        maxInputReportSize: Int? = nil,
        maxOutputReportSize: Int? = nil
    ) {
        self.vendorID = vendorID
        self.productID = productID
        self.product = product
        self.manufacturer = manufacturer
        self.serialNumber = serialNumber
        self.versionNumber = versionNumber
        self.locationID = locationID
        self.transport = transport
        self.maxInputReportSize = maxInputReportSize
        self.maxOutputReportSize = maxOutputReportSize
    }

    /// True for the wired-mode product ID (see `docs/protocol.md` §1).
    public var isWired: Bool { productID == ProtocolConstants.wiredProductID }

    /// Firmware/hardware revision as "3.00" from `bcdDevice` 0x0300.
    public var versionString: String? {
        guard let v = versionNumber else { return nil }
        return String(format: "%d.%02x", v >> 8, v & 0xFF)
    }

    /// A stand-in dongle used by `FakeTransport` and the `--demo` mode.
    public static let demoDongle = DeviceInfo(
        vendorID: ProtocolConstants.vendorID,
        productID: ProtocolConstants.dongleProductID,
        product: "Alienware AW620m Wireless Gaming mouse Dongle (demo)",
        manufacturer: "DELL",
        serialNumber: nil,
        versionNumber: 0x0300,
        locationID: nil,
        transport: "Demo",
        maxInputReportSize: 64,
        maxOutputReportSize: 64
    )
}

public enum TransportError: Error, Sendable, Hashable {
    /// `kIOReturnNotPermitted` (0xE00002E2): macOS Input Monitoring permission is missing.
    case permissionDenied
    /// `kIOReturnExclusiveAccess` (0xE00002C5): another process holds the interface.
    case exclusiveAccess
    /// No configuration interface is attached.
    case notAttached
    case openFailed(Int32)
    case writeFailed(Int32)

    public static let kIOReturnNotPermitted = Int32(bitPattern: 0xE000_02E2)
    public static let kIOReturnExclusiveAccess = Int32(bitPattern: 0xE000_02C5)

    /// Maps an `IOReturn` from `IOHIDDeviceOpen` to a transport error.
    public static func fromOpen(_ code: Int32) -> TransportError {
        switch code {
        case kIOReturnNotPermitted: .permissionDenied
        case kIOReturnExclusiveAccess: .exclusiveAccess
        default: .openFailed(code)
        }
    }
}

extension TransportError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .permissionDenied: "Input Monitoring permission denied (kIOReturnNotPermitted)"
        case .exclusiveAccess: "interface is held exclusively by another process (kIOReturnExclusiveAccess)"
        case .notAttached: "no AW620M configuration interface attached"
        case .openFailed(let code): String(format: "IOHIDDeviceOpen failed: 0x%08x", UInt32(bitPattern: code))
        case .writeFailed(let code): String(format: "IOHIDDeviceSetReport failed: 0x%08x", UInt32(bitPattern: code))
        }
    }
}

public enum TransportEvent: Sendable {
    /// The active configuration interface is open and ready.
    case attached(DeviceInfo)
    /// The active interface went away.
    case detached(DeviceInfo)
    /// A 64-byte input report from the active interface.
    case inputReport([UInt8])
    /// The interface was found but could not be opened (permission, exclusive access, other).
    case openFailed(DeviceInfo, TransportError)
}

/// The raw HID channel to the configuration interface (IF2, usage page 0xFF00).
///
/// One consumer reads `events`; `write` sends exactly one 64-byte output report with report ID 0.
public protocol HIDTransport: Sendable {
    var events: AsyncStream<TransportEvent> { get }
    func start() async throws
    func stop() async
    func write(_ packet: Packet) async throws
}
