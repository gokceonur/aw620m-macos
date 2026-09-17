import Foundation
import IOKit.hid

/// One HID interface as macOS sees it. Enumeration does not need Input Monitoring access.
public struct HIDInterfaceInfo: Sendable, Hashable {
    public let info: DeviceInfo
    public let primaryUsagePage: Int
    public let primaryUsage: Int
    public let usagePairs: [(page: Int, usage: Int)]
    public let registryID: UInt64

    public static func == (lhs: HIDInterfaceInfo, rhs: HIDInterfaceInfo) -> Bool {
        lhs.registryID == rhs.registryID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(registryID)
    }
}

public enum HIDEnumerator {
    /// Lists every interface matching the dictionaries, without opening anything.
    public static func list(matching: [[String: Int]] = DeviceMatching.allInterfaces()) -> [HIDInterfaceInfo] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        return set.map { device in
            let pairs = (IOHIDDeviceGetProperty(device, kIOHIDDeviceUsagePairsKey as CFString) as? [[String: Int]] ?? [])
                .compactMap { pair -> (page: Int, usage: Int)? in
                    guard let page = pair[kIOHIDDeviceUsagePageKey], let usage = pair[kIOHIDDeviceUsageKey] else { return nil }
                    return (page, usage)
                }
            return HIDInterfaceInfo(
                info: HIDQueueContext.info(of: device),
                primaryUsagePage: IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int ?? 0,
                primaryUsage: IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int ?? 0,
                usagePairs: pairs,
                registryID: HIDQueueContext.registryID(of: device)
            )
        }
        .sorted { ($0.info.productID, $0.primaryUsagePage, $0.primaryUsage) < ($1.info.productID, $1.primaryUsagePage, $1.primaryUsage) }
    }
}
