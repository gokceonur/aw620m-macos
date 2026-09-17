import AppKit
import AW620MKit
import SwiftUI

struct LightingTab: View {
    @Bindable var state: DeviceState
    let coordinator: DeviceCoordinator
    @State private var zone: LightingZone = .logo

    private var setting: Binding<LightingSetting> {
        Binding(
            get: { state.draft.lighting[zone] ?? .factoryDefault },
            set: { newValue in
                state.draft.lighting[zone] = newValue
                coordinator.previewLighting(zone, newValue)
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Picker("Zone", selection: $zone) {
                    ForEach(LightingZone.allCases, id: \.self) { zone in
                        Text(zone.label).tag(zone)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section(zone.label) {
                Picker("Effect", selection: setting.effect) {
                    ForEach(LightingEffect.allCases, id: \.self) { effect in
                        Text(effect.label).tag(effect)
                    }
                }
                if setting.wrappedValue.effect.colorCount >= 1 {
                    ColorPicker("Color", selection: colorBinding(0), supportsOpacity: false)
                }
                if setting.wrappedValue.effect.colorCount >= 2 {
                    ColorPicker("Second color", selection: colorBinding(1), supportsOpacity: false)
                }
                HStack {
                    Text("Brightness")
                    Slider(
                        value: Binding(
                            get: { Double(setting.wrappedValue.brightness) },
                            set: { setting.wrappedValue.brightness = Int($0) }
                        ),
                        in: 0...100,
                        step: 5
                    )
                    Text("\(setting.wrappedValue.brightness)%")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
                if setting.wrappedValue.effect.usesTempo {
                    Picker("Speed", selection: setting.tempo) {
                        ForEach(LightingTempo.allCases, id: \.self) { tempo in
                            Text(tempo.label).tag(tempo)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Button("Apply this setting to all zones") {
                    let current = setting.wrappedValue
                    for other in LightingZone.allCases where other != zone {
                        state.draft.lighting[other] = current
                        coordinator.previewLighting(other, current)
                    }
                }
            }
            Section {
                ApplyBar(
                    state: state,
                    coordinator: coordinator,
                    note: "Changes show on the mouse as you edit, and the mouse keeps them. Apply records them as your saved look; Revert writes the previous look back."
                )
            }
        }
        .formStyle(.grouped)
    }

    private func colorBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                let colors = setting.wrappedValue.colors
                let rgb = index < colors.count ? colors[index] : RGB.black
                return Color(red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
            },
            set: { color in
                guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
                let rgb = RGB(red: UInt8(clamping: Int(ns.redComponent * 255)),
                              green: UInt8(clamping: Int(ns.greenComponent * 255)),
                              blue: UInt8(clamping: Int(ns.blueComponent * 255)))
                var colors = setting.wrappedValue.colors
                while colors.count <= index { colors.append(.black) }
                colors[index] = rgb
                setting.wrappedValue.colors = colors
            }
        )
    }
}
