import Foundation

/// One thing the user can change in a profile. Undo uses it to tell edits apart.
public enum SettingsField: Sendable, Hashable {
    case dpiStage(Int)
    case pollingRate
    case lighting(LightingZone)
    case button(ButtonID)
}

public extension MouseSettings {
    /// What differs between two versions of the same profile. The active DPI stage does not count:
    /// it is a choice that reaches the mouse at once, not an edit.
    func changedFields(from old: MouseSettings) -> Set<SettingsField> {
        var fields: Set<SettingsField> = []
        for stage in dpi.values.indices where dpi.values[stage] != old.dpi.values[stage] { fields.insert(.dpiStage(stage)) }
        if pollingRate != old.pollingRate { fields.insert(.pollingRate) }
        for zone in LightingZone.allCases where lighting[zone] != old.lighting[zone] { fields.insert(.lighting(zone)) }
        for button in ButtonID.allCases where buttons[button] != old.buttons[button] { fields.insert(.button(button)) }
        return fields
    }
}

/// Undo and redo for the edits of one profile.
///
/// A step keeps the settings before and after an edit. Undo takes back only what the step changed,
/// so a value that the mouse changed in the meantime survives.
public struct EditHistory: Sendable, Hashable {
    public struct Step: Sendable, Hashable {
        public var before: MouseSettings
        public var after: MouseSettings
        public var fields: Set<SettingsField>
    }

    public static let maximumSteps = 100
    /// Edits of the same fields closer together than this are one step: a slider sends a hundred
    /// values while it is dragged.
    public static let mergeInterval: TimeInterval = 0.7

    public private(set) var undoSteps: [Step] = []
    public private(set) var redoSteps: [Step] = []
    private var lastEdit: Date?

    public init() {}

    public var canUndo: Bool { !undoSteps.isEmpty }
    public var canRedo: Bool { !redoSteps.isEmpty }

    public mutating func record(from before: MouseSettings, to after: MouseSettings, at date: Date) {
        let fields = after.changedFields(from: before)
        guard !fields.isEmpty else { return }
        redoSteps.removeAll()
        if let lastEdit, let last = undoSteps.last, last.fields == fields, date.timeIntervalSince(lastEdit) < EditHistory.mergeInterval {
            undoSteps[undoSteps.count - 1].after = after
        } else {
            undoSteps.append(Step(before: before, after: after, fields: fields))
            if undoSteps.count > EditHistory.maximumSteps { undoSteps.removeFirst() }
        }
        lastEdit = date
    }

    /// The next edit starts a new step, however soon it comes.
    public mutating func endStep() {
        lastEdit = nil
    }

    /// The settings without the last edit, or nil when there is nothing to undo.
    public mutating func undo(_ current: MouseSettings) -> MouseSettings? {
        guard let step = undoSteps.popLast() else { return nil }
        redoSteps.append(step)
        lastEdit = nil
        return step.before.rebased(from: step.after, onto: current)
    }

    public mutating func redo(_ current: MouseSettings) -> MouseSettings? {
        guard let step = redoSteps.popLast() else { return nil }
        undoSteps.append(step)
        lastEdit = nil
        return step.after.rebased(from: step.before, onto: current)
    }

    public mutating func removeAll() {
        self = EditHistory()
    }
}

/// Edits that were not applied to a profile that is not active any more. They wait here until the
/// profile is active again.
public struct HeldEdits: Sendable, Hashable, Codable {
    /// The settings of the profile when the edits were made.
    public var base: MouseSettings
    public var draft: MouseSettings

    public init(base: MouseSettings, draft: MouseSettings) {
        self.base = base
        self.draft = draft
    }
}
