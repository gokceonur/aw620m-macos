import AW620MKit
import SwiftUI

struct DPITab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        PanelScroll {
            PanelSection("DPI stages") {
                HStack(alignment: .bottom, spacing: 8) {
                    DPIScaleLabels()
                    ForEach(0..<DPIStages.count, id: \.self) { index in
                        stage(index)
                    }
                }
                PanelNote("Drag a bar or type a value. The DPI buttons of the mouse move through the stages; click a number to use that stage now.")
            }
            PanelSection("Polling rate") {
                Picker("Polling rate", selection: $state.draft.pollingRate) {
                    ForEach(PollingRate.allCases, id: \.self) { rate in
                        Text(rate.label).tag(rate)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                PanelNote("The mouse reports its position every \(state.draft.pollingRate.intervalMilliseconds) ms. A lower rate uses less battery.")
            }
        }
    }

    private func stage(_ index: Int) -> some View {
        let isActive = state.draft.dpi.activeIndex == index
        let value = Binding(
            get: { state.draft.dpi.values[index] },
            set: { state.draft.dpi.values[index] = $0 }
        )
        return VStack(spacing: 8) {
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
            .accessibilityLabel("Stage \(index + 1)\(isActive ? ", active" : "")")
        }
        .frame(maxWidth: .infinity)
    }
}

/// Position on the fader ↔ DPI. Logarithmic: every doubling takes the same travel, which is how the
/// speed of a pointer feels. Half of the travel covers 100…1600, where most people work.
enum DPIScale {
    static let height: CGFloat = 230
    private static let low = Double(DPIStages.range.lowerBound), high = Double(DPIStages.range.upperBound)

    static func position(forDPI dpi: Int) -> Double {
        log(Double(max(dpi, DPIStages.range.lowerBound)) / low) / log(high / low)
    }

    static func dpi(forPosition position: Double) -> Int {
        DPIStages.normalize(Int((low * pow(high / low, min(max(position, 0), 1))).rounded()))
    }
}

private struct DPIScaleLabels: View {
    private static let width: CGFloat = 26
    private static let marks = [26000, 6400, 1600, 400, 100]

    var body: some View {
        ZStack {
            ForEach(Self.marks, id: \.self) { mark in
                Text(mark >= 1000 ? "\((Double(mark) / 1000).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))))k" : "\(mark)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: Self.width, alignment: .trailing)
                    .position(x: Self.width / 2, y: DPIScale.height * (1 - DPIScale.position(forDPI: mark)))
            }
        }
        .frame(width: Self.width, height: DPIScale.height)
        // The badge row below the faders.
        .padding(.bottom, StageBadge.size + 8)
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
    }
}

/// A vertical bar whose height is the DPI of one stage. Dragging anywhere on it sets the value.
private struct DPIFader: View {
    @Binding var value: Int
    let stage: Int
    let isActive: Bool
    @Environment(\.lightAccent) private var accent

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let level = max(10, height * DPIScale.position(forDPI: value))
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(.primary.opacity(0.055))
                UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8, bottomTrailingRadius: 8, topTrailingRadius: 8, style: .continuous)
                    .fill(isActive ? AnyShapeStyle(Color(accent)) : AnyShapeStyle(.primary.opacity(0.24)))
                    .frame(height: level)
                    .overlay(alignment: .top) {
                        Capsule()
                            .fill(isActive ? Color(accent.readableText).opacity(0.55) : .primary.opacity(0.5))
                            .frame(width: 16, height: 2)
                            .padding(.top, 4)
                    }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let dpi = DPIScale.dpi(forPosition: 1 - drag.location.y / height)
                if dpi != value { value = dpi }
            })
        }
        .accessibilityElement()
        .accessibilityLabel("Stage \(stage)")
        .accessibilityValue("\(value) DPI")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = DPIStages.normalize(value + DPIStages.step)
            case .decrement: value = DPIStages.normalize(value - DPIStages.step)
            @unknown default: break
            }
        }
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
            .font(.callout.weight(.medium).monospacedDigit())
            .multilineTextAlignment(.center)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(isFocused ? 0.1 : 0.055)))
            .focused($isFocused)
            .help("Type a value and press Return. It is rounded to the nearest \(DPIStages.step) between \(DPIStages.range.lowerBound) and \(DPIStages.range.upperBound).")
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
