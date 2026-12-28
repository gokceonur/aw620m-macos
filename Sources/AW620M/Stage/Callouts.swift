import AW620MKit
import SwiftUI

struct Callout: Identifiable {
    enum Side { case leading, trailing }

    let id: String
    /// In the design space of `MouseGeometry`.
    let anchor: CGPoint
    let side: Side
    let title: String
    let detail: String
    let isSelected: Bool
    let action: (() -> Void)?
}

/// Labels at both sides of the mouse, each with a line to the part it names.
struct CalloutLayer: View {
    let callouts: [Callout]
    let transform: CGAffineTransform
    let size: CGSize
    @Environment(\.lightAccent) private var lightAccent

    private var accent: Color { Color(lightAccent) }
    private var labelWidth: CGFloat { CalloutLayer.labelWidth(in: size) }
    private static let labelHeight: CGFloat = 40
    private static let spacing: CGFloat = 50
    private static let margin: CGFloat = 16

    /// Labels get wider with the window, so that long names fit.
    static func labelWidth(in size: CGSize) -> CGFloat {
        min(max(size.width * 0.215, 116), 168)
    }

    /// The room that the drawing has to leave free on each side.
    static func inset(in size: CGSize) -> CGFloat { labelWidth(in: size) - 4 }

    var body: some View {
        let rows = placedRows()
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for row in rows {
                    let color = row.callout.isSelected ? accent : Color.white.opacity(0.28)
                    let isLeading = row.callout.side == .leading
                    let start = CGPoint(x: isLeading ? Self.margin + labelWidth + 4 : size.width - Self.margin - labelWidth - 4, y: row.y)
                    // Level first, then a slope: lines of neighbours stay apart near the labels.
                    let bend = CGPoint(x: start.x + (row.anchor.x - start.x) * 0.35, y: row.y)
                    var line = Path()
                    line.addLines([start, bend, row.anchor])
                    context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
                    let dot = CGRect(x: row.anchor.x - 3, y: row.anchor.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: dot), with: .color(color))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            ForEach(rows, id: \.callout.id) { row in
                CalloutLabel(callout: row.callout, accent: accent)
                    .frame(width: labelWidth, height: Self.labelHeight)
                    .position(
                        x: row.callout.side == .leading ? Self.margin + labelWidth / 2 : size.width - Self.margin - labelWidth / 2,
                        y: row.y
                    )
            }
        }
    }

    private struct Row {
        let callout: Callout
        let anchor: CGPoint
        var y: CGFloat
    }

    /// Each label sits as close to the height of its part as its neighbours allow.
    private func placedRows() -> [Row] {
        [Callout.Side.leading, .trailing].flatMap { side in
            var rows = callouts.filter { $0.side == side }
                .map { callout -> Row in
                    let anchor = callout.anchor.applying(transform)
                    return Row(callout: callout, anchor: anchor, y: anchor.y)
                }
                .sorted { $0.y < $1.y }
            for index in rows.indices.dropFirst() {
                rows[index].y = max(rows[index].y, rows[index - 1].y + Self.spacing)
            }
            let bottom = size.height - Self.labelHeight / 2
            if let last = rows.last, last.y > bottom {
                let shift = last.y - bottom
                for index in rows.indices { rows[index].y -= shift }
            }
            return rows
        }
    }
}

private struct CalloutLabel: View {
    let callout: Callout
    let accent: Color
    @State private var isHovered = false

    var body: some View {
        if let action = callout.action {
            Button(action: action) { text.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .onHover { isHovered = $0 }
                .accessibilityAddTraits(callout.isSelected ? .isSelected : [])
        } else {
            text
        }
    }

    private var text: some View {
        let isLeading = callout.side == .leading
        return VStack(alignment: isLeading ? .trailing : .leading, spacing: 1) {
            Text(callout.title)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.62))
            Text(callout.detail)
                .font(.callout.weight(.medium).monospacedDigit())
                .foregroundStyle(callout.isSelected ? accent : .white.opacity(isHovered ? 1 : 0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeading ? .trailing : .leading)
    }
}
