import AW620MKit
import Foundation

/// Shows light on the mouse while it is being edited, without saving it: at most one write per zone
/// and 100 ms. It remembers what it wrote, because the mouse cannot report its light.
@MainActor
final class LightingPreviewer {
    private let device: MouseDevice
    /// The waiting before a write, one task per zone, so that a change of three zones at once does not
    /// cancel two of them.
    private var waiting: [LightingZone: Task<Void, Never>] = [:]
    /// The light that the app last wrote, as far as it knows.
    private(set) var shown: [LightingZone: LightingSetting] = [:]
    /// Called after every write; the error is nil when it worked.
    var onResult: (((any Error)?) -> Void)?

    init(device: MouseDevice) {
        self.device = device
    }

    func show(_ setting: LightingSetting, on zone: LightingZone) {
        waiting[zone]?.cancel()
        waiting[zone] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, !Task.isCancelled else { return }
            // From here on the write cannot be cancelled: the packet may be on its way already.
            self.waiting[zone] = nil
            do {
                try await self.device.previewLighting(zone, setting)
                self.shown[zone] = setting
                self.onResult?(nil)
            } catch let error as DeviceError where error.meansMouseIsAway {
                // Written when the mouse is back, see `DeviceCoordinator.showDraftLighting`.
            } catch {
                self.onResult?(error)
            }
        }
    }

    /// Another command wrote these zones.
    func didWrite(_ lighting: [LightingZone: LightingSetting]) {
        shown.merge(lighting) { _, new in new }
    }

    func cancel() {
        for task in waiting.values { task.cancel() }
        waiting.removeAll()
    }

    /// After a factory reset nothing is known about the light.
    func forget() {
        cancel()
        shown.removeAll()
    }
}
