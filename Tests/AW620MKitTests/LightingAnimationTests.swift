import AW620MKit
import Testing

@Suite struct LightingAnimationTests {
    private let red = LightingSetting(effect: .color, colors: [.red], brightness: 100)

    @Test func offIsDark() {
        #expect(LightingAnimation.sample(.off, at: 3) == .dark)
    }

    @Test func staticColorDoesNotMoveAndScalesWithBrightness() {
        var setting = red
        setting.brightness = 40
        let a = LightingAnimation.sample(setting, at: 0), b = LightingAnimation.sample(setting, at: 12.3)
        #expect(a == b)
        #expect(a.red == 1 && a.green == 0 && a.blue == 0)
        #expect(abs(a.intensity - 0.4) < 1e-9)
    }

    @Test func breathingGoesFromDarkToFullAndBack() {
        let setting = LightingSetting(effect: .breathing, colors: [.red], brightness: 100, tempo: .medium)
        let period = LightingAnimation.period(of: .breathing, tempo: .medium)
        #expect(LightingAnimation.sample(setting, at: 0).intensity < 0.001)
        #expect(LightingAnimation.sample(setting, at: period / 2).intensity > 0.999)
        #expect(LightingAnimation.sample(setting, at: period).intensity < 0.001)
    }

    @Test func morphReachesBothColors() {
        let setting = LightingSetting(effect: .morphing, colors: [.red, .blue], brightness: 100, tempo: .medium)
        let period = LightingAnimation.period(of: .morphing, tempo: .medium)
        #expect(LightingAnimation.sample(setting, at: 0).red > 0.999)
        #expect(LightingAnimation.sample(setting, at: period / 2).blue > 0.999)
    }

    @Test func onlyTheWaveDependsOnThePosition() {
        let wave = LightingSetting(effect: .colorWave), spectrum = LightingSetting(effect: .spectrum)
        #expect(LightingAnimation.sample(wave, at: 1, position: 0) != LightingAnimation.sample(wave, at: 1, position: 1))
        #expect(LightingAnimation.sample(spectrum, at: 1, position: 0) == LightingAnimation.sample(spectrum, at: 1, position: 1))
    }

    @Test(arguments: LightingEffect.allCases) func samplesStayInRange(effect: LightingEffect) {
        for tempo in LightingTempo.allCases {
            let setting = LightingSetting(effect: effect, colors: [.white, .alienwareBlue], brightness: 100, tempo: tempo)
            for step in 0..<400 {
                let light = LightingAnimation.sample(setting, at: Double(step) * 0.05, position: 0.7)
                for value in [light.red, light.green, light.blue, light.intensity] {
                    #expect((0...1.000001).contains(value))
                }
            }
        }
    }

    @Test func fasterTempoHasAShorterPeriod() {
        for effect in LightingEffect.allCases where effect.isAnimated {
            #expect(LightingAnimation.period(of: effect, tempo: .high) < LightingAnimation.period(of: effect, tempo: .medium))
            #expect(LightingAnimation.period(of: effect, tempo: .medium) < LightingAnimation.period(of: effect, tempo: .low))
        }
    }
}

@Suite struct ColorContrastTests {
    @Test func knownRatios() {
        #expect(abs(RGB.white.contrast(with: .black) - 21) < 0.01)
        #expect(RGB.red.contrast(with: .red) == 1)
    }

    /// Every LED color a user can pick must stay visible as an accent, on both window backgrounds.
    @Test func everyColorBecomesReadable() {
        let backgrounds = [RGB(hex: 0x1E1E1E), RGB(hex: 0xF5F5F5)]
        for background in backgrounds {
            for r in stride(from: 0, through: 255, by: 51) {
                for g in stride(from: 0, through: 255, by: 51) {
                    for b in stride(from: 0, through: 255, by: 51) {
                        let color = RGB(red: UInt8(r), green: UInt8(g), blue: UInt8(b))
                        #expect(color.readable(on: background).contrast(with: background) >= 3)
                    }
                }
            }
        }
    }

    @Test func aReadableColorIsNotChanged() {
        #expect(RGB.alienwareBlue.readable(on: RGB(hex: 0x1E1E1E)) == .alienwareBlue)
    }

    @Test func hexParsing() {
        #expect(RGB(hexString: "#00B0F0") == .alienwareBlue)
        #expect(RGB(hexString: " 00b0f0 ") == .alienwareBlue)
        #expect(RGB(hexString: "f00") == .red)
        for bad in ["", "#12", "12345", "#GG0000", "-12345", "1234567"] {
            #expect(RGB(hexString: bad) == nil, "\(bad)")
        }
    }
}
