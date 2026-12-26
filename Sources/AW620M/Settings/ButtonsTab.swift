import AW620MKit
import SwiftUI

/// Everything one button can do, as tiles. The button is chosen on the drawing of the mouse, in the
/// menu at the top, or by pressing it.
struct ButtonsTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection
    @State private var testText = ""
    @State private var isConfirmingCopy = false

    private var button: ButtonID { selection.button }
    private var action: ButtonAction { state.draft.buttons[button] ?? .factoryDefault }

    var body: some View {
        PanelScroll {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Picker("Button", selection: $selection.button) {
                        ForEach(ButtonID.assignable, id: \.self) { Text($0.shortLabel).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                    if action != .factoryDefault {
                        Button("Reset to \(button.factoryFunction)") { set(.factoryDefault) }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.tint)
                    }
                }
                PanelNote("Pick a button on the mouse at the left, or press it. This works for the wheel and the side buttons while they have their factory function.")
            }
            PanelSection("Mouse") {
                tiles([.factoryDefault] + MouseFunction.allCases.map(ButtonAction.mouse) + [.dpiUp, .dpiDown, .sniper, .disabled])
                if action == .sniper {
                    PanelNote("Lowers the DPI for as long as the button is held.")
                }
            }
            PanelSection("Keyboard") {
                KeyCaptureField(key: recordedKey) { set(.keyboard($0)) }
                    .frame(height: 30)
                tiles(KeyPreset.all.map { .keyboard($0.key) })
            }
            PanelSection("Media") {
                tiles(MediaKey.allCases.map(ButtonAction.media))
            }
            PanelSection("Profiles") {
                tiles([.previousProfile, .cycleProfile])
                if state.draft.buttons.values.contains(.previousProfile) {
                    PanelNote("“Previous profile” is carried out by this app, so it works only while the app runs. “Next profile” is a function of the mouse itself.")
                }
                HStack(alignment: .top) {
                    PanelNote("Every profile has its own buttons. A button that switches profiles should do so in all of them; otherwise there is no way back.")
                    Button("Copy to all…") { isConfirmingCopy = true }
                        .disabled(state.hasUnappliedEdits)
                        .help(state.hasUnappliedEdits ? "Apply or revert your changes first" : "Give the other four profiles these buttons")
                }
            }
            PanelSection("Other") {
                tiles([.fn1, .fn2])
            }
            PanelSection("Try it") {
                TextField("Click here, then press a button with a keyboard key", text: $testText)
                    .textFieldStyle(.roundedBorder)
            }
        }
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

    private var recordedKey: KeyboardKey {
        if case .keyboard(let key) = action { key } else { KeyboardKey(usage: 0) }
    }

    private func set(_ action: ButtonAction) {
        if action == .factoryDefault, state.deviceSettings?.buttons[button] == nil {
            state.draft.buttons[button] = nil
        } else {
            state.draft.buttons[button] = action
        }
    }

    private func tiles(_ actions: [ButtonAction]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 6) {
            ForEach(actions, id: \.self) { option in
                ChoiceTile(isSelected: option == action, action: { set(option) }) {
                    HStack(spacing: 8) {
                        Image(systemName: option.symbol)
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        Text(option == .factoryDefault ? "Factory: \(button.factoryFunction)" : option.title(for: button))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if case .keyboard(let key) = option {
                            Text(HIDKeyboardUsage.describe(key)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .font(.callout)
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                }
            }
        }
    }
}
