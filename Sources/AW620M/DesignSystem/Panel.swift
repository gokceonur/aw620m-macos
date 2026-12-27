import SwiftUI

/// The scrolling content of one tab.
struct PanelScroll<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.section) { content }
                .padding(.horizontal, Space.large)
                .padding(.top, Space.small)
                .padding(.bottom, Space.section)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// A titled group. No card around it: only things to click get a surface.
struct PanelSection<Content: View, Accessory: View>: View {
    let title: String
    let content: Content
    let accessory: Accessory

    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.title = title
        self.content = content()
        self.accessory = accessory()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.sectionTitle).accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
            }
            content
        }
    }
}

/// Explanatory text below a control.
struct PanelNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.note)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A name with its value, for facts that cannot be changed.
struct FactRow: View {
    let title: String
    let value: String

    init(_ title: String, _ value: String?) {
        self.title = title
        self.value = value ?? "—"
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .font(.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Shown where a list would be, while there is nothing in it.
struct EmptyPanel<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Space.small) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tint)
                .padding(.bottom, Space.tight)
                .accessibilityHidden(true)
            Text(title).font(.panelTitle)
            Text(message)
                .font(.label)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actions.padding(.top, Space.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.large)
        .padding(.vertical, 30)
        .background(ControlSurface(cornerRadius: Radius.card))
    }
}
