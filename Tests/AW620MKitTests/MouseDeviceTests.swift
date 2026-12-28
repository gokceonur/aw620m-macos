import Foundation
import Testing

@testable import AW620MKit

@Suite struct MouseDeviceTests {
    static func statusRule(battery: Int = 60, linked: Bool = true, delay: Duration = .zero, dropFirst: Int = 0) -> FakeTransport.Rule {
        FakeTransport.Rule(
            "status", matches: { $0[0] == 0xC0 && $0[1] == 0x0A },
            replies: { _ in [linked ? FakeTransport.statusReport(battery: battery) : FakeTransport.statusNotLinkedReport()] },
            delay: delay, dropFirst: dropFirst)
    }

    static func linkRule(linked: Bool = true) -> FakeTransport.Rule {
        FakeTransport.Rule("link", matches: { $0[0] == 0xC0 && $0[1] == 0x09 }, replies: { _ in [FakeTransport.rfLinkReport(linked: linked)] })
    }

    static func ackRule(_ family: UInt8 = 0x40, failed: Bool = false, code: UInt8 = 0) -> FakeTransport.Rule {
        FakeTransport.Rule(
            "ack", matches: { $0[0] == family },
            replies: { packet in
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

    /// Waits for the first event matching `predicate`, or returns nil after `timeout`.
    static func first(in stream: AsyncStream<MouseDevice.Event>, timeout: Duration = .seconds(2), where predicate: @escaping @Sendable (MouseDevice.Event) -> Bool) async -> MouseDevice.Event? {
        await withTaskGroup(of: MouseDevice.Event?.self) { group in
            group.addTask {
                for await event in stream where predicate(event) { return event }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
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

    @Test func attachQueriesLinkThenStatus() async throws {
        let transport = FakeTransport(rules: [Self.linkRule(), Self.statusRule(battery: 77)])
        let device = MouseDevice(transport: transport, policy: .testWithAutoStatus)
        let events = await device.events()
        try await device.start()
        let collected = await Self.collect(events, count: 5)
        let kinds = collected.map { event -> String in
            switch event {
            case .attached: "attached"
            case .link(let linked): "link(\(linked))"
            case .status(let s): "status(\(s.batteryPercent))"
            case .report: "report"
            default: "other"
            }
        }
        #expect(kinds.filter { $0 != "report" } == ["attached", "link(true)", "status(77)"])
        let writes = await transport.writes
        #expect(writes.map { $0[1] } == [0x09, 0x0A])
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
        let transport = FakeTransport(rules: [Self.linkRule(linked: false), Self.statusRule(linked: false), Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .testWithAutoStatus)
        let events = await device.events()
        try await device.start()
        _ = await Self.collect(events, count: 3) // attached, link(false), report
        #expect(await device.isMouseLinked == false)
        await transport.clearWrites()
        await #expect(throws: DeviceError.mouseAsleep) {
            try await device.apply(MouseSettings.Diff(dpi: .factoryDefault, pollingRate: nil, lighting: [:], buttons: [:]), profileIndex: 0)
        }
        #expect(await transport.writes.isEmpty)
        // A status query is still sent; the dongle answers `fa 0d`, which maps to mouseAsleep.
        await #expect(throws: DeviceError.mouseAsleep) {
            try await device.requestStatus()
        }
        #expect(await transport.writes.count == 1)
        await device.stop()
    }

    @Test func linkPushTriggersStatus() async throws {
        let transport = FakeTransport(rules: [Self.linkRule(linked: false), Self.statusRule(battery: 88)])
        let device = MouseDevice(transport: transport, policy: .testWithAutoStatus)
        let events = await device.events()
        try await device.start()
        _ = await Self.collect(events, count: 3)
        await transport.emit(FakeTransport.rfLinkReport(linked: true))
        let next = await Self.collect(events, count: 4)
        let sawStatus = next.contains { if case .status(let s) = $0 { s.batteryPercent == 88 } else { false } }
        #expect(sawStatus)
        #expect(await device.isMouseLinked == true)
        await device.stop()
    }

    @Test func unsolicitedStatusUpdatesLastStatus() async throws {
        let transport = FakeTransport(rules: [])
        let device = MouseDevice(transport: transport, policy: .test)
        let events = await device.events()
        try await device.start()
        _ = await Self.collect(events, count: 1)
        await transport.emit(FakeTransport.statusReport(battery: 33, linked: true))
        let status = await Self.first(in: events) { if case .status = $0 { true } else { false } }
        if case .status(let s) = status { #expect(s.batteryPercent == 33) } else { Issue.record("expected status event") }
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
        try await device.apply(diff, profileIndex: 1)
        let subs = await transport.writes.map { [$0[0], $0[1]] }
        #expect(subs == [[0x40, 0x03], [0x40, 0x06], [0x40, 0x04], [0x40, 0x60], [0x40, 0x11], [0x40, 0x60], [0x40, 0x1A], [0x40, 0x60]])
        await device.stop()
    }

    /// The app shows a button without an entry as "unknown", so the result must name all of them.
    @Test func activationReportsEveryButton() async throws {
        let transport = FakeTransport.demo()
        let device = MouseDevice(transport: transport, policy: RetryPolicy(maxAttempts: 2, backoff: [.milliseconds(5)], replyTimeout: .seconds(2), statusRefreshInterval: nil, requestStatusOnAttach: false))
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        var profile = MouseProfile.factoryDefault(slot: 2)
        profile.isSynced = true
        profile.settings.buttons = [.side1: .sniper]
        let activation = try await device.activateProfile(profile)
        #expect(activation.settings.buttons[.side1] == .sniper)
        #expect(Set(activation.settings.buttons.keys) == Set(ButtonAction.physicalButtons))
        await device.stop()
    }

    @Test func applyNeverWritesTheLeftButton() async throws {
        let transport = FakeTransport.demo()
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        var target = MouseSettings()
        target.buttons = [.left: .disabled]
        try await device.apply(MouseSettings.diff(from: MouseSettings(), to: target), profileIndex: 0)
        #expect(await transport.writes.allSatisfy { !($0[0] == 0x40 && $0[1] == ProtocolConstants.Sub.button) })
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
        let attached = await Self.first(in: events) { if case .attached = $0 { true } else { false } }
        #expect(attached != nil, "expected attached after restart")
        let status = try await device.requestStatus()
        #expect(status.batteryPercent == 50)
        await device.stop()
    }

    @Test func applyOnProfileZeroSkipsSelect() async throws {
        let transport = FakeTransport(rules: [Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        try await device.apply(MouseSettings.Diff(dpi: nil, pollingRate: .hz500, lighting: [:], buttons: [:]), profileIndex: 0)
        let subs = await transport.writes.map { $0[1] }
        #expect(subs == [0x04, 0x60])
        await device.stop()
    }

    // MARK: Profile activation

    /// `FakeTransport.demo()` keeps DPI, polling rate and buttons per onboard profile.
    private static func demoDevice() async throws -> (FakeTransport, MouseDevice) {
        let transport = FakeTransport.demo()
        // The demo rules answer after 20…30 ms, longer than the reply timeout of `.test`.
        let policy = RetryPolicy(maxAttempts: 1, backoff: [.milliseconds(1)], replyTimeout: .seconds(2), statusRefreshInterval: nil, requestStatusOnAttach: false)
        let device = MouseDevice(transport: transport, policy: policy)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        _ = try await device.requestStatus()
        await transport.clearWrites()
        return (transport, device)
    }

    @Test func firstActivationAdoptsDeviceValuesAndWritesOnlyLighting() async throws {
        let (transport, device) = try await Self.demoDevice()
        var profile = MouseProfile.factoryDefault(slot: 2)
        profile.settings.dpi = DPIStages(values: [400, 500, 600, 700, 800], activeIndex: 3)
        let activation = try await device.activateProfile(profile)
        // The demo mouse reports factory DPI for slot 2; a profile that never met the mouse takes it.
        #expect(activation.settings.dpi == .factoryDefault)
        #expect(activation.settings.lighting == profile.settings.lighting)
        #expect(activation.settings.profileIndex == 2)
        #expect(activation.written.isEmpty)
        #expect(activation.information.currentProfile == 2)
        let subs = await transport.writes.map { [$0[0], $0[1]] }
        #expect(subs == [[0x40, 0x03], [0xC0, 0x00], [0xC0, 0x02], [0x40, 0x11], [0x40, 0x12], [0x40, 0x13]])
        #expect(await transport.writes[0][4] == 2)
        await device.stop()
    }

    @Test func syncedProfileWinsOverTheMouse() async throws {
        let (transport, device) = try await Self.demoDevice()
        var profile = MouseProfile.factoryDefault(slot: 3)
        profile.isSynced = true
        profile.settings.dpi = DPIStages(values: [400, 500, 600, 700, 800], activeIndex: 3)
        profile.settings.buttons[.side2] = .keyboard(KeyboardKey(usage: 0x68))
        let activation = try await device.activateProfile(profile)
        #expect(activation.settings.dpi == profile.settings.dpi)
        #expect(activation.settings.lighting == profile.settings.lighting)
        #expect(activation.settings.buttons[.side2] == .keyboard(KeyboardKey(usage: 0x68)))
        #expect(activation.settings.buttons[.side1] == .factoryDefault)
        #expect(activation.written.dpi == profile.settings.dpi)
        #expect(activation.information.dpi == profile.settings.dpi)
        let subs = await transport.writes.map { [$0[0], $0[1]] }
        // select, two reads, DPI + save, macro row of slot 19 + button + save, three zones, info read.
        let macroSub = ProtocolConstants.Sub.macroSlotBase + ButtonAction.macroSlot(profile: 3, button: .side2) - 1
        #expect(
            subs == [
                [0x40, 0x03], [0xC0, 0x00], [0xC0, 0x02],
                [0x40, 0x06], [0x40, 0x60],
                [0x40, macroSub], [0x40, 0x1A], [0x40, 0x60],
                [0x40, 0x11], [0x40, 0x12], [0x40, 0x13],
                [0xC0, 0x00],
            ])
        // A second activation finds the mouse in sync: only the select, the reads and the lighting.
        await transport.clearWrites()
        let again = try await device.activateProfile(profile)
        #expect(again.written.isEmpty)
        #expect(await transport.writes.count == 6)
        await device.stop()
    }

    @Test func mediaKeyAndPreviousProfileAreWrittenOnceAndThenRecognized() async throws {
        let (transport, device) = try await Self.demoDevice()
        var profile = MouseProfile.factoryDefault(slot: 2)
        profile.isSynced = true
        profile.settings.buttons[.side1] = .media(.volumeUp)
        profile.settings.buttons[.dpiDown] = .previousProfile
        let activation = try await device.activateProfile(profile)
        #expect(activation.written.buttons == [.side1: .media(.volumeUp), .dpiDown: .previousProfile])
        let macroSub = ProtocolConstants.Sub.macroSlotBase + ButtonAction.macroSlot(profile: 2, button: .side1) - 1
        let writes = await transport.writes
        let macroRow = writes.first { $0[1] == macroSub }?.bytes
        // The press action of the row: consumer type 2, usage 0x00E9 little-endian.
        #expect(macroRow.map { Array($0[10...12]) } == [0x02, 0xE9, 0x00])
        // "Previous profile" reaches the mouse as function 0 (disabled) on button 10.
        let buttonWrite = writes.first { $0[1] == 0x1A && $0[4] == 10 }?.bytes
        #expect(buttonWrite?[5] == 0)
        // The mouse reports a macro slot and "disabled"; the stored profile explains both.
        await transport.clearWrites()
        let again = try await device.activateProfile(profile)
        #expect(again.written.isEmpty)
        #expect(again.settings.buttons[.dpiDown] == .previousProfile)
        #expect(again.settings.buttons[.side1] == .media(.volumeUp))
        await device.stop()
    }

    @Test func demoMouseKeepsProfilesApart() async throws {
        let (_, device) = try await Self.demoDevice()
        var gaming = MouseProfile.factoryDefault(slot: 2)
        gaming.isSynced = true
        gaming.settings.dpi = DPIStages(values: [3200, 3200, 3200, 3200, 3200], activeIndex: 0)
        _ = try await device.activateProfile(gaming)
        var work = MouseProfile.factoryDefault(slot: 1)
        work.isSynced = true
        let back = try await device.activateProfile(work)
        #expect(back.written.isEmpty)
        #expect(back.information.currentProfile == 1)
        #expect(back.information.dpi == .factoryDefault)
        await device.stop()
    }

    @Test func activationFailsWhileTheMouseSleeps() async throws {
        // The dongle answers `c0 00` itself while the mouse sleeps: every DPI stage is 0.
        let asleepInfo = Packet(prefix: [0xC0, 0x00, 0x20, 0x00, 0x00, 0x03, 0x00, 0x00, 0x2D, 0x30]).bytes
        let info = FakeTransport.Rule("asleep info", matches: { $0[0] == 0xC0 && $0[1] == 0x00 }, replies: { _ in [asleepInfo] })
        let transport = FakeTransport(rules: [info, Self.ackRule()])
        let device = MouseDevice(transport: transport, policy: .test)
        try await device.start()
        try await device.waitForAttach(timeout: .seconds(1))
        await #expect(throws: DeviceError.mouseAsleep) {
            try await device.readSnapshot()
        }
        await device.stop()
    }
}
