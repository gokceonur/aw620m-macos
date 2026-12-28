import AW620MKit
import SwiftUI

/// Everything one button can do, in four groups. The button is chosen on the drawing of the mouse,
/// with the arrows at the top, or by pressing it.
struct ButtonsTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection
    @State private var category = ButtonCategory.mouse
    @State private var testText = ""
    @State private var isConfirmingCopy = false

    private var button: ButtonID { selection.button }
    private var action: ButtonAction? { state.action(of: button) }

    var body: some View {
        PanelScroll {
            VStack(alignment: .leading, spacing: Space.medium) {
                header
                SegmentBar("Kind of action", selection: $category, options: ButtonCategory.allCases.map { ($0, $0.rawValue) })
            }
            switch category {
            case .mouse: mouse
            case .keyboard: keyboard
            case .media: media
            case .profiles: profiles
            }
        }
        // Opens the group that holds the current action of the button.
        .onAppear { category = ButtonCategory(action) }
        .onChange(of: button) { category = ButtonCategory(action) }
        .confirmationDialog(
            "Copy the buttons of \(state.activeProfile.displayName) to the other four profiles?",
            isPresented: $isConfirmingCopy
        ) {
            Button("Copy to all profiles") { coordinator.copyButtonsToAllProfiles() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their own button assignments are replaced. Colors and DPI stay as they are. The mouse receives the buttons of a profile when you switch to it.")
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.medium) {
                Image(systemName: state.actionSymbol(of: button))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.tint)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 42, height: 42)
                    .background(ControlSurface(cornerRadius: Radius.tile))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(button.shortLabel).font(.panelTitle)
                    HStack(spacing: 6) {
                        Text(currentTitle).foregroundStyle(.secondary)
                        if case .keyboard(let key) = action, KeyPreset.name(of: key) != nil { KeyCaps(key) }
                    }
                    .font(.label)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                HStack(spacing: Space.tight) {
                    Button("Previous button", systemImage: "chevron.left") { step(-1) }
                    Button("Next button", systemImage: "chevron.right") { step(1) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.icon)
                Menu {
                    Button("Reset This Button") { set(.factoryDefault) }
                        .disabled(action == .factoryDefault)
                    Button("Reset All Buttons") {
                        coordinator.edit(isWhole: true) { draft in ButtonID.assignable.forEach { draft.buttons[$0] = .factoryDefault } }
                    }
                    Divider()
                    Button("Copy All Buttons to Every Profile…") { isConfirmingCopy = true }
                        .disabled(state.hasUnappliedEdits)
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.icon)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Button actions")
            }
            if action == nil {
                PanelNote("Another program put a macro on this button. This app cannot read it. Pick an action to replace it.")
            }
        }
    }

    private var currentTitle: String {
        action == .factoryDefault ? "\(button.factoryFunction) · factory setting" : state.actionTitle(of: button)
    }

    private func step(_ offset: Int) {
        // In the order of the labels around the drawing: down the left side, then down the right.
        let order: [ButtonID] = [.side2, .side1, .right, .wheel, .dpiUp, .dpiDown]
        let index = order.firstIndex(of: button) ?? 0
        selection.button = order[(index + offset + order.count) % order.count]
    }

    // MARK: Groups

    private var mouse: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                tiles([.factoryDefault] + MouseFunction.allCases.map(ButtonAction.mouse) + [.dpiUp, .dpiDown, .sniper, .disabled, .fn1, .fn2])
                if action == .sniper { PanelNote("Lowers the DPI for as long as the button is held.") }
            }
            PanelNote("Tip: press the wheel or a side button to select it here. This works while the button has its factory function.")
        }
    }

    private var keyboard: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                KeyCaptureField(key: recordedKey) { set(.keyboard($0)) }
                    .frame(height: 38)
                TextField("Click here, then press the button to test it", text: $testText)
                    .textFieldStyle(.plain)
                    .font(.label)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(ControlSurface(cornerRadius: Radius.field))
            }
            ForEach(KeyPreset.groups) { group in
                PanelSection(group.title) { tiles(group.presets.map { .keyboard($0.key) }) }
            }
        }
    }

    private var media: some View {
        tiles(MediaKey.allCases.map(ButtonAction.media))
    }

    private var profiles: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                tiles([.previousProfile, .cycleProfile])
                PanelNote("“Next profile” is a function of the mouse itself. “Previous profile” is carried out by this app, so it works only while the app runs.")
            }
            PanelSection("In every profile") {
                PanelNote("Each profile has its own buttons. A button that switches profiles should do so in all of them, otherwise there is no way back.")
                Button("Copy buttons to all profiles…") { isConfirmingCopy = true }
                    .buttonStyle(.quiet)
                    .disabled(state.hasUnappliedEdits)
                if state.hasUnappliedEdits { PanelNote("Apply or revert your changes first.") }
            }
        }
    }

    // MARK: Actions

    private var recordedKey: KeyboardKey {
        if case .keyboard(let key) = action { key } else { KeyboardKey(usage: 0) }
    }

    private func set(_ action: ButtonAction) {
        coordinator.edit { $0.buttons[button] = action }
    }

    private func tiles(_ actions: [ButtonAction]) -> some View {
        TileGrid {
            ForEach(actions, id: \.self) { option in
                ChoiceTile(isSelected: option == action, action: { set(option) }) {
                    HStack(spacing: Space.small) {
                        Image(systemName: option.symbol)
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        Text(option == .factoryDefault ? "Factory: \(button.factoryFunction)" : option.title(for: button))
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)
                        Spacer(minLength: 0)
                        if case .keyboard(let key) = option, HIDKeyboardUsage.describe(key) != option.title(for: button) { KeyCaps(key) }
                    }
                    .font(.label)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                }
            }
        }
    }
}
