import Foundation
import IOKit
import IOKit.hid

/// Owns the IOHIDManager and every open IOHIDDevice.
///
/// Invariant: all mutable state is touched only on `queue`, the serial dispatch queue the
/// manager is scheduled on. IOKit callbacks arrive on that queue; public methods hop onto it.
/// Callbacks only yield into the `AsyncStream` continuation, which is thread-safe.
final class HIDQueueContext: @unchecked Sendable {
    private struct Entry {
        let device: IOHIDDevice
        let info: DeviceInfo
        let buffer: UnsafeMutablePointer<UInt8>
        var isOpen: Bool
    }

    let queue = DispatchQueue(label: "com.gokce.aw620m.hid", qos: .userInitiated)
    private let matching: [[String: Int]]
    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let reportSize: Int

    private var manager: IOHIDManager?
    private var entries: [UInt64: Entry] = [:]
    private var activeID: UInt64?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    init(matching: [[String: Int]], continuation: AsyncStream<TransportEvent>.Continuation, reportSize: Int = Packet.size) {
        self.matching = matching
        self.continuation = continuation
        self.reportSize = reportSize
    }

    // MARK: Lifecycle

    func start() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                guard self.manager == nil else { cont.resume(); return }
                let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
                IOHIDManagerSetDeviceMatchingMultiple(manager, self.matching as CFArray)
                let context = Unmanaged.passUnretained(self).toOpaque()
                IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
                    guard let context else { return }
                    Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue().deviceMatched(device)
                }, context)
                IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
                    guard let context else { return }
                    Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue().deviceRemoved(device)
                }, context)
                IOHIDManagerSetDispatchQueue(manager, self.queue)
                IOHIDManagerSetCancelHandler(manager) { [weak self] in
                    self?.cancelled()
                }
                IOHIDManagerActivate(manager)
                self.manager = manager
                cont.resume()
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                guard let manager = self.manager else { cont.resume(); return }
                self.stopWaiters.append(cont)
                for id in Array(self.entries.keys) {
                    self.closeEntry(id, notify: true)
                }
                IOHIDManagerCancel(manager)
            }
        }
    }

    private func cancelled() {
        // Runs on `queue` after IOHIDManagerCancel finished.
        manager = nil
        for id in Array(entries.keys) { closeEntry(id, notify: false) }
        activeID = nil
        let waiters = stopWaiters
        stopWaiters.removeAll()
        for w in waiters { w.resume() }
    }

    // MARK: Write

    func write(_ packet: Packet) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            queue.async {
                guard let id = self.activeID, let entry = self.entries[id], entry.isOpen else {
                    cont.resume(throwing: TransportError.notAttached)
                    return
                }
                let bytes = packet.bytes
                let result = bytes.withUnsafeBufferPointer { buf in
                    IOHIDDeviceSetReport(entry.device, kIOHIDReportTypeOutput, 0, buf.baseAddress!, buf.count)
                }
                if result == kIOReturnSuccess {
                    cont.resume()
                } else {
                    cont.resume(throwing: TransportError.writeFailed(result))
                }
            }
        }
    }

    // MARK: Callbacks (on queue)

    private func deviceMatched(_ device: IOHIDDevice) {
        let id = HIDQueueContext.registryID(of: device)
        guard entries[id] == nil else { return }
        let info = HIDQueueContext.info(of: device)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportSize)
        buffer.initialize(repeating: 0, count: reportSize)
        var entry = Entry(device: device, info: info, buffer: buffer, isOpen: false)

        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if result == kIOReturnSuccess {
            entry.isOpen = true
            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(device, buffer, reportSize, { context, result, sender, _, _, report, length in
                guard let context, result == kIOReturnSuccess, let sender else { return }
                let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
                Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue()
                    .inputReport(from: device, report: report, length: length)
            }, context)
            entries[id] = entry
            promoteActiveIfNeeded()
        } else {
            entries[id] = entry
            continuation.yield(.openFailed(info, TransportError.fromOpen(result)))
        }
    }

    private func deviceRemoved(_ device: IOHIDDevice) {
        let id = HIDQueueContext.registryID(of: device)
        guard entries[id] != nil else { return }
        closeEntry(id, notify: true)
        promoteActiveIfNeeded()
    }

    private func inputReport(from device: IOHIDDevice, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        let id = HIDQueueContext.registryID(of: device)
        guard id == activeID else { return }
        continuation.yield(.inputReport(Array(UnsafeBufferPointer(start: report, count: length))))
    }

    /// Wired mouse wins over the dongle when both are present.
    private func promoteActiveIfNeeded() {
        let open = entries.filter { $0.value.isOpen }
        let preferred = open.min { a, b in
            (a.value.info.isWired ? 0 : 1, a.key) < (b.value.info.isWired ? 0 : 1, b.key)
        }
        guard let preferred else {
            activeID = nil
            return
        }
        if activeID != preferred.key {
            if let current = activeID, let entry = entries[current] {
                continuation.yield(.detached(entry.info))
            }
            activeID = preferred.key
            continuation.yield(.attached(preferred.value.info))
        }
    }

    /// Closes the device, frees its report buffer and forgets the entry.
    private func closeEntry(_ id: UInt64, notify: Bool) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        if entry.isOpen {
            IOHIDDeviceRegisterInputReportCallback(entry.device, entry.buffer, reportSize, nil, nil)
            IOHIDDeviceClose(entry.device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if activeID == id {
            activeID = nil
            if notify {
                continuation.yield(.detached(entry.info))
            }
        }
        entry.buffer.deallocate()
    }

    // MARK: Properties

    static func registryID(of device: IOHIDDevice) -> UInt64 {
        let service = IOHIDDeviceGetService(device)
        var id: UInt64 = 0
        if service != IO_OBJECT_NULL, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS {
            return id
        }
        return UInt64(UInt(bitPattern: Unmanaged.passUnretained(device).toOpaque().hashValue))
    }

    static func info(of device: IOHIDDevice) -> DeviceInfo {
        func int(_ key: String) -> Int? { IOHIDDeviceGetProperty(device, key as CFString) as? Int }
        func string(_ key: String) -> String? { IOHIDDeviceGetProperty(device, key as CFString) as? String }
        return DeviceInfo(
            vendorID: int(kIOHIDVendorIDKey) ?? 0,
            productID: int(kIOHIDProductIDKey) ?? 0,
            product: string(kIOHIDProductKey),
            manufacturer: string(kIOHIDManufacturerKey),
            serialNumber: string(kIOHIDSerialNumberKey),
            versionNumber: int(kIOHIDVersionNumberKey),
            locationID: int(kIOHIDLocationIDKey),
            transport: string(kIOHIDTransportKey),
            maxInputReportSize: int(kIOHIDMaxInputReportSizeKey),
            maxOutputReportSize: int(kIOHIDMaxOutputReportSizeKey)
        )
    }
}
