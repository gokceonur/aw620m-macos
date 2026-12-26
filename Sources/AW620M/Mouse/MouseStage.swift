import AW620MKit
import SwiftUI

/// The left side of the settings window: the mouse as it looks right now, on a dark stage. In the
/// Lighting and Buttons tabs its parts can be clicked, and labels with lines name them.
struct MouseStage: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection

    private var accent: Color { Color(state.accentColor) }

    var body: some View {
        VStack(spacing: 0) {
            StageHeader(state: state, coordinator: coordinator)
                .padding(.top, 44)
                .padding(.horizontal, 24)
            GeometryReader { proxy in
                let inset = CGSize(width: 112, height: 14)
                let frame = CGRect(origin: .zero, size: proxy.size).insetBy(dx: inset.width, dy: inset.height)
                let transform = MouseGeometry.transform(into: frame)
                ZStack {
                    MouseArtwork(
                        // A sleeping mouse is dark. The Lighting tab still shows what is being edited.
                        lighting: state.isLinked || selection.tab == .lighting ? state.draft.lighting : [:],
                        finish: state.finish,
                        isAnimating: selection.isWindowVisible,
                        inset: inset
                    )
                    .opacity(state.isLinked ? 1 : 0.7)
                    switch selection.tab {
                    case .buttons:
                        buttonTargets(transform)
                        CalloutLayer(callouts: buttonCallouts, transform: transform, size: proxy.size, accent: accent)
                    case .lighting:
                        zoneTargets(transform)
                        CalloutLayer(callouts: zoneCallouts, transform: transform, size: proxy.size, accent: accent)
                    case .dpi:
                        CalloutLayer(callouts: [stageCallout], transform: transform, size: proxy.size, accent: accent)
                    case .apps, .device:
                        EmptyView()
                    }
                }
                .animation(.easeOut(duration: 0.18), value: selection.tab)
            }
            ProfileDock(state: state, coordinator: coordinator)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
        .background(Color(Theme.stage))
        .environment(\.colorScheme, .dark)
        .tint(accent)
    }

    // MARK: Buttons

    private func buttonTargets(_ transform: CGAffineTransform) -> some View {
        ForEach(ButtonAction.physicalButtons, id: \.self) { button in
            if let shape = MouseGeometry.shape(of: button)?.applying(transform) {
                let isSelected = selection.button == button
                PartTarget(shape: shape, isSelected: isSelected, isPressed: state.pressedButton == button, accent: accent) {
                    if ButtonID.assignable.contains(button) { selection.button = button }
                }
            }
        }
    }

    private var buttonCallouts: [Callout] {
        ButtonAction.physicalButtons.map { button in
            let action = state.draft.buttons[button] ?? .factoryDefault
            let isAssignable = ButtonID.assignable.contains(button)
            return Callout(
                id: "\(button)",
                anchor: MouseGeometry.anchor(of: button),
                side: [.left, .side1, .side2].contains(button) ? .leading : .trailing,
                title: button.shortLabel,
                detail: isAssignable ? action.title(for: button) : "Always left click",
                isSelected: selection.button == button,
                action: isAssignable ? { selection.button = button } : nil
            )
        }
    }

    // MARK: Zones

    private func zoneTargets(_ transform: CGAffineTransform) -> some View {
        ForEach(LightingZone.allCases, id: \.self) { zone in
            Color.clear
                .contentShape(MouseGeometry.hitArea(of: zone).applying(transform))
                .onTapGesture { selection.zone = zone }
                .accessibilityHidden(true)
        }
    }

    private var zoneCallouts: [Callout] {
        LightingZone.allCases.map { zone in
            let setting = state.draft.lighting[zone] ?? .factoryDefault
            return Callout(
                id: zone.rawValue,
                anchor: MouseGeometry.center(of: zone),
                side: zone == .side ? .leading : .trailing,
                title: zone.label,
                detail: setting.brightness == 0 ? "Off" : setting.effect.label,
                isSelected: selection.zone == nil || selection.zone == zone,
                action: { selection.zone = zone }
            )
        }
    }

    private var stageCallout: Callout {
        Callout(
            id: "dpi",
            anchor: CGPoint(x: MouseGeometry.axis + 14, y: 360),
            side: .trailing,
            title: "Stage \(state.draft.dpi.activeIndex + 1)",
            detail: "\(state.draft.dpi.activeValue) DPI",
            isSelected: true,
            action: nil
        )
    }
}

/// An invisible button in the shape of a part of the mouse; it lights up under the pointer.
private struct PartTarget: View {
    let shape: Path
    let isSelected: Bool
    let isPressed: Bool
    let accent: Color
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        ZStack {
            shape.fill(accent.opacity(isPressed ? 0.6 : isSelected ? 0.26 : isHovered ? 0.12 : 0))
            shape.stroke(accent.opacity(isSelected || isPressed ? 1 : isHovered ? 0.5 : 0), lineWidth: 1.5)
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .onTapGesture(perform: action)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .animation(.easeOut(duration: 0.12), value: isSelected)
        // The callouts carry the same action for VoiceOver and the keyboard.
        .accessibilityHidden(true)
    }
}

// MARK: - Callouts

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
private struct CalloutLayer: View {
    let callouts: [Callout]
    let transform: CGAffineTransform
    let size: CGSize
    let accent: Color

    private static let labelWidth: CGFloat = 116
    private static let labelHeight: CGFloat = 40
    private static let spacing: CGFloat = 50
    private static let margin: CGFloat = 16

    var body: some View {
        let rows = placedRows()
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for row in rows {
                    let color = row.callout.isSelected ? accent : Color.white.opacity(0.28)
                    let isLeading = row.callout.side == .leading
                    let start = CGPoint(x: isLeading ? Self.margin + Self.labelWidth + 4 : size.width - Self.margin - Self.labelWidth - 4, y: row.y)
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
                    .frame(width: Self.labelWidth, height: Self.labelHeight)
                    .position(
                        x: row.callout.side == .leading ? Self.margin + Self.labelWidth / 2 : size.width - Self.margin - Self.labelWidth / 2,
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
                .font(.callout.weight(.medium))
                .foregroundStyle(callout.isSelected ? accent : .white.opacity(isHovered ? 1 : 0.88))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeading ? .trailing : .leading)
    }
}
