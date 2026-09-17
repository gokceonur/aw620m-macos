import AW620MKit
import SwiftUI

struct DPITab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator

    var body: some View {
        Form {
            Section("DPI stages") {
                ForEach(0..<DPIStages.count, id: \.self) { index in
                    stageRow(index)
                }
                Picker("Active stage", selection: $state.draft.dpi.activeIndex) {
                    ForEach(0..<DPIStages.count, id: \.self) { index in
                        Text("Stage \(index + 1)").tag(index)
                    }
                }
                .onChange(of: state.draft.dpi.activeIndex) { _, newValue in
                    // The active stage is RAM-like: write it through immediately.
                    if state.deviceSettings?.dpi.activeIndex != newValue {
                        Task { await coordinator.selectDPIStage(newValue) }
                    }
                }
            }
            Section("Polling rate") {
                Picker("Report rate", selection: $state.draft.pollingRate) {
                    ForEach(PollingRate.allCases, id: \.self) { rate in
                        Text(rate.label).tag(rate)
                    }
                }
                .pickerStyle(.segmented)
                Text("The AW620M offers 1000, 500, 333 and 250 Hz.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                ApplyBar(state: state, coordinator: coordinator)
            }
        }
        .formStyle(.grouped)
        .disabled(state.deviceSettings == nil && !state.isDemo && state.isLinked)
    }

    static func position(forDPI dpi: Int) -> Double {
        let low = Double(DPIStages.range.lowerBound), high = Double(DPIStages.range.upperBound)
        return log(Double(dpi) / low) / log(high / low)
    }

    static func dpi(forPosition position: Double) -> Int {
        let low = Double(DPIStages.range.lowerBound), high = Double(DPIStages.range.upperBound)
        return DPIStages.normalize(Int((low * pow(high / low, min(max(position, 0), 1))).rounded()))
    }

    private func stageRow(_ index: Int) -> some View {
        HStack {
            Text("Stage \(index + 1)")
                .frame(width: 60, alignment: .leading)
            // Logarithmic travel: half of the slider covers 100…1600, where most people work.
            // The slider snaps to the nearest 100, like the text field next to it.
            Slider(
                value: Binding(
                    get: { DPITab.position(forDPI: state.draft.dpi.values[index]) },
                    set: { state.draft.dpi.values[index] = DPITab.dpi(forPosition: $0) }
                ),
                in: 0...1
            )
            DPIField(value: Binding(
                get: { state.draft.dpi.values[index] },
                set: { state.draft.dpi.values[index] = $0 }
            ))
            if state.draft.dpi.activeIndex == index {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.tint)
                    .help("Active stage")
            } else {
                Image(systemName: "circle")
                    .foregroundStyle(.quaternary)
            }
        }
    }
}

/// Text field for one DPI stage.
///
/// The field keeps the characters the user typed and never rewrites them while it has the focus.
/// A `TextField(value:format:)` rounded and reformatted after every key press, so typing "1850"
/// ended as 26,000. Here the draft follows the typed text at once, as the nearest valid value, so
/// the slider and the Apply button react while the user types. Return, Tab or a click into another
/// field commits: only then the field shows the valid value.
struct DPIField: View {
    @Binding var value: Int
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("DPI", text: $text)
            .focused($isFocused)
            .frame(width: 70)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .help("Type a value and press Return. It is rounded to the nearest \(DPIStages.step) between \(DPIStages.range.lowerBound) and \(DPIStages.range.upperBound).")
            .onAppear { text = String(value) }
            .onChange(of: text) { _, typed in
                // Runs for typed text and for text that this view set itself; the second case
                // parses to the current value and changes nothing.
                guard let parsed = DPIStages.value(fromTypedText: typed), parsed != value else { return }
                value = parsed
            }
            .onChange(of: value) { _, newValue in
                // The slider, Revert or a profile switch changed the value. Text that already means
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
