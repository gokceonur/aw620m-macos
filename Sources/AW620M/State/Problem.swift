import AW620MKit
import Foundation
import os

enum Log {
    static let subsystem = "com.gokce.aw620m"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let mouse = Logger(subsystem: subsystem, category: "mouse")
}

/// Something that went wrong, in words for the person in front of the screen. The technical text
/// goes to the log.
struct Problem: Equatable {
    /// What did not happen.
    let title: String
    /// Why, and what helps.
    let advice: String
    /// What the app was doing. A later success of the same kind takes the message away.
    var activity: Activity?
}

extension Problem {
    /// What the app was doing when an error came up.
    enum Activity {
        case readingMouse, applying, switchingProfile, selectingStage, showingLight, resetting, saving

        var failure: String {
            switch self {
            case .readingMouse: "The mouse could not be read"
            case .applying: "Your changes are not on the mouse yet"
            case .switchingProfile: "The profile did not change"
            case .selectingStage: "The DPI stage did not change"
            case .showingLight: "The mouse does not show this light"
            case .resetting: "The mouse was not reset"
            case .saving: "The app could not save its files"
            }
        }
    }

    init(_ error: any Error, while activity: Activity) {
        self.init(title: activity.failure, advice: Problem.advice(for: error), activity: activity)
    }

    private static func advice(for error: any Error) -> String {
        switch error {
        case DeviceError.mouseAsleep: "It is asleep or out of range. Move it, then try again."
        case DeviceError.notAttached, DeviceError.transport(.notAttached): "It is not connected. Check the dongle or the cable."
        case DeviceError.timeout: "It did not answer. Bring it closer to the dongle and try again."
        case DeviceError.transport(.permissionDenied): "macOS does not allow access. Turn on Input Monitoring for this app."
        case DeviceError.transport(.exclusiveAccess): "Another app is using the mouse. Quit it, then try again."
        case DeviceError.transport: "The connection was interrupted. Unplug the dongle, plug it in again and try again."
        case DeviceError.deviceRejected(_, let code): "The mouse refused the change (code \(code))."
        case DeviceError.badReply: "The mouse sent an answer that this app does not understand."
        default: error.localizedDescription
        }
    }
}

extension DeviceError {
    /// True when the mouse is simply away. The connection state already says so; a read in the
    /// background that fails for this reason is not a problem.
    var meansMouseIsAway: Bool {
        switch self {
        case .mouseAsleep, .notAttached, .transport(.notAttached): true
        default: false
        }
    }
}
