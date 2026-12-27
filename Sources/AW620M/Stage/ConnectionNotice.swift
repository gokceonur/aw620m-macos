import AW620MKit
import SwiftUI

/// Why the mouse cannot be used right now and the one thing that helps. The settings window and the
/// menu bar popover show the same notice.
struct ConnectionNotice {
    struct Action: Identifiable {
        let title: String
        var isMain = true
        let run: @MainActor () -> Void
        var id: String { title }
    }

    let symbol: String
    let title: String
    let message: String
    var isWaiting = false
    var actions: [Action] = []
}

extension DeviceCoordinator {
    /// Nil while everything works.
    var notice: ConnectionNotice? {
        let retry = ConnectionNotice.Action(title: "Try again") { [weak self] in Task { await self?.reconnect() } }
        switch state.connection {
        case .linked:
            return nil
        case .noDongle:
            return ConnectionNotice(
                symbol: "cable.connector", title: "No mouse found",
                message: "Plug in the AW620M dongle, or connect the mouse with its USB cable. The app notices it by itself.")
        case .waitingForStatus:
            return ConnectionNotice(symbol: "dot.radiowaves.left.and.right", title: "Looking for the mouse", message: "The dongle is connected.", isWaiting: true)
        case .dongleOnlyMouseOff:
            return ConnectionNotice(
                symbol: "moon.zzz.fill", title: "The mouse is asleep",
                message: "Move it or press a button. If nothing happens, check the switch on its underside and the battery.")
        case .permissionDenied:
            var actions = [ConnectionNotice.Action(title: "Relaunch", isMain: false) { [weak self] in self?.relaunch() }]
            if state.permission == .unknown {
                actions.insert(ConnectionNotice.Action(title: "Allow access…") { [weak self] in self?.requestAccess() }, at: 0)
            } else {
                actions.insert(ConnectionNotice.Action(title: "Open System Settings") { [weak self] in self?.openInputMonitoringSettings() }, at: 0)
            }
            return ConnectionNotice(
                symbol: "hand.raised.fill", title: "Allow Input Monitoring",
                message: "macOS treats the settings channel of the dongle like a keyboard. The app opens only that channel. It never reads what you type or where you point.",
                actions: actions)
        case .busyElsewhere:
            return ConnectionNotice(
                symbol: "lock.fill", title: "Another app is using the mouse",
                message: "Quit other tools for the AW620M, then try again.", actions: [retry])
        case .error:
            return ConnectionNotice(
                symbol: "exclamationmark.triangle.fill", title: "The mouse could not be opened",
                message: "Unplug the dongle, plug it in again and try once more.", actions: [retry])
        }
    }
}

/// Symbol, title, one sentence and at most two actions.
struct NoticeView: View {
    let notice: ConnectionNotice

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(.primary.opacity(0.09))
                if notice.isWaiting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: notice.symbol).font(.system(size: 15, weight: .medium))
                }
            }
            .frame(width: 36, height: 36)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(notice.message)
                    .font(.label)
                    // Not `.secondary`: on Liquid Glass that is too faint to read.
                    .foregroundStyle(.primary.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)
                if !notice.actions.isEmpty {
                    // Side by side in the window, below each other in the narrow popover.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.small) { actions }
                        VStack(alignment: .leading, spacing: Space.small) { actions }
                    }
                    .padding(.top, Space.small)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actions: some View {
        ForEach(notice.actions) { action in
            if action.isMain {
                Button(action.title, action: action.run).buttonStyle(.accent).fixedSize()
            } else {
                Button(action.title, action: action.run).buttonStyle(.quiet).fixedSize()
            }
        }
    }
}
