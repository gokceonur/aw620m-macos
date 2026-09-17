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
            // The value snaps to the nearest 100; the text field is the precise input.
            Slider(
                value: Binding(
                    get: { DPITab.position(forDPI: state.draft.dpi.values[index]) },
                    set: { state.draft.dpi.values[index] = DPITab.dpi(forPosition: $0) }
                ),
                in: 0...1
            )
            TextField(
                "DPI",
                value: Binding(
                    get: { state.draft.dpi.values[index] },
                    set: { state.draft.dpi.values[index] = DPIStages.normalize($0) }
                ),
                format: .number
            )
            .frame(width: 70)
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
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
