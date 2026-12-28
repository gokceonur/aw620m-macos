import Foundation
import IOKit
import IOKit.hid

/// Owns the IOHIDManager and every open IOHIDDevice.
///
/// Invariant: all IOKit objects and mutable state are touched only on the dedicated HID thread,
/// whose CFRunLoop the manager and devices are scheduled on. IOKit callbacks arrive on that thread;
/// public methods hop onto it with `CFRunLoopPerformBlock`. `lock` guards only the hand-off of the
/// run loop reference. Callbacks only yield into the `AsyncStream` continuation, which is thread-safe.
///
/// Why a run loop and not `IOHIDManagerSetDispatchQueue`: verified on the AW620M dongle
/// (2026-09-17), the dispatch-queue mode never delivered input reports for a device opened with
/// `IOHIDDeviceOpen`, and registering a per-device report callback after the manager activated the
/// device trips an IOKit assertion. The run-loop pattern (the one hidapi uses) delivers reports.
final class HIDQueueContext: @unchecked Sendable {
    private struct Entry {
        let device: IOHIDDevice
        let info: DeviceInfo
        let buffer: UnsafeMutablePointer<UInt8>
        var isOpen: Bool
    }

    private let matching: [[String: Int]]
    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let reportSize: Int

    private let lock = NSLock()
    private var runLoop: CFRunLoop?
    private var thread: Thread?

    // HID-thread state
    private var manager: IOHIDManager?
    private var entries: [UInt64: Entry] = [:]
    private var activeID: UInt64?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    /// `AW620M_HID_DEBUG=1` prints transport-level events to stderr.
    private let debug = ProcessInfo.processInfo.environment["AW620M_HID_DEBUG"] == "1"
    private func log(_ message: @autoclosure () -> String) {
        if debug { FileHandle.standardError.write("[hid] \(message())\n".data(using: .utf8)!) }
    }

    init(matching: [[String: Int]], continuation: AsyncStream<TransportEvent>.Continuation, reportSize: Int = Packet.size) {
        self.matching = matching
        self.continuation = continuation
        self.reportSize = reportSize
    }

    // MARK: Lifecycle

    func start() async throws {
        await withCheckedContinuation { (started: CheckedContinuation<Void, Never>) in
            lock.lock()
            guard thread == nil else {
                lock.unlock()
                started.resume()
                return
            }
            let thread = Thread { [self] in self.threadMain(started: started) }
            thread.name = "com.gokce.aw620m.hid"
            thread.qualityOfService = .userInitiated
            self.thread = thread
            lock.unlock()
            thread.start()
        }
    }

    private func threadMain(started: CheckedContinuation<Void, Never>) {
        let current = CFRunLoopGetCurrent()!
        lock.lock()
        runLoop = current
        lock.unlock()

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue().deviceMatched(device)
            }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(
            manager,
            { context, _, _, device in
                guard let context else { return }
                Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue().deviceRemoved(device)
            }, context)
        IOHIDManagerScheduleWithRunLoop(manager, current, CFRunLoopMode.defaultMode.rawValue)
        self.manager = manager
        // Devices that are already plugged in: handle them now; the matching callback dedups by ID.
        if let present = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
            for device in present { deviceMatched(device) }
        }
        started.resume()

        CFRunLoopRun()

        // `stop()` tore everything down and stopped the run loop.
        lock.lock()
        runLoop = nil
        thread = nil
        lock.unlock()
        let waiters = stopWaiters
        stopWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    /// Runs `block` on the HID thread. Returns false when the thread is not running.
    private func perform(_ block: @escaping @Sendable () -> Void) -> Bool {
        lock.lock()
        let target = runLoop
        lock.unlock()
        guard let target else { return false }
        CFRunLoopPerformBlock(target, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(target)
        return true
    }

    func stop() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let scheduled = perform { [self] in
                stopWaiters.append(cont)
                for id in Array(entries.keys) {
                    closeEntry(id, notify: true)
                }
                if let manager, let current = CFRunLoopGetCurrent() {
                    IOHIDManagerUnscheduleFromRunLoop(manager, current, CFRunLoopMode.defaultMode.rawValue)
                }
                manager = nil
                activeID = nil
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            if !scheduled { cont.resume() }
        }
    }

    // MARK: Write

    func write(_ packet: Packet) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let scheduled = perform { [self] in
                guard let id = activeID, let entry = entries[id], entry.isOpen else {
                    cont.resume(throwing: TransportError.notAttached)
                    return
                }
                let bytes = packet.bytes
                let result = bytes.withUnsafeBufferPointer { buf in
                    IOHIDDeviceSetReport(entry.device, kIOHIDReportTypeOutput, 0, buf.baseAddress!, buf.count)
                }
                log(String(format: "write %02x %02x → 0x%08x", bytes[0], bytes[1], UInt32(bitPattern: result)))
                if result == kIOReturnSuccess {
                    cont.resume()
                } else {
                    cont.resume(throwing: TransportError.writeFailed(result))
                }
            }
            if !scheduled { cont.resume(throwing: TransportError.notAttached) }
        }
    }

    // MARK: Callbacks (HID thread)

    private func deviceMatched(_ device: IOHIDDevice) {
        let id = HIDQueueContext.registryID(of: device)
        guard entries[id] == nil else { return }
        let info = HIDQueueContext.info(of: device)
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: reportSize)
        buffer.initialize(repeating: 0, count: reportSize)
        var entry = Entry(device: device, info: info, buffer: buffer, isOpen: false)

        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        log(String(format: "matched id=%llx pid=%04x open=0x%08x", id, info.productID, UInt32(bitPattern: result)))
        if result == kIOReturnSuccess {
            entry.isOpen = true
            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(
                device, buffer, reportSize,
                { context, result, sender, _, _, report, length in
                    guard let context, result == kIOReturnSuccess, let sender else { return }
                    let device = Unmanaged<IOHIDDevice>.fromOpaque(sender).takeUnretainedValue()
                    Unmanaged<HIDQueueContext>.fromOpaque(context).takeUnretainedValue()
                        .inputReport(from: device, report: report, length: length)
                }, context)
            IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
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
        log(String(format: "removed id=%llx", id))
        closeEntry(id, notify: true)
        promoteActiveIfNeeded()
    }

    private func inputReport(from device: IOHIDDevice, report: UnsafeMutablePointer<UInt8>, length: CFIndex) {
        let id = HIDQueueContext.registryID(of: device)
        log(String(format: "report len=%d %02x %02x", length, length > 0 ? report[0] : 0, length > 1 ? report[1] : 0))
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
            IOHIDDeviceUnscheduleFromRunLoop(entry.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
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
