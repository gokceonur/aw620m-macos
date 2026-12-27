import AW620MKit
import Foundation
import OSLog

/// A text for bug reports. It leaves out the serial number, profile names and app names.
@MainActor
enum Diagnostics {
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return "Development build" }
        return "\(version) (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    static func report(_ state: DeviceState) -> String {
        let info = state.deviceInformation
        var lines = [
            "AW620M \(appVersion)\(state.isDemo ? ", demo" : "")",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Connection: \(state.connection), Input Monitoring: \(state.permission)",
            "Device: \(state.deviceInfo.map { String(format: "%04x:%04x", $0.vendorID, $0.productID) } ?? "none")",
            "Firmware: \(info?.firmwareVersion ?? "–"), mouse radio \(info?.rfMouseFirmwareVersion ?? "–"), dongle radio \(info?.rfDongleFirmwareVersion ?? "–")",
            "Slot: app \(state.library.activeSlot), mouse \(info.map { "\($0.currentProfile)" } ?? "–"), battery \(state.batteryPercent.map { "\($0)%" } ?? "–")",
            "Edits: \(state.draft.changedFields(from: state.library.active.settings).count), held for \(state.heldEdits.count) other profiles",
        ]
        if let problem = state.visibleProblem { lines.append("Problem: \(problem.title). \(problem.advice)") }
        let messages = logMessages()
        if !messages.isEmpty { lines += ["", "Last messages:"] + messages }
        return lines.joined(separator: "\n")
    }

    /// The last messages of this process.
    private static func logMessages() -> [String] {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
            let entries = try? store.getEntries(matching: NSPredicate(format: "subsystem == %@", Log.subsystem))
        else { return [] }
        return entries.compactMap { $0 as? OSLogEntryLog }.suffix(30).map {
            "\($0.date.formatted(date: .omitted, time: .standard)) \($0.category): \($0.composedMessage)"
        }
    }
}
