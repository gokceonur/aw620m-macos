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

    private func stageRow(_ index: Int) -> some View {
        HStack {
            Text("Stage \(index + 1)")
                .frame(width: 60, alignment: .leading)
            Slider(
                value: Binding(
                    get: { Double(state.draft.dpi.values[index]) },
                    set: { state.draft.dpi.values[index] = DPIStages.normalize(Int($0)) }
                ),
                in: Double(DPIStages.range.lowerBound)...Double(DPIStages.range.upperBound),
                step: Double(DPIStages.step)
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
