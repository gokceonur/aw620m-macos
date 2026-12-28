import Foundation
import Testing

@testable import AW620MKit

@Suite struct StatusReportTests {
    private func report(_ hex: String) -> [UInt8] { Packet(hexString: hex)!.bytes }

    @Test func realLinkedReply() {
        // docs/captures/01-readback-status.jsonl
        let status = StatusReport.parse(report("c0 0a 09 00 00 46 00 00 e3 01 46 00 00"))
        #expect(status?.batteryPercent == 70)
        #expect(status?.isMouseLinked == true)
        #expect(status?.isCharging == false)
    }

    @Test func notLinkedFailureIsNotAStatus() {
        // docs/captures/01-dongle-only-status.jsonl
        #expect(StatusReport.parse(report("c0 0a 03 00 ec fa 0d")) == nil)
        #expect({ if case .ack(0xC0, 0x0A, true, 0x0D) = ResponseParser.parse(report("c0 0a 03 00 ec fa 0d")) { true } else { false } }())
    }

    @Test func chargingCodes() {
        #expect(StatusReport.parse(report("c0 0a 00 00 01 00 00 00 00 00 10 01 00"))?.isCharging == true)
        let quick = StatusReport.parse(report("c0 0a 00 00 01 00 00 00 00 00 10 02 00"))
        #expect(quick?.isCharging == true)
        #expect(quick?.isQuickCharging == true)
    }

    @Test func rejectsOtherReportsAndBadValues() {
        #expect(StatusReport.parse(report("c0 09 00 00 cc")) == nil)
        #expect(StatusReport.parse(report("40 0a 00 00 01 00 00 00 00 00 3c")) == nil)
        #expect(StatusReport.parse(report("c0 0a 00 00 01 00 00 00 00 00 ff")) == nil)
        #expect(StatusReport.parse(report("c0 0a 00 00 01 fa 00 00 00 00 3c")) == nil)
        #expect(StatusReport.parse([0xC0, 0x0A]) == nil)
    }

    @Test func recordedFixturesAllParse() throws {
        let url = try #require(Bundle.module.url(forResource: "recorded-status", withExtension: "jsonl", subdirectory: "Fixtures"))
        let text = try String(contentsOf: url, encoding: .utf8)
        var count = 0
        for line in text.split(separator: "\n") where !line.isEmpty {
            let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            let hex = try #require(object["hex"] as? String)
            let expect = try #require(object["expect"] as? [String: Any])
            let status = try #require(StatusReport.parse(report(hex)))
            #expect(status.batteryPercent == expect["battery"] as? Int)
            #expect(status.isMouseLinked == expect["linked"] as? Bool)
            #expect(status.isCharging == expect["charging"] as? Bool)
            if let quick = expect["quick"] as? Bool { #expect(status.isQuickCharging == quick) }
            if let critical = expect["critical"] as? Bool { #expect(status.isBatteryCritical == critical) }
            if let endurance = expect["endurance"] as? Bool { #expect(status.isEnduranceMode == endurance) }
            count += 1
        }
        #expect(count >= 4)
    }

    @Test func responseParserClassifies() {
        #expect({ if case .status = ResponseParser.parse(report("c0 0a 00 00 01 00 00 00 00 00 3c")) { true } else { false } }())
        #expect({ if case .rfLink(let r) = ResponseParser.parse(report("c0 09 00 00 cc")) { r.isLinked } else { false } }())
        #expect({ if case .ack(0x40, 0x06, false, 0) = ResponseParser.parse(report("40 06 0c 00 01 00 00")) { true } else { false } }())
        #expect({ if case .ack(0x40, 0x06, true, 3) = ResponseParser.parse(report("40 06 0c 00 00 fa 03")) { true } else { false } }())
        #expect({ if case .unknown = ResponseParser.parse(report("01 02 03 04 05 06 07")) { true } else { false } }())
    }

    @Test func buttonEventDPIUp() {
        var bytes = report("c0 07 0a 00")
        bytes[12] = 66
        #expect(ButtonEvent.parse(bytes)?.kind == .dpiUp)
        bytes[12] = 0
        bytes[13] = 67
        #expect(ButtonEvent.parse(bytes)?.kind == .dpiDown)
        bytes[13] = 0
        bytes[4 + 4] = 0xB0
        #expect(ButtonEvent.parse(bytes)?.kind == .pressed(.side2))
    }

    @Test func buttonEventReleasedAndUnknownContent() {
        var bytes = report("c0 07 0a 00")
        #expect(ButtonEvent.parse(bytes)?.kind == .released)
        // Not a marker the app knows: reported as `other`, so the app re-reads `c0 00`.
        bytes[4 + 8] = 0x41
        #expect(ButtonEvent.parse(bytes)?.kind == .other)
    }
}
