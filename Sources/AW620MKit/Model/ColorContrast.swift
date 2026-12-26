import Foundation

/// Contrast math (WCAG 2) for using the color of the mouse as an accent in the app.
public extension RGB {
    /// Relative luminance, 0 (black) to 1 (white).
    var relativeLuminance: Double {
        func linear(_ component: UInt8) -> Double {
            let value = Double(component) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Contrast ratio with another color, 1…21.
    func contrast(with other: RGB) -> Double {
        let a = relativeLuminance, b = other.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    func mixed(with other: RGB, amount: Double) -> RGB {
        let t = min(max(amount, 0), 1)
        func channel(_ a: UInt8, _ b: UInt8) -> UInt8 {
            UInt8(clamping: Int((Double(a) + (Double(b) - Double(a)) * t).rounded()))
        }
        return RGB(red: channel(red, other.red), green: channel(green, other.green), blue: channel(blue, other.blue))
    }

    /// This color, moved toward white or black just far enough to stand out from `background`.
    ///
    /// A user can pick any LED color, also a dark blue that disappears on a dark window. The hue
    /// stays; only the lightness changes, in steps of 5 %.
    func readable(on background: RGB, minimumContrast: Double = 3) -> RGB {
        let target: RGB = background.relativeLuminance < 0.18 ? .white : .black
        for step in 0...20 {
            let candidate = mixed(with: target, amount: Double(step) / 20)
            if candidate.contrast(with: background) >= minimumContrast { return candidate }
        }
        return target
    }

    /// Black or white, whichever is easier to read on this color.
    var readableText: RGB {
        contrast(with: .black) >= contrast(with: .white) ? .black : .white
    }

    /// Parses "#00B0F0", "00b0f0" or the short form "0bf". Returns nil for anything else.
    init?(hexString: String) {
        var text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 { text = text.map { "\($0)\($0)" }.joined() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit), let value = UInt32(text, radix: 16) else { return nil }
        self.init(hex: value)
    }
}
