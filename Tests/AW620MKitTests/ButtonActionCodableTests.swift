import Foundation
import Testing

@testable import AW620MKit

@Suite struct ButtonActionCodableTests {
    static let samples: [ButtonAction] = [
        .factoryDefault, .disabled, .mouse(.back), .dpiUp, .dpiDown, .sniper, .cycleProfile, .fn1, .fn2,
        .keyboard(KeyboardKey(usage: 0x68, modifiers: [.leftCommand, .leftShift])),
        .previousProfile, .media(.playPause), .media(.volumeDown),
    ]

    @Test(arguments: samples)
    func roundTrips(action: ButtonAction) throws {
        let data = try JSONEncoder().encode(action)
        let decoded = try JSONDecoder().decode(ButtonAction.self, from: data)
        #expect(decoded == action)
    }

    @Test func usesTypeDiscriminator() throws {
        let data = try JSONEncoder().encode(ButtonAction.keyboard(KeyboardKey(usage: 4)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["type"] as? String == "keyboard")
        #expect(object["usage"] as? Int == 4)
    }

    @Test func mediaKeyIsStoredByName() throws {
        let data = try JSONEncoder().encode(ButtonAction.media(.nextTrack))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["type"] as? String == "media")
        #expect(object["media"] as? String == "nextTrack")
    }

    @Test func settingsRoundTrip() throws {
        var settings = MouseSettings.factoryDefault
        settings.buttons[.side2] = .keyboard(KeyboardKey(usage: 0x68))
        settings.lighting[.logo] = LightingSetting(effect: .breathing, colors: [.red], brightness: 40, tempo: .high)
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(MouseSettings.self, from: data)
        #expect(decoded == settings)
    }

    @Test func diffOnlyContainsChanges() {
        let old = MouseSettings.factoryDefault
        var new = old
        new.pollingRate = .hz500
        new.lighting[.side] = .off
        let diff = MouseSettings.diff(from: old, to: new)
        #expect(diff.dpi == nil)
        #expect(diff.pollingRate == .hz500)
        #expect(diff.lighting == [.side: .off])
        #expect(diff.buttons.isEmpty)
        #expect(MouseSettings.diff(from: old, to: old).isEmpty)
    }
}
