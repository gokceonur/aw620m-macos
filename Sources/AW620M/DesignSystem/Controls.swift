import AW620MKit
import SwiftUI

// MARK: - Surfaces

/// The fill and the border of something that can be clicked. One place, so that every control
/// reacts to the pointer, the selection and "Increase contrast" in the same way.
struct ControlSurface: View {
    var cornerRadius = Radius.tile
    var isSelected = false
    var isHovered = false
    @Environment(\.lightAccent) private var accent
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(isSelected ? AnyShapeStyle(Color(accent).opacity(0.18)) : AnyShapeStyle(.primary.opacity(isHovered ? 0.1 : 0.055)))
            shape.strokeBorder(border, lineWidth: isSelected ? 1.5 : 1)
        }
    }

    private var border: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(Color(accent)) }
        return AnyShapeStyle(.primary.opacity(contrast == .increased ? 0.45 : 0))
    }
}

/// One option of a set, drawn as a tile.
struct ChoiceTile<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label
                .frame(maxWidth: .infinity)
                .background(ControlSurface(isSelected: isSelected, isHovered: isHovered))
                .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: isHovered)
        .motion(Motion.quick, value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A row of tiles with two or more columns.
struct TileGrid<Content: View>: View {
    var columns = 2
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.small), count: columns), spacing: Space.small) { content }
    }
}

// MARK: - Segments

/// A few exclusive options in a row, with a selection that slides. VoiceOver sees a normal picker.
struct SegmentBar<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    @Namespace private var namespace

    init(_ title: String, selection: Binding<Value>, options: [(value: Value, label: String)]) {
        self.title = title
        _selection = selection
        self.options = options
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                Segment(label: option.label, isSelected: option.value == selection, namespace: namespace) { selection = option.value }
            }
        }
        .padding(2)
        .background(ControlSurface(cornerRadius: Radius.field + 2))
        .motion(Motion.standard, value: selection)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.segmented)
        }
    }
}

private struct Segment: View {
    let label: String
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected || isHovered ? .primary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Radius.field, style: .continuous)
                            .fill(colorScheme == .dark ? Color.white.opacity(0.17) : .white)
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.14), radius: 1.5, y: 0.5)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Buttons

/// The main action. The label takes black or white, whichever reads better on the accent; the
/// system's prominent style always uses white, which disappears on a yellow light.
struct AccentButtonStyle: ButtonStyle {
    @Environment(\.lightAccent) private var accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color(accent.readableText))
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(Color(accent).opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// Every other action.
struct QuietButtonStyle: ButtonStyle {
    var isDestructive = false
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body)
            .foregroundStyle(isDestructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background(.primary.opacity(configuration.isPressed ? 0.2 : isHovered && isEnabled ? 0.14 : 0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(contrast == .increased ? 0.45 : 0)))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
    }
}

/// A small round button that holds only a symbol.
struct IconButtonStyle: ButtonStyle {
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 26, height: 26)
            .background(.primary.opacity(configuration.isPressed ? 0.18 : isHovered && isEnabled ? 0.12 : 0.07), in: Circle())
            .contentShape(Circle())
            .onHover { isHovered = $0 }
    }
}

/// An action in the middle of text. The system's link style is always blue.
struct TextButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.tint)
            .underline(isHovered)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

extension ButtonStyle where Self == TextButtonStyle {
    static var text: TextButtonStyle { TextButtonStyle() }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var icon: IconButtonStyle { IconButtonStyle() }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    static var quietDestructive: QuietButtonStyle { QuietButtonStyle(isDestructive: true) }
}

extension ButtonStyle where Self == AccentButtonStyle {
    static var accent: AccentButtonStyle { AccentButtonStyle() }
}

/// Label on the left, switch at the right edge.
struct PanelToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            // The switch carries the same label for VoiceOver.
            configuration.label.accessibilityHidden(true)
            Spacer()
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}

// MARK: - Keys

/// A keyboard shortcut as key caps: "⇧", "⌘", "4".
struct KeyCaps: View {
    let symbols: [String]

    init(_ symbols: [String]) { self.symbols = symbols }
    init(_ key: KeyboardKey) { symbols = HIDKeyboardUsage.symbols(of: key) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(symbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 17, minHeight: 17)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(symbols.joined(separator: " "))
    }
}
