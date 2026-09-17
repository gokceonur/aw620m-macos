import Foundation

/// `HIDTransport` backed by IOHIDManager. See `docs/protocol.md` §2.
public final class IOKitHIDTransport: HIDTransport, Sendable {
    public let events: AsyncStream<TransportEvent>
    private let context: HIDQueueContext

    public init(matching: [[String: Int]] = DeviceMatching.configurationInterface(), reportSize: Int = Packet.size) {
        let (stream, continuation) = AsyncStream<TransportEvent>.makeStream()
        events = stream
        context = HIDQueueContext(matching: matching, continuation: continuation, reportSize: reportSize)
    }

    public func start() async throws {
        try await context.start()
    }

    public func stop() async {
        await context.stop()
    }

    public func write(_ packet: Packet) async throws {
        try await context.write(packet)
    }
}
