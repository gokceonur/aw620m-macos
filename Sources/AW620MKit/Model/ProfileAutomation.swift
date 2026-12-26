import Foundation

/// "While this app is in front, use this profile."
public struct ProfileRule: Sendable, Hashable, Codable, Identifiable {
    public var bundleIdentifier: String
    /// The app's name when the rule was made; shown when the app is not installed any more.
    public var appName: String
    public var slot: Int

    public var id: String { bundleIdentifier }

    public init(bundleIdentifier: String, appName: String, slot: Int) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.slot = slot
    }
}

/// Decides which profile should be active when another app comes to the front.
///
/// A plain value without timers or I/O, so that every sequence can be tested. The rules:
/// - An app with a rule gets its profile. The profile that was active before is remembered.
/// - An app without a rule brings the remembered profile back.
/// - A profile that the user picks always wins. It stays active until the user moves to another app
///   that has a rule, and it becomes the profile to come back to.
public struct ProfileAutomation: Sendable, Hashable {
    /// The slot to come back to while a rule holds the mouse; nil when no rule does.
    public private(set) var returnSlot: Int?
    /// The rule that chose the active profile.
    public private(set) var activeRule: ProfileRule?

    public init() {}

    /// Call when an app comes to the front. Returns the slot the mouse should be on.
    public mutating func appBecameActive(_ bundleIdentifier: String?, rules: [ProfileRule], currentSlot: Int) -> Int {
        guard let rule = rules.first(where: { $0.bundleIdentifier == bundleIdentifier }) else {
            let target = returnSlot ?? currentSlot
            reset()
            return target
        }
        if returnSlot == nil { returnSlot = currentSlot }
        activeRule = rule
        return rule.slot
    }

    /// Call when the user chose a profile, in the app or with a button of the mouse.
    public mutating func userSelectedProfile() {
        reset()
    }

    /// Forgets the remembered profile, for example when the automation is turned off.
    public mutating func reset() {
        returnSlot = nil
        activeRule = nil
    }
}
