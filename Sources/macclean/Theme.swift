import SwiftUI

// El diseño de MacDiag: mismos colores, píldoras y tarjetas. Si cambia allí (App/Palette, Pills y LiveCards), cambia aquí.

extension Color {
    static let brand = Color(light: 0x257DE0, dark: 0x338CED)
    // Los de estado van siempre con su icono.
    static let statusGood = Color(light: 0x0AAC23, dark: 0x0AAC23)
    static let statusWarning = Color(light: 0xFBB315, dark: 0xFBB315)
    static let statusCritical = Color(light: 0xDC3C3D, dark: 0xDC3C3D)

    private init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// El selector de toda la app, con todas las opciones a la vista.
struct Pills<Option: Hashable, Content: View>: View {
    let options: [Option]
    @Binding var selection: Option
    /// ⌘1, ⌘2…
    var shortcuts = false
    @ViewBuilder let label: (Option) -> Content
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                let chosen = selection == option
                Button { withAnimation(.snappy(duration: 0.2)) { selection = option } } label: {
                    label(option)
                        .font(.callout.weight(chosen ? .semibold : .regular))
                        .foregroundStyle(chosen ? Color.primary : Color.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background {
                            if chosen {
                                Capsule().fill(Color.brand.opacity(0.28)).matchedGeometryEffect(id: "elegida", in: space)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(shortcuts ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.quaternary.opacity(0.5), in: Capsule())
        .fixedSize()
    }
}

/// El botón de toda la app, a juego con las píldoras.
struct PillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.brand.opacity(configuration.isPressed ? 0.5 : 0.28), in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.4)
    }
}

/// Un aviso: el color solo en el icono, para que el texto se lea igual en claro y en oscuro.
struct StatusLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        Label { configuration.title } icon: { configuration.icon.foregroundStyle(color) }.labelStyle(.titleAndIcon)
    }
}

extension LabelStyle where Self == StatusLabelStyle {
    static var warning: Self { .init(color: .statusWarning) }
    static var critical: Self { .init(color: .statusCritical) }
}

extension View {
    func cardStyle(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Un bloque con título.
struct TitledCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.callout.weight(.semibold)).foregroundStyle(Color.brand)
            content
        }
        .cardStyle(padding: 12)
    }
}

/// Una columna de tarjetas con desplazamiento.
struct CardList<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 10) { content }.padding(padding) }
    }
}

/// Un grupo dentro de `CardList`, con una tarjeta por elemento. Sin elementos no se ve.
struct CardSection<Item: Identifiable, Row: View>: View {
    var title = ""
    var note = ""
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        if !items.isEmpty {
            if !title.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold))
                    if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary) }
                }
                .padding(.top, 6)
            }
            ForEach(items) { row($0).cardStyle(padding: 12) }
        }
    }
}
