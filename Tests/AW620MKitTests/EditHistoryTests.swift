import Foundation
import Testing

@testable import AW620MKit

@Suite struct EditHistoryTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let base = MouseSettings.factoryDefault

    private func edited(_ settings: MouseSettings, _ change: (inout MouseSettings) -> Void) -> MouseSettings {
        var copy = settings
        change(&copy)
        return copy
    }

    @Test func undoAndRedoGoBackAndForth() {
        var history = EditHistory()
        let red = edited(base) { $0.lighting[.logo] = LightingSetting(effect: .color, colors: [.red]) }
        let slow = edited(red) { $0.pollingRate = .hz250 }
        history.record(from: base, to: red, at: start)
        history.record(from: red, to: slow, at: start + 5)
        #expect(history.undo(slow) == red)
        #expect(history.undo(red) == base)
        #expect(history.undo(base) == nil)
        #expect(history.redo(base) == red)
        #expect(history.redo(red) == slow)
        #expect(!history.canRedo)
    }

    @Test func aDragIsOneStep() {
        var history = EditHistory()
        var current = base
        for (index, value) in [900, 1000, 1100, 1200].enumerated() {
            let next = edited(current) { $0.dpi.values[0] = value }
            history.record(from: current, to: next, at: start + Double(index) * 0.1)
            current = next
        }
        #expect(history.undoSteps.count == 1)
        #expect(history.undo(current)?.dpi.values[0] == base.dpi.values[0])
    }

    @Test func aPauseOrAnotherFieldStartsANewStep() {
        var history = EditHistory()
        let first = edited(base) { $0.dpi.values[0] = 900 }
        let second = edited(first) { $0.dpi.values[0] = 1000 }
        let third = edited(second) { $0.dpi.values[1] = 2000 }
        history.record(from: base, to: first, at: start)
        history.record(from: first, to: second, at: start + 2)
        history.record(from: second, to: third, at: start + 2.1)
        #expect(history.undoSteps.count == 3)
    }

    @Test func aNewEditDropsWhatCouldBeRedone() {
        var history = EditHistory()
        let first = edited(base) { $0.pollingRate = .hz500 }
        history.record(from: base, to: first, at: start)
        _ = history.undo(first)
        history.record(from: base, to: edited(base) { $0.pollingRate = .hz333 }, at: start + 5)
        #expect(!history.canRedo)
    }

    @Test func undoLeavesOtherValuesAlone() {
        var history = EditHistory()
        let after = edited(base) { $0.buttons[.side1] = .media(.mute) }
        history.record(from: base, to: after, at: start)
        // The DPI button of the mouse was pressed after the edit.
        let now = edited(after) { $0.dpi.activeIndex = 4 }
        let undone = history.undo(now)
        #expect(undone?.dpi.activeIndex == 4)
        // The button had no assignment before, and has none again.
        #expect(undone?.buttons[.side1] == nil)
    }

    @Test func theActiveStageIsNotAnEdit() {
        var history = EditHistory()
        history.record(from: base, to: edited(base) { $0.dpi.activeIndex = 3 }, at: start)
        #expect(!history.canUndo)
    }

    @Test func theNumberOfStepsIsLimited() {
        var history = EditHistory()
        var current = base
        for index in 0..<(EditHistory.maximumSteps + 20) {
            let next = edited(current) { $0.pollingRate = index.isMultiple(of: 2) ? .hz500 : .hz250 }
            history.record(from: current, to: next, at: start + Double(index) * 10)
            current = next
        }
        #expect(history.undoSteps.count == EditHistory.maximumSteps)
    }
}
