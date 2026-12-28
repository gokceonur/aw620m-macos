import AW620MKit
import Foundation

struct ProbeOptions {
    var seconds: Double = 90
    var waitMilliseconds: Int = 1000
    var outPath: String?
    var recordPath: String?
    var dryRun = false
    var iKnow = false
    var positional: [String] = []
}

enum ProbeError: Error, CustomStringConvertible {
    case usage(String)
    case refused(String)
    case forbidden(String)
    case notAttached
    case permission

    var description: String {
        switch self {
        case .usage(let text): "usage: \(text)"
        case .refused(let reason): "refused: \(reason) (pass --i-know to override)"
        case .forbidden(let reason): "refused: \(reason); no override exists"
        case .notAttached: "no AW620M configuration interface attached (check `hidprobe list`)"
        case .permission: "Input Monitoring permission denied. Grant it to your terminal in System Settings › Privacy & Security › Input Monitoring, then retry."
        }
    }
}

/// Writes `{t, dir, hex}` lines and plain hex lines.
final class Recorder: @unchecked Sendable {
    private let handle: FileHandle?
    private let hexHandle: FileHandle?
    private let start = Date()
    private let lock = NSLock()

    init(jsonPath: String?, hexPath: String?) {
        func open(_ path: String?) -> FileHandle? {
            guard let path else { return nil }
            FileManager.default.createFile(atPath: path, contents: nil)
            return FileHandle(forWritingAtPath: path)
        }
        handle = open(jsonPath)
        hexHandle = open(hexPath)
    }

    func log(direction: String, bytes: [UInt8], note: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let elapsed = Date().timeIntervalSince(start)
        let hex = Packet.hex(bytes)
        let arrow = direction == "out" ? "→" : "←"
        var line = String(format: "[%8.3f] %@ %@", elapsed, arrow, Packet.hex(bytes.prefix(24)))
        if bytes.count > 24 { line += " …" }
        if let note { line += "   \(note)" }
        print(line)
        if let handle {
            let json = "{\"t\":\(String(format: "%.3f", elapsed)),\"dir\":\"\(direction)\",\"hex\":\"\(hex)\"}\n"
            handle.write(json.data(using: .utf8)!)
        }
        if let hexHandle, direction == "in" {
            hexHandle.write("\(hex)\n".data(using: .utf8)!)
        }
    }

    func close() {
        try? handle?.close()
        try? hexHandle?.close()
    }
}

enum ProbeCommands {
    static func describe(_ response: Response) -> String {
        switch response {
        case .status(let s):
            return "status: battery \(s.batteryPercent)% linked=\(s.isMouseLinked) charging=\(s.isCharging) quick=\(s.isQuickCharging) critical=\(s.isBatteryCritical) endurance=\(s.isEnduranceMode)"
        case .deviceInformation(let d):
            return
                "device info: fw \(d.firmwareVersion) mouse-rf \(d.rfMouseFirmwareVersion) dongle-rf \(d.rfDongleFirmwareVersion) profile \(d.currentProfile) rate \(d.pollingRate?.label ?? "?\(d.rawReportRate)") dpi \(d.dpi.values) active \(d.dpi.activeIndex) lod \(d.liftOffDistance) endurance=\(d.isEnduranceMode) motion=\(d.isMotionDetection)"
        case .buttonMap(let m):
            return "button map: " + m.functionCodes.prefix(10).map(String.init).joined(separator: " ")
        case .buttonEvent(let e):
            return "button event: \(e.kind)"
        case .rfLink(let r):
            return "rf link: \(r.isLinked ? "linked" : "not linked")"
        case .ack(let family, let sub, let failed, let code):
            return String(format: "ack %02x %02x%@", family, sub, failed ? " FAILED code \(code)" : "")
        case .unknown:
            return "unknown"
        }
    }

    static func describe(_ bytes: [UInt8]) -> String {
        describe(ResponseParser.parse(bytes))
    }

    // MARK: list

    static func list() {
        let interfaces = HIDEnumerator.list()
        if interfaces.isEmpty {
            print("no Dell 413c:302d/302e HID interfaces found")
            return
        }
        print("VID:PID    usagePage usage  in  out  product")
        for iface in interfaces {
            let pairs = iface.usagePairs.map { String(format: "%04x/%d", $0.page, $0.usage) }.joined(separator: ",")
            print(
                String(
                    format: "%04x:%04x  %04x      %-5d  %-3d %-4d %@  [pairs %@]",
                    iface.info.vendorID, iface.info.productID, iface.primaryUsagePage, iface.primaryUsage,
                    iface.info.maxInputReportSize ?? 0, iface.info.maxOutputReportSize ?? 0,
                    iface.info.product ?? "?", pairs))
        }
        let config = interfaces.filter { $0.primaryUsagePage == DeviceMatching.vendorUsagePage }
        print("\nconfiguration interface: \(config.isEmpty ? "NOT FOUND" : "found (\(config.count))")")
        print("input monitoring: \(InputMonitoringPermission.check())")
    }

    // MARK: device helpers

    static func ensurePermission() throws {
        switch InputMonitoringPermission.check() {
        case .granted: return
        case .unknown:
            print("requesting Input Monitoring access (macOS prompt)…")
            if !InputMonitoringPermission.request() {
                print("access not confirmed yet; trying anyway")
            }
        case .denied:
            throw ProbeError.permission
        }
    }

    /// Opens the configuration interface and waits for the device. Reports are logged through
    /// `recorder` until the returned task is cancelled.
    static func openDevice(recorder: Recorder, logUnsolicited: Bool = true) async throws -> (MouseDevice, Task<Int, Never>) {
        try ensurePermission()
        let device = MouseDevice(transport: IOKitHIDTransport(), policy: .passive)
        let events = await device.events()
        let logger = Task { () -> Int in
            var count = 0
            for await event in events {
                switch event {
                case .attached(let info):
                    print("attached: \(info.product ?? "?") \(String(format: "%04x:%04x", info.vendorID, info.productID))")
                case .detached:
                    print("detached")
                case .report(let bytes, let response):
                    count += 1
                    if logUnsolicited {
                        recorder.log(direction: "in", bytes: bytes, note: describe(response))
                    }
                case .openFailed(let error):
                    print("open failed: \(error)")
                default:
                    break
                }
            }
            return count
        }
        try await device.start()
        do {
            try await device.waitForAttach(timeout: .seconds(3))
        } catch DeviceError.transport(.permissionDenied) {
            await device.stop()
            logger.cancel()
            throw ProbeError.permission
        } catch {
            await device.stop()
            logger.cancel()
            throw ProbeError.notAttached
        }
        return (device, logger)
    }

    // MARK: listen / record

    static func listen(_ options: ProbeOptions, jsonl: Bool) async throws {
        let recorder = Recorder(
            jsonPath: jsonl ? (options.positional.first ?? options.recordPath) : options.recordPath,
            hexPath: jsonl ? nil : options.outPath)
        defer { recorder.close() }
        let (device, logger) = try await openDevice(recorder: recorder)
        print("listening for \(options.seconds) s… (press the DPI button, move the mouse, switch it off/on)")
        try await Task.sleep(for: .seconds(options.seconds))
        await device.stop()
        logger.cancel()
        let count = await logger.value
        print("done: \(count) reports")
    }

    // MARK: status / info / buttons / rflink

    static func query(_ command: Command, options: ProbeOptions) async throws {
        let recorder = Recorder(jsonPath: options.recordPath, hexPath: options.outPath)
        defer { recorder.close() }
        let (device, logger) = try await openDevice(recorder: recorder)
        let productID = await device.info?.productID ?? ProtocolConstants.dongleProductID
        for step in command.steps(productID: productID) {
            recorder.log(direction: "out", bytes: step.packet.bytes)
        }
        var failure: Error?
        do {
            _ = try await device.run(command)
        } catch {
            failure = error
        }
        // Give late replies a moment to show up in the log.
        try await Task.sleep(for: .milliseconds(options.waitMilliseconds))
        await device.stop()
        logger.cancel()
        if let failure { throw failure }
    }

    // MARK: send / script

    static func send(_ options: ProbeOptions) async throws {
        guard let packet = Packet(hexString: options.positional.joined(separator: " ")) else {
            throw ProbeError.usage("send <hex bytes…> [--wait ms] [--out file] [--record file.jsonl] [--i-know] [--dry-run]")
        }
        try await sendPackets([.packet(packet)], options: options)
    }

    enum ScriptLine {
        case packet(Packet)
        case sleep(Int)
    }

    static func parseScript(_ text: String) throws -> [ScriptLine] {
        var lines: [ScriptLine] = []
        for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            if line.isEmpty { continue }
            if line.hasPrefix("sleep") {
                let ms = Int(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) ?? 0
                lines.append(.sleep(ms))
            } else if let packet = Packet(hexString: line) {
                lines.append(.packet(packet))
            } else {
                throw ProbeError.usage("script line \(number + 1) is neither hex nor `sleep <ms>`: \(line)")
            }
        }
        return lines
    }

    static func script(_ options: ProbeOptions) async throws {
        guard let path = options.positional.first else {
            throw ProbeError.usage("script <file> [--wait ms] [--record file.jsonl] [--i-know] [--dry-run]")
        }
        let text = try String(contentsOfFile: path, encoding: .utf8)
        try await sendPackets(try parseScript(text), options: options)
    }

    static func sendPackets(_ lines: [ScriptLine], options: ProbeOptions) async throws {
        for case .packet(let packet) in lines {
            switch PacketGuard.check(packet) {
            case .allowed: break
            case .denied(let reason):
                if !options.iKnow { throw ProbeError.refused(reason) }
                print("warning: \(reason) — sending because --i-know was given")
            case .forbidden(let reason):
                throw ProbeError.forbidden(reason)
            }
        }
        if options.dryRun {
            for line in lines {
                switch line {
                case .packet(let packet): print("would send: \(packet.shortHex(minimum: 16))")
                case .sleep(let ms): print("would sleep \(ms) ms")
                }
            }
            return
        }
        let recorder = Recorder(jsonPath: options.recordPath, hexPath: options.outPath)
        defer { recorder.close() }
        let (device, logger) = try await openDevice(recorder: recorder)
        var failure: Error?
        do {
            for line in lines {
                switch line {
                case .packet(let packet):
                    recorder.log(direction: "out", bytes: packet.bytes)
                    _ = try await device.send(packet)
                    try await Task.sleep(for: .milliseconds(options.waitMilliseconds))
                case .sleep(let ms):
                    try await Task.sleep(for: .milliseconds(ms))
                }
            }
        } catch {
            failure = error
        }
        await device.stop()
        logger.cancel()
        if let failure { throw failure }
    }

    // MARK: keys

    /// Prints the reports of the mouse's own keyboard interface, to see what a remapped button sends.
    /// Report ID 1: `01 <modifiers> 00 <usage 1…6>`; report ID 2: consumer control.
    static func keys(_ options: ProbeOptions) async throws {
        try ensurePermission()
        let recorder = Recorder(jsonPath: options.recordPath ?? options.positional.first, hexPath: options.outPath)
        defer { recorder.close() }
        let transport = IOKitHIDTransport(matching: DeviceMatching.keyboardInterface(), reportSize: 16)
        try await transport.start()
        print("watching the mouse's keyboard interface for \(options.seconds) s… press the remapped button")
        let events = transport.events
        let collector = Task { () -> Int in
            var count = 0
            var last: [UInt8: [UInt8]] = [:]
            for await event in events {
                switch event {
                case .inputReport(let bytes):
                    // The interface repeats its idle report about 40 times a second; log changes only.
                    let id = bytes.first ?? 0
                    if last[id] == bytes { continue }
                    if last[id] == nil, bytes.dropFirst().allSatisfy({ $0 == 0 }) { last[id] = bytes; continue }
                    last[id] = bytes
                    count += 1
                    var note = "report id \(bytes.first ?? 0)"
                    if bytes.first == 1, bytes.count >= 4 {
                        let usages = bytes[3...].filter { $0 != 0 }.map { HIDKeyboardUsage.name(for: $0) }
                        note = String(format: "keyboard modifiers=0x%02x keys=%@", bytes[1], usages.isEmpty ? "(none)" : usages.joined(separator: "+"))
                    }
                    if bytes.first == 2, bytes.count >= 3 {
                        // Consumer control collection: one 16-bit usage, little-endian. 0 = released.
                        let usage = UInt16(bytes[1]) | UInt16(bytes[2]) << 8
                        let name = MediaKey.allCases.first { $0.usage == usage }?.label ?? (usage == 0 ? "(none)" : "?")
                        note = String(format: "consumer usage=0x%04x %@", usage, name)
                    }
                    recorder.log(direction: "in", bytes: bytes, note: note)
                case .openFailed(_, let error):
                    print("open failed: \(error)")
                default:
                    break
                }
            }
            return count
        }
        try await Task.sleep(for: .seconds(options.seconds))
        await transport.stop()
        collector.cancel()
        print("done: \(await collector.value) changed reports")
    }

    // MARK: pollrate

    static func pollrate(_ options: ProbeOptions) async throws {
        try ensurePermission()
        let transport = IOKitHIDTransport(matching: DeviceMatching.pointerInterface())
        try await transport.start()
        print("move the mouse continuously for \(options.seconds) s…")
        let events = transport.events
        let collector = Task { () -> [ContinuousClock.Instant] in
            var timestamps: [ContinuousClock.Instant] = []
            for await event in events {
                if case .inputReport = event {
                    timestamps.append(ContinuousClock.now)
                } else if case .openFailed(_, let error) = event {
                    print("open failed: \(error)")
                }
            }
            return timestamps
        }
        try await Task.sleep(for: .seconds(options.seconds))
        await transport.stop()
        collector.cancel()
        let timestamps = await collector.value
        guard timestamps.count > 10 else {
            print("only \(timestamps.count) reports; move the mouse while the command runs")
            return
        }
        var intervals: [Double] = []
        for index in 1..<timestamps.count {
            let delta = timestamps[index] - timestamps[index - 1]
            intervals.append(Double(delta.components.seconds) * 1000 + Double(delta.components.attoseconds) / 1e15)
        }
        intervals.sort()
        let median = intervals[intervals.count / 2]
        let p10 = intervals[intervals.count / 10]
        print(String(format: "%d reports, median interval %.2f ms (p10 %.2f ms) ≈ %.0f Hz", timestamps.count, median, p10, 1000 / median))
    }
}
