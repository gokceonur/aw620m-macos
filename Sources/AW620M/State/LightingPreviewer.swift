import AW620MKit
import Foundation

/// Shows light on the mouse while it is being edited, without saving it: at most one write per zone
/// and 100 ms. It remembers what it wrote, because the mouse cannot report its light.
@MainActor
final class LightingPreviewer {
    private let device: MouseDevice
    /// One task per zone, so that a change of three zones at once does not cancel two of them.
    private var tasks: [LightingZone: Task<Void, Never>] = [:]
    /// The light that the app last wrote, as far as it knows.
    private(set) var shown: [LightingZone: LightingSetting] = [:]
    var onFailure: ((any Error) -> Void)?

    init(device: MouseDevice) {
        self.device = device
    }

    func show(_ setting: LightingSetting, on zone: LightingZone) {
        tasks[zone]?.cancel()
        tasks[zone] = Task { [weak self, device] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            do {
                try await device.previewLighting(zone, setting)
                self?.shown[zone] = setting
            } catch let error as DeviceError where error.meansMouseIsAway {
                // Written when the mouse is back, see `DeviceCoordinator.showDraftLighting`.
            } catch {
                self?.onFailure?(error)
            }
        }
    }

    /// Another command wrote these zones.
    func didWrite(_ lighting: [LightingZone: LightingSetting]) {
        shown.merge(lighting) { _, new in new }
    }

    func cancel() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
    }

    /// After a factory reset nothing is known about the light.
    func forget() {
        cancel()
        shown.removeAll()
    }
}
