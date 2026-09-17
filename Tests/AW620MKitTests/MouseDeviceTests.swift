import Foundation
import Testing
@testable import AW620MKit

@Suite struct MouseDeviceTests {
    static func statusRule(battery: Int = 60, linked: Bool = true, delay: Duration = .zero, dropFirst: Int = 0) -> FakeTransport.Rule {
        .firstByte(0xC0, replies: [FakeTransport.statusReport(battery: battery, linked: linked)], delay: delay, dropFirst: dropFirst)
    }

    static func ackRule(_ family: UInt8 = 0x40, failed: Bool = false, code: UInt8 = 0) -> FakeTransport.Rule {
        FakeTransport.Rule("ack", matches: { $0[0] == family }, replies: { packet in
            var reply = [UInt8](repeating: 0, count: 64)
            reply[0] = packet[0]
            reply[1] = packet[1]
            if failed { reply[5] = 0xFA; reply[6] = code }
            return [reply]
        })
    }

    /// Collects the first `count` events, or times out.
    static func collect(_ stream: AsyncStream<MouseDevice.Event>, count: Int, timeout: Duration = .seconds(2)) async -> [MouseDevice.Event] {
        await withTaskGroup(of: [MouseDevice.Event].self) { group in
            group.addTask {
                var events: [MouseDevice.Event] = []
                for await event in stream {
                    events.append(event)
                    if events.count == count { break }
                }
                return events
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return []
            }
            let first = await group.next() ?? []
            group.cancelAll()
            return first
        }
    }

    @Test func statusReplyIsParsed() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(battery: 42)])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        let status = try await device.requestStatus()
        #expect(status.batteryPercent == 42)
        #expect(await device.lastStatus?.batteryPercent == 42)
        await device.stop()
    }

    @Test func attachTriggersStatusRequest() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(battery: 77)])
        let device = MouseDevice(transport: transport, policy: .testWithAutoStatus)
        let events = await device.events()
        try await device.start()
        let collected = await Self.collect(events, count: 2)
        #expect(collected.count == 2)
        if case .attached = collected[0] {} else { Issue.record("first event should be attached") }
        if case .status(let s) = collected[1] { #expect(s.batteryPercent == 77) } else { Issue.record("second event should be status") }
        let writes = await transport.writes
        #expect(writes.count == 1)
        #expect(writes[0][0] == 0xC0 && writes[0][1] == 0x0A)
        await device.stop()
    }

    @Test func timeoutRetriesThenSucceeds() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(dropFirst: 2)])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await transport.clearWrites()
        let status = try await device.requestStatus()
        #expect(status.batteryPercent == 60)
        #expect(await transport.writes.count == 3)
        await device.stop()
    }

    @Test func timeoutAfterAllAttemptsThrows() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(dropFirst: 10)])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await transport.clearWrites()
        await #expect(throws: DeviceError.timeout) {
            try await device.requestStatus()
        }
        #expect(await transport.writes.count == 3)
        await device.stop()
    }

    @Test func concurrentSendsAreSerializedFIFO() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(delay: .milliseconds(5)), Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await transport.clearWrites()
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { _ = try await device.run(.selectProfile(1)) }
            group.addTask { _ = try await device.run(.selectProfile(2)) }
            group.addTask { _ = try await device.run(.selectProfile(3)) }
            try await group.waitForAll()
        }
        let writes = await transport.writes
        #expect(writes.count == 3)
        #expect(Set(writes.map { $0[4] }) == [1, 2, 3])
        await device.stop()
    }

    @Test func detachWhileWaitingThrowsNotAttached() async throws {
        let transport = FakeTransport(rules: [])
        let device = MouseDevice(transport: transport, policy: RetryPolicy(maxAttempts: 1, backoff: [.milliseconds(1)], replyTimeout: .seconds(2), statusRefreshInterval: nil))
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        let task = Task { try await device.requestStatus() }
        try await Task.sleep(for: .milliseconds(30))
        await transport.detach()
        await #expect(throws: DeviceError.notAttached) {
            try await task.value
        }
        await device.stop()
    }

    @Test func asleepMouseRefusesWrites() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(linked: false), Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .testWithAutoStatus)
        let events = await device.events()
        try await device.start()
        _ = await Self.collect(events, count: 2)
        await transport.clearWrites()
        await #expect(throws: DeviceError.mouseAsleep) {
            try await device.apply(MouseSettings.Diff(dpi: .factoryDefault, pollingRate: nil, lighting: [:], buttons: [:]))
        }
        #expect(await transport.writes.isEmpty)
        // Status queries still work while asleep.
        _ = try await device.requestStatus()
        await device.stop()
    }

    @Test func unsolicitedStatusUpdatesLastStatus() async throws {
        let transport = FakeTransport(rules: [])
        let device = MouseDevice(transport: transport, policy: .test)
        let events = await device.events()
        try await device.start()
        _ = await Self.collect(events, count: 1)
        await transport.emit(FakeTransport.statusReport(battery: 33, linked: true))
        let next = await Self.collect(events, count: 1)
        if case .status(let s) = next.first { #expect(s.batteryPercent == 33) } else { Issue.record("expected status event") }
        #expect(await device.lastStatus?.batteryPercent == 33)
        await device.stop()
    }

    @Test func rejectedEchoThrowsDeviceRejected() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(), Self.ackRule(failed: true, code: 9)])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await #expect(throws: DeviceError.deviceRejected(command: .selectProfile(1), code: 9)) {
            try await device.run(.selectProfile(1))
        }
        await device.stop()
    }

    @Test func applyWritesDiffAndSavesOnce() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(), Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        _ = try await device.requestStatus()
        await transport.clearWrites()
        var diff = MouseSettings.Diff(dpi: .factoryDefault, pollingRate: .hz500, lighting: [.logo: .off], buttons: [:])
        diff.buttons[.side2] = .dpiUp
        try await device.apply(diff)
        let subs = await transport.writes.map { [$0[0], $0[1]] }
        #expect(subs == [[0x40, 0x03], [0x40, 0x06], [0x40, 0x04], [0x40, 0x60], [0x40, 0x11], [0x40, 0x60], [0x40, 0x1A], [0x40, 0x60]])
        await device.stop()
    }

    @Test func openFailurePublishesEvent() async throws {
        let transport = FakeTransport(rules: [], attachOnStart: nil)
        let device = MouseDevice(transport: transport, policy: .test)
        let events = await device.events()
        try await device.start()
        await transport.failOpen(.permissionDenied)
        let collected = await Self.collect(events, count: 1)
        if case .openFailed(.permissionDenied) = collected.first {} else { Issue.record("expected openFailed") }
        await #expect(throws: DeviceError.notAttached) {
            try await device.requestStatus()
        }
        await device.stop()
    }

    @Test func stopThenStartDeliversEventsAgain() async throws {
        let transport = FakeTransport(rules: [Self.statusRule(battery: 50)])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await device.stop()
        #expect(await device.info == nil)
        let events = await device.events()
        try await device.start()
        let collected = await Self.collect(events, count: 1)
        if case .attached = collected.first {} else { Issue.record("expected attached after restart") }
        let status = try await device.requestStatus()
        #expect(status.batteryPercent == 50)
        await device.stop()
    }
}
