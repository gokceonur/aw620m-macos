import AW620MKit
import SwiftUI

struct DPITab: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        PanelScroll {
            PanelSection("DPI stages") {
                HStack(alignment: .bottom, spacing: Space.small) {
                    DPIScaleLabels()
                    ForEach(0..<DPIStages.count, id: \.self) { index in
                        stage(index)
                    }
                }
                PanelNote("Drag a bar, type a value, or use the arrow keys. The DPI buttons of the mouse move through the stages. Click a number to use that stage now.")
            } accessory: {
                if !state.draft.dpi.isAscending {
                    Button("Sort") { coordinator.edit { $0.dpi = $0.dpi.sorted() } }
                        .buttonStyle(.text)
                        .help("Puts the stages in order, so that “DPI up” always gets faster")
                }
            }
            PanelSection("Polling rate") {
                SegmentBar(
                    "Polling rate",
                    selection: Binding(get: { state.draft.pollingRate }, set: { rate in coordinator.edit { $0.pollingRate = rate } }),
                    options: PollingRate.allCases.map { ($0, $0.label) }
                )
                PanelNote("A report every \(state.draft.pollingRate.intervalMilliseconds) ms. A lower rate uses less battery.")
            }
        }
    }

    private func stage(_ index: Int) -> some View {
        let isActive = state.draft.dpi.activeIndex == index
        let value = Binding(
            get: { state.draft.dpi.values[index] },
            set: { dpi in coordinator.edit { $0.dpi.values[index] = dpi } }
        )
        return VStack(spacing: Space.small) {
            DPIField(value: value)
                .accessibilityLabel("DPI of stage \(index + 1)")
            DPIFader(value: value, stage: index + 1, isActive: isActive)
                .frame(height: DPIScale.height)
            Button {
                Task { await coordinator.selectDPIStage(index) }
            } label: {
                StageBadge(number: index + 1, isActive: isActive)
            }
            .buttonStyle(.plain)
            .help(isActive ? "Active stage" : "Use stage \(index + 1) now")
            .accessibilityLabel("Use stage \(index + 1)")
            .accessibilityAddTraits(isActive ? .isSelected : [])
        }
        .frame(maxWidth: .infinity)
    }
}

/// Position on the fader ↔ DPI. Logarithmic: every doubling takes the same travel, which is how the
/// speed of a pointer feels. Half of the travel covers 100…1600, where most people work.
enum DPIScale {
    static let height: CGFloat = 236
    static let marks = [26000, 6400, 1600, 400, 100]
    private static let low = Double(DPIStages.range.lowerBound), high = Double(DPIStages.range.upperBound)

    static func position(forDPI dpi: Int) -> Double {
        log(Double(max(dpi, DPIStages.range.lowerBound)) / low) / log(high / low)
    }

    /// The value for a place on the bar. Fast stages move in larger steps: a drag cannot hit a single
    /// hundred up there, and nobody means 17,300. Typing still sets any value.
    static func dpi(forPosition position: Double) -> Int {
        let raw = low * pow(high / low, min(max(position, 0), 1))
        let step: Double = raw < 4000 ? 100 : raw < 10000 ? 200 : 500
        return DPIStages.normalize(Int((raw / step).rounded() * step))
    }
}

private struct DPIScaleLabels: View {
    private static let width: CGFloat = 26

    var body: some View {
        ZStack {
            ForEach(DPIScale.marks, id: \.self) { mark in
                Text(mark >= 1000 ? "\((Double(mark) / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))))k" : "\(mark)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: Self.width, alignment: .trailing)
                    .position(x: Self.width / 2, y: DPIScale.height * (1 - DPIScale.position(forDPI: mark)))
            }
        }
        .frame(width: Self.width, height: DPIScale.height)
        // The badge row below the faders.
        .padding(.bottom, StageBadge.size + Space.small)
        .accessibilityHidden(true)
    }
}

private struct StageBadge: View {
    static let size: CGFloat = 26
    let number: Int
    let isActive: Bool
    @Environment(\.lightAccent) private var accent
    @State private var isHovered = false

    var body: some View {
        Text("\(number)")
            .font(.callout.weight(.semibold).monospacedDigit())
            .foregroundStyle(isActive ? Color(accent.readableText) : .secondary)
            .frame(width: Self.size, height: Self.size)
            .background(Circle().fill(isActive ? AnyShapeStyle(Color(accent)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.14 : 0.06))))
            .contentShape(Circle())
            .onHover { isHovered = $0 }
            .motion(Motion.standard, value: isActive)
    }
}

/// A vertical bar whose height is the DPI of one stage. Dragging anywhere on it sets the value; the
/// arrow keys change it by 100, with Shift by 500.
private struct DPIFader: View {
    @Binding var value: Int
    let stage: Int
    let isActive: Bool
    @Environment(\.lightAccent) private var accent
    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let level = max(12, height * DPIScale.position(forDPI: value))
            let shape = RoundedRectangle(cornerRadius: Radius.tile, style: .continuous)
            ZStack(alignment: .bottom) {
                ControlSurface(isHovered: isHovered)
                marks(height: height)
                shape
                    .fill(fill)
                    .frame(height: level)
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(isActive ? Color(accent.readableText).opacity(0.55) : .primary.opacity(0.55))
                            .frame(width: isDragging ? 24 : 16, height: 2.5)
                            .padding(.top, 5)
                    }
                    // A drag follows the pointer; every other change glides.
                    .motion(isDragging ? .linear(duration: 0.03) : Motion.standard, value: level)
            }
            .overlay { if isFocused { shape.strokeBorder(Color(accent), lineWidth: 2) } }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        let dpi = DPIScale.dpi(forPosition: 1 - drag.location.y / height)
                        if dpi != value { value = dpi }
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: isDragging)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            let step = press.modifiers.contains(.shift) ? 5 : 1
            change(by: press.key == .upArrow ? step : -step)
            return .handled
        }
        // For VoiceOver it is a slider, with steps of 100.
        .accessibilityRepresentation {
            Slider(
                value: Binding(get: { Double(value) }, set: { value = DPIStages.normalize(Int($0)) }),
                in: Double(DPIStages.range.lowerBound)...Double(DPIStages.range.upperBound), step: Double(DPIStages.step)
            ) { Text("Stage \(stage)") }
            .accessibilityValue("\(value) DPI")
        }
    }

    private var fill: AnyShapeStyle {
        guard isActive else { return AnyShapeStyle(.primary.opacity(isHovered ? 0.3 : 0.23)) }
        return AnyShapeStyle(LinearGradient(colors: [Color(accent), Color(accent).opacity(0.72)], startPoint: .top, endPoint: .bottom))
    }

    /// Short lines at the values that the scale names.
    private func marks(height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            ForEach(DPIScale.marks.dropFirst().dropLast(), id: \.self) { mark in
                Rectangle()
                    .fill(.primary.opacity(0.12))
                    .frame(height: 1)
                    .padding(.horizontal, 10)
                    .offset(y: -height * DPIScale.position(forDPI: mark))
            }
        }
        .allowsHitTesting(false)
    }

    private func change(by steps: Int) {
        value = DPIStages.normalize(value + steps * DPIStages.step)
    }
}

/// Text field for one DPI stage.
///
/// The field keeps the characters the user typed and never rewrites them while it has the focus.
/// A `TextField(value:format:)` rounded and reformatted after every key press, so typing "1850"
/// ended as 26,000. Here the draft follows the typed text at once, as the nearest valid value, so
/// the bar and the Apply button react while the user types. Return, Tab or a click into another
/// field commits: only then the field shows the valid value.
struct DPIField: View {
    @Binding var value: Int
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("DPI", text: $text)
            .textFieldStyle(.plain)
            .font(.value)
            .multilineTextAlignment(.center)
            .padding(.vertical, 5)
            .fieldSurface(isFocused: isFocused)
            .focused($isFocused)
            .help(Text(verbatim: "Type a value and press Return. It is rounded to the nearest \(DPIStages.step) between \(DPIStages.range.lowerBound) and \(DPIStages.range.upperBound)."))
            .onAppear { text = String(value) }
            .onChange(of: text) { _, typed in
                // Runs for typed text and for text that this view set itself; the second case
                // parses to the current value and changes nothing.
                guard let parsed = DPIStages.value(fromTypedText: typed), parsed != value else { return }
                value = parsed
            }
            .onChange(of: value) { _, newValue in
                // The bar, Revert or a profile switch changed the value. Text that already means
                // this value stays as the user typed it.
                if DPIStages.value(fromTypedText: text) != newValue { text = String(newValue) }
            }
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
            .onSubmit(commit)
    }

    private func commit() {
        text = String(value)
    }
}

extension View {
    /// The box around a small text field.
    func fieldSurface(isFocused: Bool) -> some View {
        background(ControlSurface(cornerRadius: Radius.field, isSelected: isFocused))
    }
}
