import AW620MKit
import SwiftUI

/// A change on the mouse that is worth a short note on screen.
enum OverlayMessage: Equatable {
    case dpiStage(index: Int, value: Int, accent: RGB)
    case profile(name: String, detail: String, lighting: [LightingZone: LightingSetting], finish: MouseFinish)
    case lowBattery(percent: Int)

    var duration: Duration {
        switch self {
        case .dpiStage: .milliseconds(1300)
        case .profile: .milliseconds(1700)
        case .lowBattery: .seconds(6)
        }
    }

    var spokenText: String {
        switch self {
        case .dpiStage(let index, let value, _): "Stage \(index + 1), \(value) DPI"
        case .profile(let name, let detail, _, _): "\(name), \(detail)"
        case .lowBattery(let percent): "Mouse battery at \(percent) percent"
        }
    }
}

struct OverlayView: View {
    let message: OverlayMessage

    var body: some View {
        HStack(spacing: 14) {
            switch message {
            case .dpiStage(let index, let value, let accent):
                StageTicks(activeIndex: index, color: Color(accent))
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: "\(value) DPI")
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text("Stage \(index + 1)")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.72))
                }
            case .profile(let name, let detail, let lighting, let finish):
                MouseArtwork.miniature(lighting, finish: finish, height: 52)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.title2.weight(.semibold)).lineLimit(1)
                    Text(detail).font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.72))
                }
            case .lowBattery(let percent):
                Image(systemName: "battery.25percent")
                    .font(.title)
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Mouse battery at \(percent)%").font(.title3.weight(.semibold).monospacedDigit())
                    Text("Plug in the cable to charge it").font(.callout).foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 24)
        .padding(.vertical, 12)
        .frame(minWidth: 180, minHeight: 72)
        .floatingSurface(cornerRadius: Radius.dock + 2)
        .environment(\.colorScheme, .dark)
        .padding(24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(message.spokenText)
    }
}

/// Five bars that grow with the stage number; the active one is lit.
private struct StageTicks: View {
    let activeIndex: Int
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<DPIStages.count, id: \.self) { index in
                Capsule()
                    .fill(index == activeIndex ? AnyShapeStyle(color) : AnyShapeStyle(.white.opacity(0.22)))
                    .frame(width: 6, height: 14 + CGFloat(index) * 6)
            }
        }
        .motion(Motion.standard, value: activeIndex)
    }
}
