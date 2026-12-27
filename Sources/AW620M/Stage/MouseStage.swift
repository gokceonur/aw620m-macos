import AW620MKit
import SwiftUI

/// The left side of the settings window: the mouse as it looks right now, on a dark stage. In the
/// Lighting and Buttons tabs its parts can be clicked, and labels with lines name them.
struct MouseStage: View {
    let state: DeviceState
    let coordinator: DeviceCoordinator
    @Bindable var selection: EditorSelection

    /// A sleeping mouse is dark. The Lighting tab still shows what is being edited.
    private var isLit: Bool { state.isLinked || selection.tab == .lighting }

    var body: some View {
        VStack(spacing: 0) {
            StageHeader(state: state, coordinator: coordinator)
                .padding(.top, 44)
                .padding(.horizontal, 24)
            GeometryReader { proxy in
                let inset = CGSize(width: CalloutLayer.inset(in: proxy.size), height: 14)
                let frame = CGRect(origin: .zero, size: proxy.size).insetBy(dx: inset.width, dy: inset.height)
                let transform = MouseGeometry.transform(into: frame)
                ZStack {
                    MouseArtwork(lighting: isLit ? state.draft.lighting : [:], finish: state.finish, isAnimating: selection.isWindowVisible, inset: inset)
                        .opacity(state.isLinked ? 1 : 0.6)
                    Group {
                        switch selection.tab {
                        case .buttons:
                            buttonTargets(transform)
                            CalloutLayer(callouts: buttonCallouts, transform: transform, size: proxy.size)
                        case .lighting:
                            zoneTargets(transform)
                            CalloutLayer(callouts: zoneCallouts, transform: transform, size: proxy.size)
                        case .dpi:
                            CalloutLayer(callouts: [stageCallout], transform: transform, size: proxy.size)
                        case .apps, .device, .general:
                            EmptyView()
                        }
                    }
                    .transition(.opacity)
                }
                .motion(Motion.standard, value: selection.tab)
            }
            .overlay(alignment: .bottom) { notice }
            ProfileDock(state: state, coordinator: coordinator)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
        .background { backdrop }
        .environment(\.colorScheme, .dark)
        .environment(\.lightAccent, state.accentColor)
        .tint(Color(state.accentColor))
    }

    /// The desk around the mouse picks up a little of its light.
    private var backdrop: some View {
        ZStack {
            Color(Theme.stage)
            RadialGradient(
                colors: [Color(state.accentColor).opacity(0.13), Color(state.accentColor).opacity(0.04), .clear],
                center: UnitPoint(x: 0.47, y: 0.56), startRadius: 40, endRadius: 460
            )
            .opacity(isLit && state.hasLight ? 1 : 0)
        }
        .motion(.easeInOut(duration: Motion.lightFade), value: state.accentColor)
        .motion(.easeInOut(duration: Motion.lightFade), value: isLit)
    }

    private var notice: some View {
        Group {
            if let notice = coordinator.notice {
                NoticeView(notice: notice)
                    .padding(Space.medium + 2)
                    .frame(maxWidth: 440)
                    .floatingSurface(cornerRadius: Radius.card)
                    .padding(.horizontal, 20)
                    .padding(.bottom, Space.medium)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .motion(Motion.standard, value: state.connection)
    }

    // MARK: Buttons

    private func buttonTargets(_ transform: CGAffineTransform) -> some View {
        ForEach(ButtonAction.physicalButtons, id: \.self) { button in
            if let shape = MouseGeometry.shape(of: button)?.applying(transform) {
                let isSelected = selection.button == button
                PartTarget(shape: shape, isSelected: isSelected, isPressed: state.pressedButton == button) {
                    if ButtonID.assignable.contains(button) { selection.button = button }
                }
            }
        }
    }

    private var buttonCallouts: [Callout] {
        ButtonAction.physicalButtons.map { button in
            let isAssignable = ButtonID.assignable.contains(button)
            return Callout(
                id: "\(button)",
                anchor: MouseGeometry.anchor(of: button),
                side: [.left, .side1, .side2].contains(button) ? .leading : .trailing,
                title: button.shortLabel,
                detail: isAssignable ? state.actionTitle(of: button) : "Always left click",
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
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.lightAccent) private var lightAccent

    var body: some View {
        let accent = Color(lightAccent)
        ZStack {
            shape.fill(accent.opacity(isPressed ? 0.6 : isSelected ? 0.26 : isHovered ? 0.12 : 0))
            shape.stroke(accent.opacity(isSelected || isPressed ? 1 : isHovered ? 0.5 : 0), lineWidth: 1.5)
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .onTapGesture(perform: action)
        .motion(Motion.quick, value: isHovered)
        .motion(Motion.quick, value: isSelected)
        .motion(Motion.quick, value: isPressed)
        // The callouts carry the same action for VoiceOver and the keyboard.
        .accessibilityHidden(true)
    }
}
