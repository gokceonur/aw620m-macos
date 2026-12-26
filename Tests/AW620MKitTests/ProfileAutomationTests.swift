import AW620MKit
import Foundation
import Testing

@Suite struct ProfileAutomationTests {
    private let rules = [
        ProfileRule(bundleIdentifier: "com.game", appName: "Game", slot: 3),
        ProfileRule(bundleIdentifier: "com.editor", appName: "Editor", slot: 4),
    ]

    /// Follows the automation the way the app does: the mouse goes to the slot it returns.
    private struct Desk {
        var automation = ProfileAutomation()
        var slot: Int
        let rules: [ProfileRule]
        mutating func open(_ app: String?) { slot = automation.appBecameActive(app, rules: rules, currentSlot: slot) }
        mutating func pick(_ newSlot: Int) { slot = newSlot; automation.userSelectedProfile() }
    }

    @Test func switchesAndComesBack() {
        var desk = Desk(slot: 1, rules: rules)
        desk.open("com.game")
        #expect(desk.slot == 3)
        #expect(desk.automation.activeRule?.appName == "Game")
        desk.open("com.browser")
        #expect(desk.slot == 1)
        #expect(desk.automation.activeRule == nil)
    }

    @Test func appWithoutARuleChangesNothing() {
        var desk = Desk(slot: 2, rules: rules)
        desk.open("com.browser")
        desk.open(nil)
        #expect(desk.slot == 2)
    }

    @Test func goingThroughTwoRulesReturnsToTheFirstProfile() {
        var desk = Desk(slot: 1, rules: rules)
        desk.open("com.game")
        desk.open("com.editor")
        #expect(desk.slot == 4)
        desk.open("com.browser")
        #expect(desk.slot == 1)
    }

    @Test func aManualChoiceInsideARuleAppStays() {
        var desk = Desk(slot: 1, rules: rules)
        desk.open("com.game")
        desk.pick(5)
        desk.open("com.browser")
        #expect(desk.slot == 5)
        desk.open("com.game")
        #expect(desk.slot == 3)
        desk.open("com.browser")
        #expect(desk.slot == 5)
    }

    @Test func aRuleForTheActiveProfileStillReturns() {
        var desk = Desk(slot: 3, rules: rules)
        desk.open("com.game")
        desk.open("com.editor")
        desk.open("com.browser")
        #expect(desk.slot == 3)
    }

    @Test func preferencesKeepOneRulePerApp() {
        var preferences = AppPreferences()
        preferences.setRule(rules[0])
        preferences.setRule(rules[1])
        preferences.setRule(ProfileRule(bundleIdentifier: "com.game", appName: "Game", slot: 5))
        #expect(preferences.rules.map(\.slot) == [5, 4])
    }

    @Test func preferencesLoadFromAnOlderOrDamagedFile() throws {
        let empty = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
        #expect(empty == AppPreferences())
        let badSlot = #"{"rules":[{"bundleIdentifier":"a","appName":"A","slot":9},{"bundleIdentifier":"b","appName":"B","slot":2}]}"#
        #expect(try JSONDecoder().decode(AppPreferences.self, from: Data(badSlot.utf8)).rules.map(\.bundleIdentifier) == ["b"])
    }
}
