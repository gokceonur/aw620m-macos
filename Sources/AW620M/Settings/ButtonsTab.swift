import AW620MKit
import SwiftUI

struct ButtonsTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var testText = ""
    @State private var isConfirmingCopy = false

    enum Category: String, CaseIterable, Identifiable {
        case factoryDefault = "Default"
        case disabled = "Disabled"
        case mouse = "Mouse"
        case dpi = "DPI"
        case sniper = "Sniper"
        case profile = "Profile"
        case fn = "Fn"
        case keyboard = "Keyboard key"
        case media = "Media key"

        var id: String { rawValue }

        static func of(_ action: ButtonAction) -> Category {
            switch action {
            case .factoryDefault: .factoryDefault
            case .disabled: .disabled
            case .mouse: .mouse
            case .dpiUp, .dpiDown: .dpi
            case .sniper: .sniper
            case .cycleProfile, .previousProfile: .profile
            case .fn1, .fn2: .fn
            case .keyboard: .keyboard
            case .media: .media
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
            case .media: .media(.playPause)
            }
        }
    }

    var body: some View {
        // The Apply row stays below the scrolling form, so it is visible without scrolling.
        VStack(spacing: 0) {
            form
            Divider()
            ApplyBar(state: state, coordinator: coordinator)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
        }
        .confirmationDialog(
            "Copy the button assignments of \(state.activeProfile.displayName) to the other four profiles?",
            isPresented: $isConfirmingCopy
        ) {
            Button("Copy to all profiles") { coordinator.copyButtonsToAllProfiles() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their own button assignments are replaced. Colors and DPI stay as they are. The mouse receives the buttons of a profile when you switch to it.")
        }
    }

    private var form: some View {
        Form {
            Section("Assignments") {
                ForEach(ButtonID.assignable, id: \.self) { button in
                    row(button)
                }
                Text("The left button cannot be reassigned. Keyboard keys and media keys are stored in the mouse as a macro; other functions map directly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if usesPreviousProfile {
                    Text("“Previous profile” is carried out by this app: the mouse reports the press and the app switches the profile. It works only while the app runs. “Next profile” is a function of the mouse itself.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("All profiles") {
                HStack {
                    Text("Each profile has its own button assignments. A button that switches the profile should do the same in every profile; otherwise a press can lead to a profile that has no button to switch back.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Copy to all profiles…") { isConfirmingCopy = true }
                        .disabled(state.hasUnappliedEdits)
                        .help(state.hasUnappliedEdits ? "Apply or revert your changes first" : "Give the other four profiles these button assignments")
                }
            }
            Section("Test area") {
                TextField("Click here, then press a remapped button", text: $testText)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .formStyle(.grouped)
    }

    private var usesPreviousProfile: Bool {
        state.draft.buttons.values.contains(.previousProfile)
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
        case .cycleProfile, .previousProfile:
            Picker("", selection: Binding(
                get: { current == .cycleProfile ? 0 : 1 },
                set: { setAction($0 == 0 ? .cycleProfile : .previousProfile, for: button) }
            )) {
                Text("Next profile").tag(0)
                Text("Previous profile").tag(1)
            }
            .labelsHidden()
            .frame(width: 140)
        case .media(let key):
            Picker("", selection: Binding(
                get: { key },
                set: { setAction(.media($0), for: button) }
            )) {
                ForEach(MediaKey.allCases, id: \.self) { Text($0.label).tag($0) }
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
