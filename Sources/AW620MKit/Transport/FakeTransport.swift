import Foundation

/// In-memory transport for tests and the `--demo` mode.
///
/// Rules decide how a written packet is answered. `writes` records every packet in order.
public actor FakeTransport: HIDTransport {
    public struct Rule: Sendable {
        public let name: String
        public let matches: @Sendable (Packet) -> Bool
        public let replies: @Sendable (Packet) -> [[UInt8]]
        public let delay: Duration
        /// Ignore this many matching writes before starting to reply (simulates lost packets).
        public var dropFirst: Int

        public init(
            _ name: String,
            matches: @escaping @Sendable (Packet) -> Bool,
            replies: @escaping @Sendable (Packet) -> [[UInt8]],
            delay: Duration = .zero,
            dropFirst: Int = 0
        ) {
            self.name = name
            self.matches = matches
            self.replies = replies
            self.delay = delay
            self.dropFirst = dropFirst
        }
    }

    public nonisolated let events: AsyncStream<TransportEvent>
    private let continuation: AsyncStream<TransportEvent>.Continuation

    public private(set) var writes: [Packet] = []
    public private(set) var isStarted = false
    public private(set) var attachedInfo: DeviceInfo?
    private var rules: [Rule] = []
    private let attachOnStart: DeviceInfo?
    private var replyTasks: [Task<Void, Never>] = []

    public init(rules: [Rule] = [], attachOnStart: DeviceInfo? = .demoDongle) {
        let (stream, continuation) = AsyncStream<TransportEvent>.makeStream()
        events = stream
        self.continuation = continuation
        self.rules = rules
        self.attachOnStart = attachOnStart
    }

    // MARK: HIDTransport

    public func start() async throws {
        isStarted = true
        if let info = attachOnStart {
            attach(info)
        }
    }

    public func stop() async {
        isStarted = false
        for task in replyTasks { task.cancel() }
        replyTasks.removeAll()
        if let info = attachedInfo {
            attachedInfo = nil
            continuation.yield(.detached(info))
        }
    }

    public func write(_ packet: Packet) async throws {
        guard attachedInfo != nil else { throw TransportError.notAttached }
        writes.append(packet)
        for index in rules.indices where rules[index].matches(packet) {
            if rules[index].dropFirst > 0 {
                rules[index].dropFirst -= 1
                return
            }
            let replies = rules[index].replies(packet)
            let delay = rules[index].delay
            let task = Task { [continuation] in
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled else { return }
                for reply in replies {
                    continuation.yield(.inputReport(reply))
                }
            }
            replyTasks.append(task)
            return
        }
    }

    // MARK: Test controls

    public func attach(_ info: DeviceInfo = .demoDongle) {
        attachedInfo = info
        continuation.yield(.attached(info))
    }

    public func detach() {
        guard let info = attachedInfo else { return }
        attachedInfo = nil
        continuation.yield(.detached(info))
    }

    public func failOpen(_ error: TransportError, info: DeviceInfo = .demoDongle) {
        continuation.yield(.openFailed(info, error))
    }

    /// Emits an unsolicited input report, like the dongle's periodic status push.
    public func emit(_ report: [UInt8]) {
        continuation.yield(.inputReport(report))
    }

    /// Reports that the mouse lost its link, and keeps saying so when it is asked.
    public func fallAsleep() {
        rules.insert(
            Rule(
                "asleep",
                matches: { $0[0] == ProtocolConstants.Family.get && $0[1] == ProtocolConstants.Sub.rfLink },
                replies: { _ in [FakeTransport.rfLinkReport(linked: false)] }
            ), at: 0)
        emit(FakeTransport.rfLinkReport(linked: false))
    }

    /// Changes the active stage in the memory of the demo mouse, then reports it like the DPI button.
    public func pressDPIButton(movingTo stage: UInt8) async {
        for step in Command.setActiveDPIStage(stage).steps {
            for index in rules.indices where rules[index].matches(step.packet) { _ = rules[index].replies(step.packet) }
        }
        var push = Packet(prefix: [ProtocolConstants.Family.get, ProtocolConstants.Sub.buttonEvent, 0x0A, 0x00]).bytes
        emit(
            {
                push[12] = 0x42; return push
            }())
        push[12] = 0
        emit(push)
    }

    public func addRule(_ rule: Rule) {
        rules.append(rule)
    }

    /// Lets packets with this subcommand vanish, as if the radio link lost them. Nil ends it.
    public func losePackets(sub: UInt8?) {
        rules.removeAll { $0.name == "lost" }
        guard let sub else { return }
        rules.insert(Rule("lost", matches: { $0[1] == sub }, replies: { _ in [] }), at: 0)
    }

    public func clearWrites() {
        writes.removeAll()
    }

    // MARK: Demo

    /// A `c0 0a` status report in the layout of `docs/protocol.md` §4.
    public static func statusReport(battery: Int, linked: Bool = true, charging: Bool = false) -> [UInt8] {
        var report = [UInt8](repeating: 0, count: Packet.size)
        report[ProtocolConstants.Offset.family] = ProtocolConstants.Family.get
        report[ProtocolConstants.Offset.sub] = ProtocolConstants.Sub.battery
        report[ProtocolConstants.Offset.length] = 9
        report[ProtocolConstants.BatteryOffset.levelCopy] = UInt8(clamping: battery)
        report[ProtocolConstants.BatteryOffset.level] = UInt8(clamping: battery)
        report[ProtocolConstants.BatteryOffset.charging] = charging ? ProtocolConstants.ChargingCode.charging : 0
        return report
    }

    /// A transport that behaves like a linked mouse at 76 %, losing one percent per minute.
    /// It keeps DPI, polling rate and the button map per onboard profile, so the profile UI can be
    /// developed without hardware. Every other `0x40` packet is acknowledged with an echo.
    public static func demo(startBattery: Int = 76, isAttached: Bool = true) -> FakeTransport {
        let started = Date()
        let mouse = DemoMouse()
        let status = Rule(
            "status",
            matches: { $0[0] == ProtocolConstants.Family.get && $0[1] == ProtocolConstants.Sub.battery },
            replies: { _ in
                let elapsedMinutes = Int(Date().timeIntervalSince(started) / 60)
                return [statusReport(battery: max(5, startBattery - elapsedMinutes))]
            },
            delay: .milliseconds(30)
        )
        let link = Rule(
            "rf link",
            matches: { $0[0] == ProtocolConstants.Family.get && $0[1] == ProtocolConstants.Sub.rfLink },
            replies: { _ in [rfLinkReport(linked: true)] },
            delay: .milliseconds(10)
        )
        let deviceInfo = Rule(
            "device info",
            matches: { $0[0] == ProtocolConstants.Family.get && $0[1] == ProtocolConstants.Sub.deviceInformation },
            replies: { _ in [mouse.deviceInformationReply()] },
            delay: .milliseconds(30)
        )
        let buttonMap = Rule(
            "button map",
            matches: { $0[0] == ProtocolConstants.Family.get && $0[1] == ProtocolConstants.Sub.buttonMap },
            replies: { _ in [mouse.buttonMapReply()] },
            delay: .milliseconds(30)
        )
        let ack = Rule(
            "ack",
            matches: { $0[0] == ProtocolConstants.Family.set },
            replies: { packet in
                mouse.store(packet)
                var reply = [UInt8](repeating: 0, count: Packet.size)
                reply[0] = packet[0]
                reply[1] = packet[1]
                return [reply]
            },
            delay: .milliseconds(20)
        )
        return FakeTransport(rules: [status, link, deviceInfo, buttonMap, ack], attachOnStart: isAttached ? .demoDongle : nil)
    }

    /// The memory of the demo mouse. Rules run on the transport actor, but they are plain
    /// `@Sendable` closures, so the state is guarded by a lock.
    private final class DemoMouse: @unchecked Sendable {
        private struct Slot {
            var dpi = DPIStages.factoryDefault
            var rate = PollingRate.hz1000
            var functionCodes = [UInt8](repeating: ButtonFunctionCode.factoryDefault, count: 10)
        }

        private let lock = NSLock()
        private var profile: UInt8 = 1
        private var slots: [UInt8: Slot] = [:]

        func store(_ packet: Packet) {
            lock.lock()
            defer { lock.unlock() }
            let payload = ProtocolConstants.Offset.payload
            var slot = slots[profile] ?? Slot()
            switch packet[1] {
            case ProtocolConstants.Sub.profile:
                if ProtocolConstants.selectableProfiles.contains(Int(packet[payload])) { profile = packet[payload] }
                return
            case ProtocolConstants.Sub.dpi:
                slot.dpi.activeIndex = min(Int(packet[payload]), DPIStages.count - 1)
                if packet[payload + 1] == 1 {
                    for stage in 0..<DPIStages.count {
                        let offset = payload + 2 + stage * 2
                        slot.dpi.values[stage] = (Int(packet[offset]) | Int(packet[offset + 1]) << 8) * ProtocolConstants.dpiUnit
                    }
                }
            case ProtocolConstants.Sub.reportRate:
                slot.rate = PollingRate(rawValue: packet[payload]) ?? slot.rate
            case ProtocolConstants.Sub.button:
                let button = Int(packet[payload])
                if (1...slot.functionCodes.count).contains(button) { slot.functionCodes[button - 1] = packet[payload + 1] }
            case ProtocolConstants.Sub.resetDefaults:
                slots.removeAll()
                return
            default:
                return
            }
            slots[profile] = slot
        }

        func deviceInformationReply() -> [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            let slot = slots[profile] ?? Slot()
            return FakeTransport.demoDeviceInformation(dpi: slot.dpi, rate: slot.rate, profile: profile)
        }

        func buttonMapReply() -> [UInt8] {
            lock.lock()
            defer { lock.unlock() }
            var reply = [UInt8](repeating: 0, count: Packet.size)
            reply[0] = ProtocolConstants.Family.get
            reply[1] = ProtocolConstants.Sub.buttonMap
            let codes = (slots[profile] ?? Slot()).functionCodes
            for (index, code) in codes.enumerated() { reply[ProtocolConstants.Offset.payload + index] = code }
            return reply
        }
    }

    /// A `c0 09` reply: `cc` linked, `dd` not linked.
    public static func rfLinkReport(linked: Bool) -> [UInt8] {
        var report = [UInt8](repeating: 0, count: Packet.size)
        report[0] = ProtocolConstants.Family.get
        report[1] = ProtocolConstants.Sub.rfLink
        report[2] = 1
        report[4] = linked ? ProtocolConstants.rfLinkedMarker : ProtocolConstants.rfNotLinkedMarker
        return report
    }

    /// The `c0 0a` failure the dongle sends while the mouse is not linked: `c0 0a 03 00 ec fa 0d`.
    public static func statusNotLinkedReport() -> [UInt8] {
        var report = [UInt8](repeating: 0, count: Packet.size)
        report[0...6] = [0xC0, 0x0A, 0x03, 0x00, 0xEC, 0xFA, 0x0D]
        return report
    }

    /// A `c0 00` reply: firmware 1.0.0.3, profile 1, 1000 Hz, factory DPI stages.
    public static func demoDeviceInformation(dpi: DPIStages = .factoryDefault, rate: PollingRate = .hz1000, profile: UInt8 = 1) -> [UInt8] {
        typealias O = ProtocolConstants.DeviceInfoOffset
        var reply = [UInt8](repeating: 0, count: Packet.size)
        reply[0] = ProtocolConstants.Family.get
        reply[1] = ProtocolConstants.Sub.deviceInformation
        reply[2] = 0x3C
        reply[O.firmwareVersion...(O.firmwareVersion + 3)] = [1, 0, 0, 3]
        reply[O.productID] = UInt8(ProtocolConstants.dongleProductID & 0xFF)
        reply[O.productID + 1] = UInt8(ProtocolConstants.dongleProductID >> 8)
        reply[O.currentProfile] = profile
        reply[O.reportRate] = rate.rawValue
        reply[O.activeDPIIndex] = UInt8(dpi.activeIndex)
        for (index, value) in dpi.values.enumerated() {
            let units = UInt16(value / ProtocolConstants.dpiUnit)
            reply[O.dpiLevels + index * 2] = UInt8(units & 0xFF)
            reply[O.dpiLevels + index * 2 + 1] = UInt8(units >> 8)
        }
        reply[O.liftOffDistance] = 2
        reply[O.rfMouseFirmware...(O.rfMouseFirmware + 3)] = [1, 0, 0, 5]
        reply[O.rfDongleFirmware...(O.rfDongleFirmware + 3)] = [1, 0, 0, 7]
        return reply
    }
}
