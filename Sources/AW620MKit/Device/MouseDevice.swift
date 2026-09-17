import Foundation

/// Serializes traffic to one configuration interface: one packet in flight, reply matching,
/// timeouts and retries, hot-plug tracking, and the periodic status refresh.
public actor MouseDevice {
    public enum Event: Sendable {
        case attached(DeviceInfo)
        case detached
        case status(StatusReport)
        /// Every input report, raw and parsed. Status reports are also delivered as `.status`.
        case report([UInt8], Response)
        case openFailed(TransportError)
    }

    private let transport: any HIDTransport
    public let policy: RetryPolicy

    public private(set) var info: DeviceInfo?
    public private(set) var lastStatus: StatusReport?
    public private(set) var lastStatusDate: Date?
    public private(set) var lastOpenFailure: TransportError?

    private var subscribers: [UUID: AsyncStream<Event>.Continuation] = [:]
    private var pumpTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    /// Receives every input report while a `send` is waiting for its reply.
    private var pendingReplies: AsyncStream<[UInt8]>.Continuation?
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isStarted = false

    public init(transport: any HIDTransport, policy: RetryPolicy = .default) {
        self.transport = transport
        self.policy = policy
    }

    // MARK: Lifecycle

    public func start() async throws {
        guard !isStarted else { return }
        isStarted = true
        // The transport's event stream is single-consumer and would end for good if this task were
        // cancelled, so it is created once and survives `stop()`; `start()` after `stop()` reuses it.
        if pumpTask == nil {
            pumpTask = Task { [weak self, transport] in
                for await event in transport.events {
                    guard let self else { return }
                    await self.handle(event)
                }
            }
        }
        try await transport.start()
    }

    public func stop() async {
        guard isStarted else { return }
        isStarted = false
        refreshTask?.cancel()
        refreshTask = nil
        await transport.stop()
        pendingReplies?.finish()
        pendingReplies = nil
        info = nil
        lastStatus = nil
        for (_, continuation) in subscribers { continuation.finish() }
        subscribers.removeAll()
    }

    deinit {
        pumpTask?.cancel()
    }

    /// A new stream of device events. Each subscriber gets every event from now on.
    public func events() -> AsyncStream<Event> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Event>.makeStream()
        subscribers[id] = continuation
        continuation.onTermination = { _ in
            Task { await self.removeSubscriber(id) }
        }
        return stream
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }

    private func publish(_ event: Event) {
        for (_, continuation) in subscribers {
            continuation.yield(event)
        }
    }

    public var isAttached: Bool { info != nil }

    /// True when the last status report said the mouse is linked to the dongle.
    /// Nil when no status has been seen yet.
    public var isMouseAwake: Bool? { lastStatus?.isMouseLinked }

    // MARK: Incoming

    private func handle(_ event: TransportEvent) {
        switch event {
        case .attached(let deviceInfo):
            info = deviceInfo
            lastOpenFailure = nil
            publish(.attached(deviceInfo))
            startRefreshTimer()
            if policy.requestStatusOnAttach {
                Task { _ = try? await self.requestStatus() }
            }
        case .detached:
            info = nil
            lastStatus = nil
            refreshTask?.cancel()
            refreshTask = nil
            pendingReplies?.finish()
            pendingReplies = nil
            publish(.detached)
        case .inputReport(let bytes):
            pendingReplies?.yield(bytes)
            let response = ResponseParser.parse(bytes)
            if case .status(let status) = response {
                lastStatus = status
                lastStatusDate = Date()
                publish(.status(status))
            }
            publish(.report(bytes, response))
        case .openFailed(_, let error):
            lastOpenFailure = error
            publish(.openFailed(error))
        }
    }

    private func startRefreshTimer() {
        refreshTask?.cancel()
        guard let interval = policy.statusRefreshInterval else { return }
        refreshTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled else { return }
                _ = try? await self.requestStatus()
            }
        }
    }

    // MARK: Sending

    /// Writes one packet. With a matcher, waits for the matching reply and retries on silence.
    /// Returns the reply, or nil for fire-and-forget packets.
    public func send(_ packet: Packet, expectingReply matcher: ReplyMatcher? = nil) async throws -> [UInt8]? {
        await acquire()
        defer { release() }
        guard info != nil else { throw DeviceError.notAttached }

        var attempt = 0
        while true {
            do {
                return try await attemptSend(packet, matcher: matcher)
            } catch DeviceError.timeout where attempt + 1 < policy.maxAttempts {
                try await Task.sleep(for: policy.backoff(afterAttempt: attempt))
                attempt += 1
                guard info != nil else { throw DeviceError.notAttached }
            }
        }
    }

    private func attemptSend(_ packet: Packet, matcher: ReplyMatcher?) async throws -> [UInt8]? {
        guard let matcher else {
            try await write(packet)
            return nil
        }
        let (replies, continuation) = AsyncStream<[UInt8]>.makeStream()
        pendingReplies = continuation
        defer {
            pendingReplies = nil
            continuation.finish()
        }
        try await write(packet)
        let timeout = policy.replyTimeout
        return try await withThrowingTaskGroup(of: [UInt8].self) { group in
            group.addTask {
                for await report in replies where matcher.matches(report) {
                    return report
                }
                throw DeviceError.notAttached
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw DeviceError.timeout
            }
            guard let first = try await group.next() else { throw DeviceError.timeout }
            group.cancelAll()
            return first
        }
    }

    private func write(_ packet: Packet) async throws {
        do {
            try await transport.write(packet)
        } catch let error as TransportError {
            switch error {
            case .notAttached: throw DeviceError.notAttached
            default: throw DeviceError.transport(error)
            }
        }
    }

    /// Runs every step of a command in order, honouring per-step delays.
    /// Returns the replies of the steps that expected one. Throws `deviceRejected` when the echo
    /// carries the `0xFA` failure marker (§3).
    @discardableResult
    public func run(_ command: Command) async throws -> [[UInt8]] {
        guard let info else { throw DeviceError.notAttached }
        if command.requiresMouseAwake, lastStatus?.isMouseLinked == false {
            throw DeviceError.mouseAsleep
        }
        var replies: [[UInt8]] = []
        for step in command.steps(productID: info.productID) {
            if step.delayAfter > .zero {
                try await Task.sleep(for: step.delayAfter)
            }
            if let reply = try await send(step.packet, expectingReply: step.replyMatcher) {
                if case .ack(_, _, true, let code) = ResponseParser.parse(reply) {
                    throw DeviceError.deviceRejected(command: command, code: code)
                }
                replies.append(reply)
            }
        }
        return replies
    }

    /// Waits until a device is attached, or throws after `timeout`.
    public func waitForAttach(timeout: Duration) async throws {
        if info != nil { return }
        let stream = events()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                for await event in stream {
                    if case .attached = event { return }
                    if case .openFailed(let error) = event { throw DeviceError.transport(error) }
                }
                throw DeviceError.notAttached
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw DeviceError.notAttached
            }
            try await group.next()
            group.cancelAll()
        }
    }

    // MARK: One-in-flight gate (FIFO)

    private func acquire() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }
}
