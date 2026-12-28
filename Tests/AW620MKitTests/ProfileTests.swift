import Testing

@testable import AW620MKit

@Suite struct ProfileTests {
    @Test func libraryAlwaysHoldsFiveOrderedProfiles() {
        let library = ProfileLibrary(activeSlot: 9, profiles: [MouseProfile(slot: 4, name: "Four", settings: .factoryDefault)])
        #expect(library.profiles.map(\.slot) == [1, 2, 3, 4, 5])
        #expect(library.activeSlot == 1)
        #expect(library[4].name == "Four")
        #expect(library[4].settings.profileIndex == 4)
    }

    @Test func defaultNameAndTrimming() {
        var profile = MouseProfile.factoryDefault(slot: 2)
        #expect(profile.displayName == "Profile 2")
        profile.name = "  Work  "
        #expect(profile.displayName == "Work")
        profile.name = "   "
        #expect(profile.displayName == "Profile 2")
    }

    @Test func defaultProfilesHaveDistinctColors() {
        let colors = ProfileLibrary.factoryDefault.profiles.compactMap { $0.settings.lighting[.logo]?.colors.first }
        #expect(colors.count == 5)
        #expect(Set(colors).count == 5)
        #expect(colors.first == .alienwareBlue)
    }

    @Test func subscriptSetterKeepsSlotAndProfileIndex() {
        var library = ProfileLibrary.factoryDefault
        var copy = library[1]
        copy.name = "Copied"
        library[3] = copy
        #expect(library[3].slot == 3)
        #expect(library[3].settings.profileIndex == 3)
        #expect(library[3].name == "Copied")
    }

    /// Every (profile, button) pair owns one macro slot inside the table of 40.
    @Test func macroSlotsAreUniqueAndInRange() {
        var seen = Set<UInt8>()
        for profile in ProfileLibrary.slots {
            for button in ButtonAction.physicalButtons {
                let slot = ButtonAction.macroSlot(profile: profile, button: button)
                #expect((1...ButtonFunctionCode.macroSlotMax).contains(slot))
                #expect(seen.insert(slot).inserted, "slot \(slot) is used twice")
            }
        }
        #expect(seen.count == 35)
        // Profile 1 keeps the slots of the single-profile version for button IDs 1…5.
        #expect(ButtonAction.macroSlot(profile: 1, button: .side2) == 5)
        // Profile 0 cannot be selected and shares profile 1's slots.
        #expect(ButtonAction.macroSlot(profile: 0, button: .side1) == ButtonAction.macroSlot(profile: 1, button: .side1))
        #expect(ButtonAction.macroSlot(profile: 2, button: .side1) == 11)
    }

    @Test func keyboardCommandsUseTheProfileSlot() {
        let commands = ButtonAction.keyboard(KeyboardKey(usage: 0x68)).commands(for: .side1, profile: 2)
        if case .writeMacroRow(let slot, _, _) = commands[0] { #expect(slot == 11) } else { Issue.record("expected a macro row") }
        #expect(commands[1] == .setButton(.side1, function: 11, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0))
        #expect(ButtonAction.keyboard(KeyboardKey(usage: 0x68)).macroSlot(for: .side1, profile: 2) == 11)
        #expect(ButtonAction.dpiUp.macroSlot(for: .side1, profile: 2) == 0)
    }

    // MARK: DeviceSnapshot.merged

    private func snapshot(profile: Int, opaque: [ButtonID: UInt8]) -> DeviceSnapshot {
        let info = DeviceInformation.parse(FakeTransport.demoDeviceInformation(profile: UInt8(profile)))!
        let settings = MouseSettings(profileIndex: profile, dpi: info.dpi, pollingRate: .hz1000, lighting: [:], buttons: [.right: .factoryDefault])
        return DeviceSnapshot(information: info, settings: settings, opaqueFunctionCodes: opaque)
    }

    @Test func mergedTrustsStoredKeyOnlyInItsOwnSlot() {
        var stored = MouseSettings.factoryDefault
        stored.buttons[.side1] = .keyboard(KeyboardKey(usage: 0x68))
        stored.buttons[.side2] = .mouse(.middleClick)
        // Slot 11 belongs to (profile 2, side1); 64 is `redefinedKey`.
        let matching = snapshot(profile: 2, opaque: [.side1: 11, .side2: 64]).merged(with: stored, lightingIsOnMouse: true)
        #expect(matching.buttons[.side1] == stored.buttons[.side1])
        #expect(matching.buttons[.side2] == stored.buttons[.side2])
        #expect(matching.lighting == stored.lighting)
        // Slot 4 is profile 1's slot: on profile 2 the stored key is not what the mouse holds.
        let foreign = snapshot(profile: 2, opaque: [.side1: 4, .side2: 12]).merged(with: stored, lightingIsOnMouse: false)
        #expect(foreign.buttons[.side1] == nil)
        #expect(foreign.buttons[.side2] == nil)
        #expect(foreign.lighting.isEmpty)
        #expect(foreign.buttons[.right] == .factoryDefault)
    }

    @Test func adoptingDeviceValuesKeepsLightingAndName() {
        var stored = MouseProfile.factoryDefault(slot: 3).settings
        stored.buttons[.side1] = .dpiUp
        var device = MouseSettings(profileIndex: 3, dpi: DPIStages(values: [400, 800, 1200, 1600, 2000], activeIndex: 4), pollingRate: .hz250)
        device.buttons[.side1] = .factoryDefault
        let adopted = stored.adoptingDeviceValues(of: device)
        #expect(adopted.dpi == device.dpi)
        #expect(adopted.pollingRate == .hz250)
        #expect(adopted.buttons[.side1] == .factoryDefault)
        #expect(adopted.lighting == stored.lighting)
    }

    /// `08-asleep-info-and-write.jsonl`: the dongle's own `c0 00` block while the mouse sleeps.
    @Test func asleepInformationBlockIsNotAMouse() {
        let asleep = Packet(prefix: [0xC0, 0x00, 0x20, 0x00, 0x00, 0x03, 0x00, 0x00, 0x2D, 0x30]).bytes
        #expect(DeviceInformation.parse(asleep)?.isMousePresent == false)
        #expect(DeviceInformation.parse(FakeTransport.demoDeviceInformation())?.isMousePresent == true)
    }

    // MARK: Media keys and actions the app carries out

    @Test func mediaKeyUsesTheMacroSlotOfItsProfileAndButton() {
        let commands = ButtonAction.media(.playPause).commands(for: .side2, profile: 2)
        let slot = ButtonAction.macroSlot(profile: 2, button: .side2)
        #expect(commands.count == 2)
        if case .writeMacroRow(let rowSlot, 0, let actions) = commands[0] {
            #expect(rowSlot == slot)
            // Header, press of consumer usage 0x00CD, release with the 250 ms tail.
            #expect(
                actions.map(\.bytes) == [
                    [2, 0, 12, 0, 0, 0],
                    [2, 0xCD, 0x00, 0, 0, 0],
                    [2, 0, 0, 0, 0xFA, 0],
                ])
        } else {
            Issue.record("first command should write the macro row")
        }
        #expect(commands[1] == .setButton(.side2, function: slot, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0))
        #expect(ButtonAction.media(.playPause).macroSlot(for: .side2, profile: 2) == slot)
    }

    @Test func mediaUsagesFitTheConsumerReportOfTheMouse() {
        // The consumer collection of the mouse declares usages 0…0x2FF.
        for key in MediaKey.allCases {
            #expect((1...0x2FF).contains(Int(key.usage)))
        }
        #expect(Set(MediaKey.allCases.map(\.usage)).count == MediaKey.allCases.count)
    }

    @Test func previousProfileIsWrittenAsDisabledAndHandledByTheApp() {
        #expect(ButtonAction.previousProfile.isHandledByApp)
        #expect(!ButtonAction.cycleProfile.isHandledByApp)
        #expect(
            ButtonAction.previousProfile.commands(for: .dpiDown, profile: 3) == [
                .setButton(.dpiDown, function: ButtonFunctionCode.disabled, repeatMode: 0, redefinedType: 0, key1: 0, key2: 0)
            ])
        #expect(ButtonAction.previousProfile.macroSlot(for: .dpiDown, profile: 3) == 0)
    }

    @Test func mergeTrustsStoredActionsTheMouseCannotReport() throws {
        let info = try #require(DeviceInformation.parse(FakeTransport.demoDeviceInformation()))
        var onMouse = MouseSettings(profileIndex: 2)
        onMouse.buttons = [.dpiDown: .disabled, .wheel: .disabled]
        let slot = ButtonAction.macroSlot(profile: 2, button: .side1)
        let snapshot = DeviceSnapshot(information: info, settings: onMouse, opaqueFunctionCodes: [.side1: slot, .side2: 40])
        var stored = MouseSettings(profileIndex: 2)
        stored.buttons = [
            .dpiDown: .previousProfile, // the mouse says "disabled": trusted
            .wheel: .disabled, // really disabled
            .side1: .media(.volumeUp), // points at the app's slot: trusted
            .side2: .media(.volumeDown), // points at a foreign slot: left out, written again
        ]
        let merged = snapshot.merged(with: stored, lightingIsOnMouse: false)
        #expect(merged.buttons[.dpiDown] == .previousProfile)
        #expect(merged.buttons[.wheel] == .disabled)
        #expect(merged.buttons[.side1] == .media(.volumeUp))
        #expect(merged.buttons[.side2] == nil)
        // Without a stored action the button stays what the mouse reports.
        #expect(snapshot.merged(with: nil, lightingIsOnMouse: false).buttons[.dpiDown] == .disabled)
    }

    @Test func steppingThroughSlotsWrapsAround() {
        #expect(ProfileLibrary.slot(stepping: 1, by: -1) == 5)
        #expect(ProfileLibrary.slot(stepping: 5, by: 1) == 1)
        #expect(ProfileLibrary.slot(stepping: 3, by: -1) == 2)
        #expect(ProfileLibrary.slot(stepping: 2, by: -7) == 5)
        // Device profile 0 counts as slot 1.
        #expect(ProfileLibrary.slot(stepping: 0, by: -1) == 5)
    }

    @Test func firstContactCanKeepCopiedButtons() {
        var stored = MouseSettings(profileIndex: 4)
        stored.buttons = [.dpiDown: .previousProfile]
        var device = MouseSettings(profileIndex: 4)
        device.buttons = [.dpiDown: .dpiDown, .dpiUp: .dpiUp]
        let kept = stored.adoptingDeviceValues(of: device, keepingStoredButtons: true)
        #expect(kept.buttons == [.dpiDown: .previousProfile, .dpiUp: .dpiUp])
        let replaced = stored.adoptingDeviceValues(of: device)
        #expect(replaced.buttons == [.dpiDown: .dpiDown, .dpiUp: .dpiUp])
    }
}
