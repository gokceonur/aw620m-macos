import AW620MKit
import Charts
import SwiftUI

enum BatteryRange: Int, CaseIterable {
    case threeDays = 3
    case twoWeeks = 14
    case month = 30

    var label: String {
        switch self {
        case .threeDays: "3 days"
        case .twoWeeks: "2 weeks"
        case .month: "30 days"
        }
    }
}

/// The battery level over time. One series, so it needs no legend.
struct BatteryChart: View {
    let history: BatteryHistory
    let range: BatteryRange
    var now = Date()
    @Environment(\.lightAccent) private var accent
    @State private var hoveredDate: Date?

    private var start: Date { now.addingTimeInterval(-Double(range.rawValue) * 24 * 3600) }

    /// The samples in range, plus the one before it: the line then starts at the left edge.
    private var samples: [BatterySample] {
        guard let first = history.samples.firstIndex(where: { $0.date >= start }) else { return history.samples.suffix(1) }
        return Array(history.samples[max(first - 1, 0)...])
    }

    /// The first sample of every charge.
    private var charges: [BatterySample] {
        samples.indices.filter { samples[$0].isCharging && samples[$0].date >= start && ($0 == samples.startIndex || !samples[$0 - 1].isCharging) }.map { samples[$0] }
    }

    private var hovered: BatterySample? {
        guard let hoveredDate else { return nil }
        return samples.filter { $0.date >= start }.min { abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate)) }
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
        .chartYScale(domain: 0...100, range: .plotDimension(padding: 2))
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.1))
                AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(.caption) }
            }
        }
        .chartXAxis {
            AxisMarks(preset: .aligned, values: .stride(by: .day, count: max(range.rawValue / 4, 1))) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.caption)
            }
        }
        .chartPlotStyle { $0.clipped() }
        .frame(height: 140)
        .accessibilityLabel("Battery level of the last \(range.label)")
    }
}
