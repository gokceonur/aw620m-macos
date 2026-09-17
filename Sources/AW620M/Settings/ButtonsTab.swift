import AW620MKit
import SwiftUI

struct ButtonsTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var testText = ""

    enum Category: String, CaseIterable, Identifiable {
        case factoryDefault = "Default"
        case disabled = "Disabled"
        case mouse = "Mouse"
        case dpi = "DPI"
        case sniper = "Sniper"
        case profile = "Profile"
        case fn = "Fn"
        case keyboard = "Keyboard key"

        var id: String { rawValue }

        static func of(_ action: ButtonAction) -> Category {
            switch action {
            case .factoryDefault: .factoryDefault
            case .disabled: .disabled
            case .mouse: .mouse
            case .dpiUp, .dpiDown: .dpi
            case .sniper: .sniper
            case .cycleProfile: .profile
            case .fn1, .fn2: .fn
            case .keyboard: .keyboard
            }
        }

        var defaultAction: ButtonAction {
            switch self {
            case .factoryDefault: .factoryDefault
            case .disabled: .disabled
            case .mouse: .mouse(.middleClick)
            case .dpi: .dpiUp
            case .sniper: .sniper
            case .profile: .cycleProfile
            case .fn: .fn1
            case .keyboard: .keyboard(KeyboardKey(usage: 0x68))
            }
        }
    }

    var body: some View {
        Form {
            Section("Assignments") {
                ForEach(ButtonID.assignable, id: \.self) { button in
                    row(button)
                }
                Text("The left button cannot be reassigned. Keyboard keys are stored in the mouse as a macro; other functions map directly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Test area") {
                TextField("Click here, then press a remapped button", text: $testText)
                    .textFieldStyle(.roundedBorder)
            }
            Section {
                ApplyBar(state: state, coordinator: coordinator)
            }
        }
        .formStyle(.grouped)
    }

    private func action(for button: ButtonID) -> ButtonAction {
        state.draft.buttons[button] ?? .factoryDefault
    }

    private func setAction(_ action: ButtonAction, for button: ButtonID) {
        if action == .factoryDefault, state.deviceSettings?.buttons[button] == nil {
            state.draft.buttons[button] = nil
        } else {
            state.draft.buttons[button] = action
        }
    }

    @ViewBuilder
    private func row(_ button: ButtonID) -> some View {
        let current = action(for: button)
        HStack {
            Text(button.label)
                .frame(width: 170, alignment: .leading)
            Picker("", selection: Binding(
                get: { Category.of(current) },
                set: { category in setAction(category.defaultAction, for: button) }
            )) {
                ForEach(Category.allCases) { category in
                    Text(category.rawValue).tag(category)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            secondary(for: button, current: current)
            Spacer()
        }
    }

    @ViewBuilder
    private func secondary(for button: ButtonID, current: ButtonAction) -> some View {
        switch current {
        case .mouse(let function):
            Picker("", selection: Binding(
                get: { function },
                set: { setAction(.mouse($0), for: button) }
            )) {
                ForEach(MouseFunction.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .frame(width: 140)
        case .dpiUp, .dpiDown:
            Picker("", selection: Binding(
                get: { current == .dpiUp ? 0 : 1 },
                set: { setAction($0 == 0 ? .dpiUp : .dpiDown, for: button) }
            )) {
                Text("DPI up").tag(0)
                Text("DPI down").tag(1)
            }
            .labelsHidden()
            .frame(width: 140)
        case .fn1, .fn2:
            Picker("", selection: Binding(
                get: { current == .fn1 ? 1 : 2 },
                set: { setAction($0 == 1 ? .fn1 : .fn2, for: button) }
            )) {
                Text("Fn 1").tag(1)
                Text("Fn 2").tag(2)
            }
            .labelsHidden()
            .frame(width: 140)
        case .keyboard(let key):
            KeyCaptureField(key: key) { captured in
                setAction(.keyboard(captured), for: button)
            }
            .frame(width: 140, height: 22)
        default:
            EmptyView()
        }
    }
}
