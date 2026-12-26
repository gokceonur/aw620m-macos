import AW620MKit
import Charts
import SwiftUI

/// The battery level of the last two weeks. One series, so it needs no legend.
struct BatteryChart: View {
    let history: BatteryHistory
    var now = Date()
    @Environment(\.lightAccent) private var accent
    @State private var hoveredDate: Date?

    private var start: Date { now.addingTimeInterval(-14 * 24 * 3600) }
    private var samples: [BatterySample] { history.samples.filter { $0.date >= start } }

    /// The first sample of every charge.
    private var charges: [BatterySample] {
        samples.indices.filter { samples[$0].isCharging && ($0 == samples.startIndex || !samples[$0 - 1].isCharging) }.map { samples[$0] }
    }

    private var hovered: BatterySample? {
        guard let hoveredDate else { return nil }
        return samples.min { abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate)) }
    }

    var body: some View {
        Chart {
            ForEach(samples) { sample in
                AreaMark(x: .value("Time", sample.date), y: .value("Battery", sample.percent))
                    .foregroundStyle(LinearGradient(colors: [Color(accent).opacity(0.28), Color(accent).opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", sample.date), y: .value("Battery", sample.percent))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Color(accent))
            }
            ForEach(charges) { charge in
                PointMark(x: .value("Time", charge.date), y: .value("Battery", charge.percent))
                    .symbolSize(0)
                    .annotation(position: .bottom, spacing: 2) {
                        Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.secondary).accessibilityLabel("Charged")
                    }
            }
            if let hovered {
                RuleMark(x: .value("Time", hovered.date))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", hovered.date), y: .value("Battery", hovered.percent))
                    .symbolSize(64)
                    .foregroundStyle(Color(accent))
                    .annotation(position: .top, spacing: 6, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(hovered.percent)%\(hovered.isCharging ? ", charging" : "")").font(.callout.weight(.semibold).monospacedDigit())
                            Text(hovered.date, format: .dateTime.day().month().hour().minute()).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
                    }
            }
        }
        .chartXSelection(value: $hoveredDate)
        .chartXScale(domain: start...now)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.1))
                AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(.caption2) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 3)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.caption2)
            }
        }
        .frame(height: 130)
        .accessibilityLabel("Battery level of the last 14 days")
    }
}
