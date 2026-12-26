import AW620MKit
import SwiftUI

/// The outline of the AW620M seen from above, in a design space of 620 × 1000 units with the front
/// of the mouse at the top. Drawn by hand after photos of the mouse; not a scan and not to scale.
enum MouseGeometry {
    private static let designSize = CGSize(width: 620, height: 1000)
    /// The paths came out narrower than the mouse in the photos; everything is widened by this much.
    private static let stretch: CGFloat = 1.12
    /// The space the mouse needs, for its aspect ratio.
    static let size = CGSize(width: designSize.width * stretch, height: designSize.height)
    /// The axis through the wheel and the logo.
    static let axis: CGFloat = 345

    /// Scales the design space into `rect`, centered.
    static func transform(into rect: CGRect) -> CGAffineTransform {
        let scale = min(rect.width / size.width, rect.height / size.height)
        return CGAffineTransform(translationX: rect.midX - size.width * scale / 2, y: rect.midY - size.height * scale / 2)
            .scaledBy(x: scale * stretch, y: scale)
    }

    // MARK: Body

    static let body = Path { p in
        p.move(to: CGPoint(x: 258, y: 22))
        p.addQuadCurve(to: CGPoint(x: 432, y: 22), control: CGPoint(x: 345, y: 4))
        p.addCurve(to: CGPoint(x: 494, y: 88), control1: CGPoint(x: 466, y: 30), control2: CGPoint(x: 485, y: 50))
        p.addCurve(to: CGPoint(x: 532, y: 360), control1: CGPoint(x: 512, y: 170), control2: CGPoint(x: 525, y: 262))
        p.addCurve(to: CGPoint(x: 550, y: 630), control1: CGPoint(x: 540, y: 450), control2: CGPoint(x: 552, y: 540))
        p.addCurve(to: CGPoint(x: 345, y: 988), control1: CGPoint(x: 545, y: 838), control2: CGPoint(x: 472, y: 988))
        p.addCurve(to: CGPoint(x: 140, y: 630), control1: CGPoint(x: 218, y: 988), control2: CGPoint(x: 145, y: 838))
        p.addCurve(to: CGPoint(x: 158, y: 360), control1: CGPoint(x: 138, y: 540), control2: CGPoint(x: 150, y: 450))
        p.addCurve(to: CGPoint(x: 196, y: 88), control1: CGPoint(x: 165, y: 262), control2: CGPoint(x: 178, y: 170))
        p.addCurve(to: CGPoint(x: 258, y: 22), control1: CGPoint(x: 205, y: 50), control2: CGPoint(x: 224, y: 30))
        p.closeSubpath()
    }

    /// The thumb rest on the left; the body is drawn over its right part.
    static let thumbRest = Path { p in
        p.move(to: CGPoint(x: 172, y: 392))
        p.addCurve(to: CGPoint(x: 76, y: 520), control1: CGPoint(x: 150, y: 446), control2: CGPoint(x: 102, y: 478))
        p.addCurve(to: CGPoint(x: 60, y: 566), control1: CGPoint(x: 65, y: 537), control2: CGPoint(x: 61, y: 548))
        p.addLine(to: CGPoint(x: 57, y: 672))
        p.addCurve(to: CGPoint(x: 82, y: 728), control1: CGPoint(x: 57, y: 696), control2: CGPoint(x: 66, y: 712))
        p.addCurve(to: CGPoint(x: 196, y: 880), control1: CGPoint(x: 122, y: 768), control2: CGPoint(x: 160, y: 826))
        p.addLine(to: CGPoint(x: 260, y: 700))
        p.addLine(to: CGPoint(x: 240, y: 420))
        p.closeSubpath()
    }

    // MARK: Buttons

    /// The shield-shaped panel that the left and the right button form.
    private static let panel = Path { p in
        p.move(to: CGPoint(x: 266, y: 34))
        p.addQuadCurve(to: CGPoint(x: 424, y: 34), control: CGPoint(x: 345, y: 18))
        p.addCurve(to: CGPoint(x: 474, y: 90), control1: CGPoint(x: 452, y: 40), control2: CGPoint(x: 467, y: 58))
        p.addCurve(to: CGPoint(x: 506, y: 330), control1: CGPoint(x: 490, y: 166), control2: CGPoint(x: 501, y: 246))
        p.addCurve(to: CGPoint(x: 446, y: 478), control1: CGPoint(x: 510, y: 392), control2: CGPoint(x: 486, y: 438))
        p.addCurve(to: CGPoint(x: 345, y: 530), control1: CGPoint(x: 414, y: 510), control2: CGPoint(x: 384, y: 527))
        p.addCurve(to: CGPoint(x: 244, y: 478), control1: CGPoint(x: 306, y: 527), control2: CGPoint(x: 276, y: 510))
        p.addCurve(to: CGPoint(x: 184, y: 330), control1: CGPoint(x: 204, y: 438), control2: CGPoint(x: 180, y: 392))
        p.addCurve(to: CGPoint(x: 216, y: 90), control1: CGPoint(x: 189, y: 246), control2: CGPoint(x: 200, y: 166))
        p.addCurve(to: CGPoint(x: 266, y: 34), control1: CGPoint(x: 223, y: 58), control2: CGPoint(x: 238, y: 40))
        p.closeSubpath()
    }

    static let leftButton = panel.intersection(Path(CGRect(x: 0, y: 0, width: axis - 2, height: 1000)))
    static let rightButton = panel.intersection(Path(CGRect(x: axis + 2, y: 0, width: 400, height: 1000)))

    /// The opening that holds the wheel and the DPI rocker.
    static let slotRect = CGRect(x: axis - 35, y: 118, width: 70, height: 296)
    static let slot = Path(roundedRect: slotRect, cornerRadius: 35)
    static let wheelRect = CGRect(x: axis - 22, y: 142, width: 44, height: 166)
    static let wheel = Path(roundedRect: wheelRect, cornerRadius: 17)
    static let dpiUp = Path(roundedRect: CGRect(x: axis - 20, y: 322, width: 40, height: 36), cornerRadii: .init(topLeading: 16, bottomLeading: 4, bottomTrailing: 4, topTrailing: 16))
    static let dpiDown = Path(roundedRect: CGRect(x: axis - 20, y: 361, width: 40, height: 36), cornerRadii: .init(topLeading: 4, bottomLeading: 16, bottomTrailing: 16, topTrailing: 4))

    static let forwardButton = sideButton(center: CGPoint(x: 146, y: 434), length: 94, angle: 5)
    static let backButton = sideButton(center: CGPoint(x: 135, y: 546), length: 104, angle: 2)

    private static func sideButton(center: CGPoint, length: CGFloat, angle: Double) -> Path {
        Path(roundedRect: CGRect(x: -14, y: -length / 2, width: 28, height: length), cornerRadius: 13)
            .applying(CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle * .pi / 180))
    }

    static func shape(of button: ButtonID) -> Path? {
        switch button {
        case .left: leftButton
        case .right: rightButton
        case .wheel: wheel
        case .side1: backButton
        case .side2: forwardButton
        case .dpiUp: dpiUp
        case .dpiDown: dpiDown
        case .extra1, .extra2, .extra3: nil
        }
    }

    /// Where the callout line of a button ends.
    static func anchor(of button: ButtonID) -> CGPoint {
        switch button {
        case .left: CGPoint(x: 262, y: 200)
        case .right: CGPoint(x: 428, y: 150)
        case .wheel: CGPoint(x: axis + 14, y: 225)
        case .side1: CGPoint(x: 128, y: 546)
        case .side2: CGPoint(x: 139, y: 434)
        case .dpiUp: CGPoint(x: axis + 14, y: 340)
        case .dpiDown: CGPoint(x: axis + 14, y: 380)
        case .extra1, .extra2, .extra3: .zero
        }
    }

    // MARK: Lights

    /// The lit window on the palm rest: a plain egg shape, not the maker's logo.
    static let logo = Path { p in
        p.move(to: CGPoint(x: 345, y: 700))
        p.addCurve(to: CGPoint(x: 392, y: 756), control1: CGPoint(x: 374, y: 700), control2: CGPoint(x: 392, y: 726))
        p.addCurve(to: CGPoint(x: 345, y: 822), control1: CGPoint(x: 392, y: 794), control2: CGPoint(x: 364, y: 822))
        p.addCurve(to: CGPoint(x: 298, y: 756), control1: CGPoint(x: 326, y: 822), control2: CGPoint(x: 298, y: 794))
        p.addCurve(to: CGPoint(x: 345, y: 700), control1: CGPoint(x: 298, y: 726), control2: CGPoint(x: 316, y: 700))
        p.closeSubpath()
    }

    /// The light bar on the outer edge of the thumb rest.
    static let lightBar = Path(roundedRect: CGRect(x: 54, y: 560, width: 10, height: 122), cornerRadius: 5)

    /// The lit rims on both sides of the wheel.
    static let wheelRims: [Path] = [-1, 1].map { side in
        Path(roundedRect: CGRect(x: axis + side * 27 - 3, y: 152, width: 6, height: 146), cornerRadius: 3)
    }

    static func center(of zone: LightingZone) -> CGPoint {
        switch zone {
        case .logo: CGPoint(x: axis, y: 760)
        case .side: CGPoint(x: 59, y: 621)
        case .scrollWheel: CGPoint(x: axis, y: 225)
        }
    }

    /// 0 (front) … 1 (back), for effects that travel along the mouse.
    static func position(of zone: LightingZone) -> Double {
        center(of: zone).y / designSize.height
    }

    /// A generous click target for a zone.
    static func hitArea(of zone: LightingZone) -> Path {
        switch zone {
        case .logo: Path(ellipseIn: CGRect(x: 270, y: 675, width: 150, height: 170))
        case .side: Path(roundedRect: CGRect(x: 20, y: 520, width: 100, height: 200), cornerRadius: 30)
        case .scrollWheel: slot
        }
    }
}
