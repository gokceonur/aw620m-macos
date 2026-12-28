import AW620MKit
import SwiftUI

/// The color of the shell. The mouse reports it as "SKU color" (`docs/protocol.md` §5).
enum MouseFinish: Hashable {
    case dark, light

    init(skuColor: UInt8?) {
        self = skuColor == 1 ? .light : .dark
    }

    struct Tones {
        var top, middle, edge, seam, rim: Color
        var highlight: Double
    }

    var tones: Tones {
        switch self {
        case .dark:
            Tones(
                top: Color(white: 0.31), middle: Color(white: 0.2), edge: Color(white: 0.085),
                seam: Color(white: 0.02), rim: Color(white: 0.62), highlight: 0.10)
        case .light:
            Tones(
                top: Color(white: 0.93), middle: Color(white: 0.8), edge: Color(white: 0.47),
                seam: Color(white: 0.26), rim: Color(white: 1), highlight: 0.5)
        }
    }
}

/// The AW620M from above, lit by the given settings. The light reaches further than the shell and is
/// cut off at the frame, so the frame needs room around the mouse: that is what `inset` is for.
struct MouseArtwork: View {
    let lighting: [LightingZone: LightingSetting]
    var finish: MouseFinish = .dark
    /// Set to false for a small or hidden view. The light then stands still, as it does when the
    /// user asked macOS to reduce motion.
    var isAnimating = true
    /// Space between the frame and the shell.
    var inset = CGSize.zero

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fade: Fade?

    /// The look that is on its way out.
    private struct Fade: Equatable {
        let lighting: [LightingZone: LightingSetting]
        let start: Date
    }

    private var isMoving: Bool { isAnimating && !reduceMotion }
    private var hasMovingLight: Bool { lighting.values.contains { $0.effect.isAnimated && $0.brightness > 0 } }

    var body: some View {
        ZStack {
            MouseShell(finish: finish, inset: inset).equatable()
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !(isMoving && hasMovingLight) && fade == nil)) { timeline in
                Canvas { context, size in
                    context.concatenate(MouseGeometry.transform(into: CGRect(origin: .zero, size: size).insetBy(dx: inset.width, dy: inset.height)))
                    for zone in LightingZone.allCases {
                        MouseLight.draw(zone, light: light(of: zone, at: timeline.date), in: &context)
                    }
                }
            }
        }
        .onChange(of: lighting) { old, _ in
            if isMoving { fade = Fade(lighting: old, start: .now) }
        }
        .task(id: fade) {
            guard fade != nil else { return }
            try? await Task.sleep(for: .seconds(Motion.lightFade + 0.05))
            if !Task.isCancelled { fade = nil }
        }
        .accessibilityHidden(true)
    }

    private func light(of zone: LightingZone, at date: Date) -> LightSample {
        let new = sample(lighting[zone], zone, at: date)
        guard let fade else { return new }
        let progress = min(max(date.timeIntervalSince(fade.start) / Motion.lightFade, 0), 1)
        return sample(fade.lighting[zone], zone, at: date).faded(to: new, amount: progress * progress * (3 - 2 * progress))
    }

    private func sample(_ setting: LightingSetting?, _ zone: LightingZone, at date: Date) -> LightSample {
        guard var setting else { return .dark }
        if !isMoving {
            // A light that stands still could rest in its dark moment; show the plain color. The
            // spectrum has none, so it shows the colors of the wave.
            switch setting.effect {
            case .breathing, .pulse, .morphing: setting.effect = .color
            case .spectrum: setting.effect = .colorWave
            default: break
            }
        }
        return LightingAnimation.sample(setting, at: isMoving ? date.timeIntervalSinceReferenceDate : 0, position: MouseGeometry.position(of: zone))
    }
}

extension MouseArtwork {
    /// A mouse of the given height for a list or a dock. Its light spills over the layout frame
    /// instead of ending in a hard edge.
    static func miniature(_ lighting: [LightingZone: LightingSetting], finish: MouseFinish, height: CGFloat, isAnimating: Bool = false) -> some View {
        let spill = height * 0.3
        let width = height * MouseGeometry.size.width / MouseGeometry.size.height
        return MouseArtwork(lighting: lighting, finish: finish, isAnimating: isAnimating, inset: CGSize(width: spill, height: spill))
            .frame(width: width + spill * 2, height: height + spill * 2)
            .padding(-spill)
    }
}

/// The parts of the mouse that do not change: drawn once per size and finish.
private struct MouseShell: View, Equatable {
    let finish: MouseFinish
    let inset: CGSize

    nonisolated static func == (a: MouseShell, b: MouseShell) -> Bool {
        a.finish == b.finish && a.inset == b.inset
    }

    var body: some View {
        Canvas { context, size in
            context.concatenate(MouseGeometry.transform(into: CGRect(origin: .zero, size: size).insetBy(dx: inset.width, dy: inset.height)))
            draw(in: &context)
        }
    }

    private func draw(in context: inout GraphicsContext) {
        typealias G = MouseGeometry
        let tones = finish.tones

        // Contact shadow on the desk.
        context.drawLayer { layer in
            layer.addFilter(.blur(radius: 26))
            layer.fill(G.body.offsetBy(dx: 0, dy: 22), with: .color(.black.opacity(0.55)))
        }

        // Thumb rest: lower than the body, so darker, with a lit front edge.
        context.fill(
            G.thumbRest,
            with: .linearGradient(
                Gradient(colors: [tones.edge, tones.middle, tones.edge]),
                startPoint: CGPoint(x: 60, y: 420), endPoint: CGPoint(x: 210, y: 800)))
        context.stroke(
            G.thumbRest,
            with: .linearGradient(
                Gradient(colors: [tones.rim.opacity(0.35), tones.rim.opacity(0.05)]),
                startPoint: CGPoint(x: 60, y: 420), endPoint: CGPoint(x: 160, y: 860)), lineWidth: 2)

        // Side buttons sit in the gap between the body and the thumb rest.
        for button in [G.forwardButton, G.backButton] {
            context.fill(button.offsetBy(dx: 2, dy: 4), with: .color(.black.opacity(0.45)))
            context.fill(
                button,
                with: .linearGradient(
                    Gradient(colors: [tones.top, tones.middle, tones.edge]),
                    startPoint: CGPoint(x: 122, y: 0), endPoint: CGPoint(x: 162, y: 0)))
            context.stroke(button, with: .color(tones.seam), lineWidth: 3)
        }

        // Body: darker toward the edges, because the shell curves away from the light above it.
        context.fill(
            G.body,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: tones.edge, location: 0), .init(color: tones.middle, location: 0.2),
                    .init(color: tones.top, location: 0.48), .init(color: tones.middle, location: 0.78),
                    .init(color: tones.edge, location: 1),
                ]),
                startPoint: CGPoint(x: 136, y: 0), endPoint: CGPoint(x: 554, y: 0)))
        context.drawLayer { layer in
            layer.clip(to: G.body)
            layer.fill(
                G.body,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(0), location: 0.62),
                        .init(color: tones.seam.opacity(0.62), location: 1),
                    ]),
                    startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: 990)))
            drawGrip(in: &layer)
            // Soft highlight on the hump behind the buttons.
            layer.fill(
                Path(ellipseIn: CGRect(x: 195, y: 470, width: 300, height: 260)),
                with: .radialGradient(
                    Gradient(colors: [.white.opacity(tones.highlight), .white.opacity(0)]),
                    center: CGPoint(x: 335, y: 580), startRadius: 0, endRadius: 150))
        }
        context.stroke(
            G.body,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: tones.rim.opacity(0.55), location: 0), .init(color: tones.rim.opacity(0.14), location: 0.35),
                    .init(color: tones.rim.opacity(0.08), location: 0.75), .init(color: tones.rim.opacity(0.22), location: 1),
                ]),
                startPoint: CGPoint(x: 345, y: 0), endPoint: CGPoint(x: 345, y: 990)), lineWidth: 2.5)

        // Left and right button.
        for button in [G.leftButton, G.rightButton] {
            context.fill(
                button,
                with: .linearGradient(
                    Gradient(colors: [tones.middle, tones.top]),
                    startPoint: CGPoint(x: 345, y: 20), endPoint: CGPoint(x: 345, y: 520)))
            context.stroke(button, with: .color(tones.seam), lineWidth: 4)
            context.stroke(
                button.offsetBy(dx: 0, dy: 3),
                with: .linearGradient(
                    Gradient(colors: [tones.rim.opacity(0), tones.rim.opacity(0.22)]),
                    startPoint: CGPoint(x: 345, y: 300), endPoint: CGPoint(x: 345, y: 530)), lineWidth: 1.5)
        }

        // Slot with wheel and DPI rocker.
        context.fill(G.slot, with: .color(Color(white: 0.02)))
        context.stroke(
            G.slot,
            with: .linearGradient(
                Gradient(colors: [.black, tones.rim.opacity(0.35)]),
                startPoint: CGPoint(x: 345, y: 118), endPoint: CGPoint(x: 345, y: 414)), lineWidth: 3)
        context.fill(
            G.wheel,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(white: 0.03), location: 0), .init(color: Color(white: 0.25), location: 0.42),
                    .init(color: Color(white: 0.17), location: 0.6), .init(color: Color(white: 0.02), location: 1),
                ]),
                startPoint: CGPoint(x: 345, y: 142), endPoint: CGPoint(x: 345, y: 308)))
        drawTread(in: &context)
        for half in [G.dpiUp, G.dpiDown] {
            context.fill(
                half,
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.24), Color(white: 0.1)]),
                    startPoint: CGPoint(x: 345, y: 320), endPoint: CGPoint(x: 345, y: 400)))
        }
        var chevrons = Path()
        chevrons.addLines([CGPoint(x: 338, y: 344), CGPoint(x: 345, y: 337), CGPoint(x: 352, y: 344)])
        chevrons.addLines([CGPoint(x: 338, y: 375), CGPoint(x: 345, y: 382), CGPoint(x: 352, y: 375)])
        context.stroke(chevrons, with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

        // Unlit lenses.
        context.fill(
            G.logo,
            with: .linearGradient(
                Gradient(colors: [tones.edge, tones.top]),
                startPoint: CGPoint(x: 345, y: 700), endPoint: CGPoint(x: 345, y: 822)))
        context.stroke(G.logo, with: .color(tones.seam.opacity(0.7)), lineWidth: 2)
        context.fill(G.lightBar, with: .color(tones.top.opacity(0.8)))
    }

    /// The diamond texture on both flanks, stronger toward the edge.
    private func drawGrip(in context: inout GraphicsContext) {
        let tones = finish.tones
        for row in 0..<26 {
            let y = 560 + CGFloat(row) * 13
            for column in 0..<9 {
                let along = 1 - abs(CGFloat(row) - 12) / 14
                let strength = along * (1 - CGFloat(column) / 9)
                guard strength > 0.05 else { continue }
                let shift = row.isMultiple(of: 2) ? 0 : CGFloat(6)
                // The flank bends in toward the back; follow it roughly.
                let bend = pow(max(0, CGFloat(row) - 6) / 20, 2) * 62
                for x in [150 + bend + CGFloat(column) * 12 + shift, 540 - bend - CGFloat(column) * 12 - shift] {
                    let dot = CGRect(x: x - 3, y: y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: dot), with: .color(tones.seam.opacity(0.32 * strength)))
                    context.fill(Path(ellipseIn: dot.offsetBy(dx: 0, dy: 2.4).insetBy(dx: 1, dy: 1)), with: .color(tones.rim.opacity(0.16 * strength)))
                }
            }
        }
    }

    private func drawTread(in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.clip(to: MouseGeometry.wheel)
            for index in 0..<21 {
                // Ribs come closer together toward both ends, where the wheel turns away.
                let angle = (Double(index) / 20 - 0.5) * .pi * 0.94
                let y = 225 + CGFloat(sin(angle)) * 83
                let rib = Path(CGRect(x: 325, y: y, width: 40, height: max(1, 3 * CGFloat(cos(angle)))))
                layer.fill(rib, with: .color(.black.opacity(0.6)))
            }
        }
    }
}

/// Draws light on top of the shell. Gradients instead of blur filters: this runs on every frame.
enum MouseLight {
    static func draw(_ zone: LightingZone, light: LightSample, in context: inout GraphicsContext) {
        guard light.intensity > 0.002 else { return }
        typealias G = MouseGeometry
        let color = Color(red: light.red, green: light.green, blue: light.blue)
        // A lit LED looks white in its core; mix some white into the lens.
        let core = Color(red: light.red + (1 - light.red) * 0.38, green: light.green + (1 - light.green) * 0.38, blue: light.blue + (1 - light.blue) * 0.38)
        let level = light.intensity
        context.blendMode = .plusLighter
        switch zone {
        case .logo:
            glow(at: G.center(of: zone), width: 330, height: 360, color: color, opacity: 0.42 * level, in: &context)
            lens(G.logo, color: color, core: core, center: G.center(of: zone), radius: 66, level: level, in: &context)
        case .side:
            // The bar points at the desk, so most of its light lands beside the mouse.
            glow(at: CGPoint(x: 28, y: 621), width: 430, height: 520, color: color, opacity: 0.36 * level, in: &context)
            glow(at: CGPoint(x: 46, y: 621), width: 120, height: 270, color: color, opacity: 0.6 * level, in: &context)
            lens(G.lightBar, color: core, core: core, center: G.center(of: zone), radius: 80, level: level, in: &context)
        case .scrollWheel:
            glow(at: G.center(of: zone), width: 150, height: 290, color: color, opacity: 0.3 * level, in: &context)
            for rim in G.wheelRims {
                lens(rim, color: core, core: core, center: G.center(of: zone), radius: 90, level: level, in: &context)
            }
        }
        context.blendMode = .normal
    }

    private static func lens(_ path: Path, color: Color, core: Color, center: CGPoint, radius: CGFloat, level: Double, in context: inout GraphicsContext) {
        context.fill(
            path,
            with: .radialGradient(
                Gradient(colors: [core.opacity(level), color.opacity(level * 0.92)]), center: center, startRadius: 0, endRadius: radius))
    }

    private static func glow(at center: CGPoint, width: CGFloat, height: CGFloat, color: Color, opacity: Double, in context: inout GraphicsContext) {
        context.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.scaleBy(x: width / height, y: 1)
            let radius = height / 2
            layer.fill(
                Path(ellipseIn: CGRect(x: -radius, y: -radius, width: height, height: height)),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: color.opacity(opacity), location: 0), .init(color: color.opacity(opacity * 0.42), location: 0.3),
                        .init(color: color.opacity(opacity * 0.12), location: 0.62), .init(color: color.opacity(0), location: 1),
                    ]),
                    center: .zero, startRadius: 0, endRadius: radius))
        }
    }
}
