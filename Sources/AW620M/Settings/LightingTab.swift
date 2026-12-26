import AW620MKit
import SwiftUI

struct LightingTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection

    private static let labelWidth: CGFloat = 82

    /// The setting the controls show: the selected zone, or the logo while all zones are edited.
    private var current: LightingSetting {
        state.draft.lighting[selection.zones[0]] ?? .factoryDefault
    }

    /// Changes one property in every selected zone and leaves the rest of each zone alone.
    private func update(_ change: (inout LightingSetting) -> Void) {
        for zone in selection.zones {
            var setting = state.draft.lighting[zone] ?? .factoryDefault
            change(&setting)
            guard setting != state.draft.lighting[zone] else { continue }
            state.draft.lighting[zone] = setting
            coordinator.previewLighting(zone, setting)
        }
    }

    var body: some View {
        PanelScroll {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Zone", selection: $selection.zone) {
                    Text("All zones").tag(LightingZone?.none)
                    ForEach(LightingZone.allCases, id: \.self) { zone in
                        Text(zone.label).tag(LightingZone?.some(zone))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if selection.zone == nil, Set(state.draft.lighting.values).count > 1 {
                    PanelNote("The zones differ. The controls show the logo; a change here goes to all three.")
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
                        Text("\(current.brightness)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 48, alignment: .trailing)
                    }
                    if current.effect.usesTempo {
                        HStack(spacing: 0) {
                            Text("Speed").frame(width: Self.labelWidth, alignment: .leading)
                            Picker("Speed", selection: Binding(get: { current.tempo }, set: { value in update { $0.tempo = value } })) {
                                ForEach(LightingTempo.allCases, id: \.self) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }
                    }
                }
            }
            PanelSection("Looks") {
                LookGrid(current: state.draft.lighting) { look in
                    for zone in LightingZone.allCases {
                        guard let setting = look.lighting[zone], setting != state.draft.lighting[zone] else { continue }
                        state.draft.lighting[zone] = setting
                        coordinator.previewLighting(zone, setting)
                    }
                }
                PanelNote("The mouse shows every change at once. Apply stores it in the profile; Revert brings the old look back.")
            }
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Self.order, id: \.self) { effect in
                ChoiceTile(isSelected: current.effect == effect, action: { select(effect) }) {
                    VStack(spacing: 7) {
                        LightStrip(setting: sample(effect), isAnimating: isAnimating)
                            .frame(height: 10)
                            .padding(.horizontal, 12)
                        Text(effect.shortLabel)
                            .font(.caption)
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isAnimating || !setting.effect.isAnimated)) { timeline in
            Canvas { context, size in
                let shape = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
                context.fill(shape, with: .color(.primary.opacity(0.12)))
                guard setting.effect != .off else { return }
                let time = timeline.date.timeIntervalSinceReferenceDate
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
                Button { onChange(swatch.color) } label: {
                    Circle()
                        .fill(Color(swatch.color))
                        .overlay(Circle().strokeBorder(.primary.opacity(0.15)))
                        .frame(width: 18, height: 18)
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
                .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(isHexFocused ? 0.1 : 0.055)))
                .focused($isHexFocused)
                .onSubmit(commit)
                .onChange(of: isHexFocused) { _, focused in if !focused { commit() } }
                .accessibilityLabel("Hex color")
            ColorPicker("Custom color", selection: Binding(
                get: { Color(color) },
                set: { if let rgb = RGB($0), rgb != color { onChange(rgb) } }
            ), supportsOpacity: false)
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

/// A ready combination for all three zones.
struct LightingLook: Identifiable {
    let name: String
    let lighting: [LightingZone: LightingSetting]

    var id: String { name }

    init(_ name: String, logo: LightingSetting, side: LightingSetting, wheel: LightingSetting) {
        self.name = name
        lighting = [.logo: logo, .side: side, .scrollWheel: wheel]
    }

    static let all: [LightingLook] = {
        func still(_ hex: UInt32, _ brightness: Int = 100) -> LightingSetting {
            LightingSetting(effect: .color, colors: [RGB(hex: hex)], brightness: brightness)
        }
        func morph(_ a: UInt32, _ b: UInt32) -> LightingSetting {
            LightingSetting(effect: .morphing, colors: [RGB(hex: a), RGB(hex: b)], brightness: 100, tempo: .low)
        }
        let wave = LightingSetting(effect: .colorWave, brightness: 100, tempo: .low)
        return [
            LightingLook("Ember", logo: morph(0xFF2A00, 0xFF8C00), side: morph(0xFF8C00, 0xFF2A00), wheel: still(0xFF5A00)),
            LightingLook("Aurora", logo: morph(0x00E08C, 0x00B0F0), side: morph(0x00B0F0, 0x00E08C), wheel: still(0x00E0B4)),
            LightingLook("Arcade", logo: still(0xFF1E96), side: still(0x00D2FF), wheel: still(0xFF1E96)),
            LightingLook("Prism", logo: wave, side: wave, wheel: wave),
            LightingLook("Paper", logo: still(0xFFFFFF, 35), side: still(0xFFFFFF, 20), wheel: still(0xFFFFFF, 20)),
            LightingLook("Night", logo: still(0xFF1400, 15), side: .off, wheel: .off),
        ]
    }()
}

private struct LookGrid: View {
    let current: [LightingZone: LightingSetting]
    let select: (LightingLook) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(LightingLook.all) { look in
                ChoiceTile(isSelected: look.lighting == current, action: { select(look) }) {
                    HStack(spacing: 8) {
                        ProfileSwatch(lighting: look.lighting, diameter: 13)
                        Text(look.name).font(.callout)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                }
            }
        }
    }
}
