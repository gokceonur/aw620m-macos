import Foundation
import Testing

@testable import AW620MKit

@Suite struct CommandEncodingTests {
    static let golden: [String: String] = {
        let url = Bundle.module.url(forResource: "golden-packets", withExtension: "json", subdirectory: "Fixtures")!
        let data = try! Data(contentsOf: url)
        var dict = try! JSONSerialization.jsonObject(with: data) as! [String: String]
        dict["_comment"] = nil
        return dict
    }()

    /// Every fixture key with the command that must produce it.
    static let cases: [(key: String, command: Command, productID: Int)] = [
        ("requestStatus", .requestStatus, 0x302D),
        ("requestRFLink", .requestRFLink, 0x302D),
        ("readDeviceInformation", .readDeviceInformation, 0x302D),
        ("readButtonMap", .readButtonMap, 0x302D),
        ("selectProfile(1)", .selectProfile(1), 0x302D),
        ("setPollingRate(hz500)", .setPollingRate(.hz500), 0x302D),
        ("setDPI([800,1600,3200,6400,12800] active 1)", .setDPI(DPIStages(values: [800, 1600, 3200, 6400, 12800], activeIndex: 1)), 0x302D),
        ("setDPI([26000,100,100,100,100] active 0)", .setDPI(DPIStages(values: [26000, 100, 100, 100, 100], activeIndex: 0)), 0x302D),
        ("setActiveDPIStage(3)", .setActiveDPIStage(3), 0x302D),
        ("setLiftOffDistance(2)", .setLiftOffDistance(2), 0x302D),
        ("setLighting(logo, color red 100 medium)", .setLighting(.logo, LightingSetting(effect: .color, colors: [.red], brightness: 100, tempo: .medium)), 0x302D),
        ("setLighting(side, breathing green 50 high)", .setLighting(.side, LightingSetting(effect: .breathing, colors: [.green], brightness: 50, tempo: .high)), 0x302D),
        ("setLighting(scrollWheel, off)", .setLighting(.scrollWheel, .off), 0x302D),
        ("setButton(side2, dpiUp)", .setButton(.side2, function: 66, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0), 0x302D),
        ("setButton(side1, mouse back)", .setButton(.side1, function: 64, repeatMode: 0, redefinedType: 0, key1: 4, key2: 0), 0x302D),
        ("writeMacroRow(slot 5 page 0, F13)", .writeMacroRow(slot: 5, page: 0, actions: ButtonAction.macroActions(for: KeyboardKey(usage: 0x68))), 0x302D),
        ("writeMacroRow(slot 4 page 0, volume up)", .writeMacroRow(slot: 4, page: 0, actions: ButtonAction.macroActions(for: MediaKey.volumeUp)), 0x302D),
        ("saveSettings", .saveSettings, 0x302D),
        ("saveLighting", .saveLighting, 0x302D),
        ("saveButton(slot 5)", .saveButton(slot: 5), 0x302D),
        ("saveButton(slot 0) wired 0x302E", .saveButton(slot: 0), 0x302E),
        ("resetDefaults", .resetDefaults, 0x302D),
    ]

    @Test(arguments: cases.map(\.key))
    func encodesGoldenBytes(key: String) throws {
        let entry = try #require(Self.cases.first { $0.key == key })
        let expected = try #require(Packet(hexString: Self.golden[key]!))
        let steps = entry.command.steps(productID: entry.productID)
        #expect(steps.count == 1)
        #expect(steps[0].packet == expected, "\(key): got \(steps[0].packet.shortHex(minimum: 16))")
        #expect(steps[0].replyMatcher != nil)
    }

    @Test func everyFixtureHasACase() {
        let covered = Set(Self.cases.map(\.key))
        for key in Self.golden.keys {
            #expect(covered.contains(key), "fixture \(key) has no test case")
        }
    }

    @Test func replyMatcherMatchesEcho() {
        let step = Command.setDPI(.factoryDefault).steps[0]
        #expect(step.replyMatcher!.matches(Packet(prefix: [0x40, 0x06]).bytes))
        #expect(!step.replyMatcher!.matches(Packet(prefix: [0x40, 0x04]).bytes))
        #expect(!step.replyMatcher!.matches(Packet(prefix: [0xC0, 0x06]).bytes))
    }

    @Test func buttonActionsBuildExpectedCommands() {
        #expect(ButtonAction.mouse(.forward).commands(for: .side2) == [.setButton(.side2, function: 64, repeatMode: 0, redefinedType: 0, key1: 5, key2: 0)])
        let keyboard = ButtonAction.keyboard(KeyboardKey(usage: 0x68, modifiers: [.leftShift])).commands(for: .side1)
        #expect(keyboard.count == 2)
        if case .writeMacroRow(let slot, let page, let actions) = keyboard[0] {
            #expect(slot == 4)
            #expect(page == 0)
            #expect(actions[1].bytes == [1, 0x02, 0x68, 0, 0, 0])
            #expect(actions[2].bytes == [1, 0, 0, 0, 0xFA, 0])
        } else {
            Issue.record("first command should write the macro row")
        }
        #expect(keyboard[1] == .setButton(.side1, function: 4, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0))
    }

    @Test func dpiNormalization() {
        #expect(DPIStages.normalize(50) == 100)
        #expect(DPIStages.normalize(26050) == 26000)
        #expect(DPIStages.normalize(1249) == 1200)
        #expect(DPIStages.normalize(1250) == 1300)
    }

    /// The DPI field gives every intermediate text to this function while the user types "1850".
    @Test func dpiFromTypedText() {
        #expect(DPIStages.value(fromTypedText: "1") == 100)
        #expect(DPIStages.value(fromTypedText: "18") == 100)
        #expect(DPIStages.value(fromTypedText: "185") == 200)
        #expect(DPIStages.value(fromTypedText: "1850") == 1900)
        #expect(DPIStages.value(fromTypedText: "1600") == 1600)
        #expect(DPIStages.value(fromTypedText: "1.600") == 1600)
        #expect(DPIStages.value(fromTypedText: " 1,600 dpi") == 1600)
        #expect(DPIStages.value(fromTypedText: "40000") == 26000)
        #expect(DPIStages.value(fromTypedText: "99999999999999999999999") == 26000)
        #expect(DPIStages.value(fromTypedText: "") == nil)
        #expect(DPIStages.value(fromTypedText: "abc") == nil)
    }
}
