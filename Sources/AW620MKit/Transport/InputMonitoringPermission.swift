import Foundation
import IOKit.hid

/// macOS Input Monitoring (TCC `ListenEvent`) access for opening the HID interface.
public enum InputMonitoringPermission {
    public enum Status: Sendable, Equatable {
        case granted
        case denied
        /// Never asked; the first `IOHIDDeviceOpen` will show the system prompt.
        case unknown
    }

    public static func check() -> Status {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: .granted
        case kIOHIDAccessTypeDenied: .denied
        default: .unknown
        }
    }

    /// Shows the system prompt if the status is unknown. Returns the new access state.
    @discardableResult
    public static func request() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Deep link to System Settings → Privacy & Security → Input Monitoring.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
}
