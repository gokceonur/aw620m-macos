import AW620MKit
import SwiftUI

struct LightingTab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection

    private static let labelWidth: CGFloat = 82

    /// The setting the controls show: the selected zone, or the logo while all zones are edited.
    private var current: LightingSetting {
        state.draft.lighting[selection.zones[0]] ?? .factoryDefault
    }

    /// Changes one property in every selected zone and leaves the rest of each zone alone.
    private func update(_ change: (inout LightingSetting) -> Void) {
        coordinator.edit { draft in
            for zone in selection.zones {
                var setting = draft.lighting[zone] ?? .factoryDefault
                change(&setting)
                draft.lighting[zone] = setting
            }
        }
    }

    var body: some View {
        PanelScroll {
            VStack(alignment: .leading, spacing: Space.small) {
                SegmentBar("Zone", selection: $selection.zone, options: [(nil, "All zones"), (.logo, "Logo"), (.side, "Side"), (.scrollWheel, "Wheel")])
                if selection.zone == nil, Set(state.draft.lighting.values).count > 1 {
                    HStack(alignment: .firstTextBaseline) {
                        PanelNote("The zones differ. The controls show the logo, and a change goes to all three.")
                        Spacer(minLength: Space.small)
                        Button("Match the logo") {
                            let logo = current; update { $0 = logo }
                        }.buttonStyle(.text).font(.note)
                    }
                }
            }
            PanelSection("Effect") {
                EffectGrid(current: current, isAnimating: selection.isWindowVisible) { effect in
                    update {
                        $0.effect = effect
                        // Coming from "off" with the light at 0 would stay dark.
                        if effect != .off, $0.brightness == 0 { $0.brightness = 100 }
                        // An effect that needs a color must not start with black.
                        let starters: [RGB] = [.alienwareBlue, .white]
                        while $0.colors.count < effect.colorCount { $0.colors.append(starters[$0.colors.count]) }
                    }
                }
            }
            if current.effect.colorCount > 0 {
                PanelSection(current.effect.colorCount > 1 ? "Colors" : "Color") {
                    ForEach(0..<current.effect.colorCount, id: \.self) { index in
                        ColorRow(color: index < current.colors.count ? current.colors[index] : .black) { color in
                            update {
                                while $0.colors.count <= index { $0.colors.append(.black) }
                                $0.colors[index] = color
                            }
                        }
                    }
                }
            }
            if current.effect != .off {
                VStack(spacing: 14) {
                    HStack(spacing: 0) {
                        Text("Brightness").frame(width: Self.labelWidth, alignment: .leading)
                        Slider(
                            value: Binding(get: { Double(current.brightness) }, set: { value in update { $0.brightness = Int((value / 5).rounded()) * 5 } }),
                            in: 0...100
                        )
                        .accessibilityLabel("Brightness")
                        .accessibilityValue("\(current.brightness) percent")
                        Text("\(current.brightness)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                    if current.effect.usesTempo {
                        HStack(spacing: 0) {
                            Text("Speed").frame(width: Self.labelWidth, alignment: .leading)
                            SegmentBar(
                                "Speed",
                                selection: Binding(get: { current.tempo }, set: { value in update { $0.tempo = value } }),
                                options: LightingTempo.allCases.map { ($0, $0.label) }
                            )
                        }
                    }
                }
            }
            LookSection(state: state, coordinator: coordinator)
        }
    }
}

/// The eight effects, each shown with the light it makes in the current colors.
private struct EffectGrid: View {
    let current: LightingSetting
    let isAnimating: Bool
    let select: (LightingEffect) -> Void

    private static let order: [LightingEffect] = [.color, .breathing, .pulse, .morphing, .spectrum, .colorWave, .staticDefaultBlue, .off]

    var body: some View {
        TileGrid(columns: 4) {
            ForEach(Self.order, id: \.self) { effect in
                ChoiceTile(isSelected: current.effect == effect, action: { select(effect) }) {
                    VStack(spacing: 7) {
                        LightStrip(setting: sample(effect), isAnimating: isAnimating)
                            .frame(height: 10)
                            .padding(.horizontal, 12)
                        Text(effect.shortLabel)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                }
                .accessibilityLabel(effect.label)
            }
        }
    }

    private func sample(_ effect: LightingEffect) -> LightingSetting {
        var colors = current.colors.filter { $0 != .black }
        if colors.isEmpty { colors = [.alienwareBlue] }
        if colors.count == 1 { colors.append(.white) }
        return LightingSetting(effect: effect, colors: colors, brightness: 100, tempo: current.tempo)
    }
}

private extension LightingEffect {
    var shortLabel: String {
        switch self {
        case .color: "Static"
        case .staticDefaultBlue: "Stock blue"
        case .colorWave: "Wave"
        default: label
        }
    }
}

/// A short bar of light that runs an effect.
private struct LightStrip: View {
    let setting: LightingSetting
    let isAnimating: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isAnimating || reduceMotion || !setting.effect.isAnimated)) { timeline in
            Canvas { context, size in
                let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
                context.fill(shape, with: .color(.primary.opacity(0.12)))
                guard setting.effect != .off else { return }
                // Standing still, every effect shows a moment that tells it apart from the others.
                let time = reduceMotion ? LightingAnimation.period(of: setting.effect, tempo: setting.tempo) * 0.35 : timeline.date.timeIntervalSinceReferenceDate
                let colors = stride(from: 0.0, through: 1, by: 0.25).map { position -> Color in
                    let light = LightingAnimation.sample(setting, at: time, position: position)
                    return Color(red: light.red, green: light.green, blue: light.blue).opacity(light.intensity)
                }
                context.fill(shape, with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Ready colors, a hex field and the system color picker for one color.
private struct ColorRow: View {
    let color: RGB
    let onChange: (RGB) -> Void
    @State private var hex = ""
    @FocusState private var isHexFocused: Bool

    /// Colors that an RGB LED shows clean. Pastels look white on it.
    private static let swatches: [(name: String, color: RGB)] = [
        ("Red", RGB(hex: 0xFF1414)), ("Orange", RGB(hex: 0xFF6A00)), ("Yellow", RGB(hex: 0xFFC800)),
        ("Green", RGB(hex: 0x1EE05A)), ("Cyan", RGB(hex: 0x00E0D0)), ("Alienware blue", .alienwareBlue),
        ("Blue", RGB(hex: 0x1E50FF)), ("Magenta", RGB(hex: 0xFF1E96)), ("White", .white),
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.swatches, id: \.name) { swatch in
                Button {
                    onChange(swatch.color)
                } label: {
                    Circle()
                        .fill(Color(swatch.color))
                        .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
                        .frame(width: 19, height: 19)
                        .padding(2.5)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: 1.5).opacity(swatch.color == color ? 1 : 0))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(swatch.name)
                .accessibilityLabel(swatch.name)
                .accessibilityAddTraits(swatch.color == color ? .isSelected : [])
            }
            Spacer(minLength: 0)
            TextField("Hex", text: $hex)
                .textFieldStyle(.plain)
                .font(.caption.monospaced())
                .multilineTextAlignment(.center)
                .frame(width: 58)
                .padding(.vertical, 5)
                .fieldSurface(isFocused: isHexFocused)
                .focused($isHexFocused)
                .onSubmit(commit)
                .onChange(of: isHexFocused) { _, focused in if !focused { commit() } }
                .accessibilityLabel("Hex color")
            ColorPicker(
                "Custom color",
                selection: Binding(
                    get: { Color(color) },
                    set: { if let rgb = RGB($0), rgb != color { onChange(rgb) } }
                ), supportsOpacity: false
            )
            .labelsHidden()
        }
        .onAppear { hex = color.hexString }
        .onChange(of: color) { _, new in hex = new.hexString }
    }

    /// A valid code changes the color; anything else goes back to the current one.
    private func commit() {
        if let parsed = RGB(hexString: hex), parsed != color {
            onChange(parsed)
        } else {
            hex = color.hexString
        }
    }
}

/// Ready combinations of light, and the ones that the user saved.
private struct LookSection: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var renamed: LightingLook?
    @State private var newName = ""

    private var saved: [LightingLook] { state.preferences.savedLooks }

    /// True when the draft shows a light that no tile holds yet.
    private var canSave: Bool { !(LightingLook.ready + saved).contains { $0.lighting == state.draft.lighting } }

    var body: some View {
        PanelSection("Looks") {
            TileGrid(columns: 3) {
                ForEach(LightingLook.ready, content: tile)
                ForEach(saved) { look in
                    tile(look)
                        .contextMenu {
                            Button("Rename…") {
                                newName = look.name; renamed = look
                            }
                            Button("Delete", role: .destructive) { delete(look) }
                        }
                        .accessibilityAction(named: "Delete") { delete(look) }
                }
                SaveLookTile(isEnabled: canSave) {
                    let look = LightingLook(name: LightingLook.freeName(among: saved), lighting: state.draft.lighting)
                    coordinator.updatePreferences { $0.savedLooks.append(look) }
                }
            }
            PanelNote(
                saved.isEmpty
                    ? "The mouse shows every change at once. Apply stores it in the profile."
                    : "The mouse shows every change at once. Right-click one of your looks to rename or delete it.")
        }
        .alert("Rename this look", isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { look in
            TextField("Name", text: $newName)
            Button("Rename") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                coordinator.updatePreferences { preferences in
                    for index in preferences.savedLooks.indices where preferences.savedLooks[index].id == look.id { preferences.savedLooks[index].name = name }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func tile(_ look: LightingLook) -> some View {
        ChoiceTile(isSelected: look.lighting == state.draft.lighting, action: { coordinator.edit(isWhole: true) { $0.lighting = look.lighting } }) {
            HStack(spacing: Space.small) {
                ProfileSwatch(lighting: look.lighting, diameter: 13)
                Text(look.name).font(.label).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.small)
            .frame(height: 36)
        }
        .help(look.name)
    }

    private func delete(_ look: LightingLook) {
        coordinator.updatePreferences { $0.savedLooks.removeAll { $0.id == look.id } }
    }
}

private struct SaveLookTile: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Save look", systemImage: "plus")
                .font(.label)
                .foregroundStyle(isEnabled ? .primary : .tertiary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .overlay(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(.primary.opacity(isEnabled ? 0.28 : 0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(isEnabled ? "Keeps the light of all three zones as a look" : "This light is already one of the looks")
    }
}
