import SwiftUI

extension Certainty {
    var title: String {
        switch self {
        case .high: "Seguro"
        case .medium: "Probable"
        case .low: "Desconocido"
        }
    }
    var explanation: String {
        switch self {
        case .high: "Apunta a algo que ya no existe"
        case .medium: "Su programa no está instalado"
        case .low: "No sé de quién es: decide tú"
        }
    }
    var color: Color {
        switch self {
        case .high: .statusGood
        case .medium: .statusWarning
        case .low: .secondary
        }
    }
    var symbol: String {
        switch self {
        case .high: "checkmark.circle.fill"
        case .medium: "circle.lefthalf.filled"
        case .low: "questionmark.circle"
        }
    }
}

private extension Store {
    func isSpared(_ item: Leftover) -> Bool { item.traces.allSatisfy { memory.lessons[$0.path]?.answer == .notJunk } }
}

struct LeftoverList: View {
    @EnvironmentObject private var store: Store
    @Binding var selection: Set<String>
    let uninstall: (Program) -> Void
    @State private var search = ""
    @State private var bySize = true
    @State private var showSmall = false

    private func isMinor(_ item: Leftover) -> Bool {
        item.certainty == .low && item.size.bytes < 1_000_000
    }

    private var sorted: [Leftover] {
        store.leftovers
            .filter { item in search.isEmpty || ([item.name] + item.traces.map(\.path)).contains { $0.localizedCaseInsensitiveContains(search) } }
            .sorted { bySize ? $0.size.bytes > $1.size.bytes : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let pending = sorted.filter { !store.isSpared($0) }
        let minor = pending.filter(isMinor)
        List(selection: $selection) {
            ForEach([Certainty.high, .medium], id: \.self) { level in
                section("\(level.title) · \(level.explanation)", pending.filter { $0.certainty == level })
            }
            // De lo desconocido, lo que más orienta es dónde está.
            let unknown = Dictionary(grouping: pending.filter { $0.certainty == .low && (showSmall || !search.isEmpty || !isMinor($0)) }, by: \.location)
            ForEach(unknown.keys.sorted(), id: \.self) { folder in
                section("\(Certainty.low.title) · \(folder)", unknown[folder] ?? [])
            }
            section("No es basura", sorted.filter(store.isSpared))
        }
        .overlay {
            if store.leftovers.isEmpty {
                if store.scanning { ProgressView("Buscando restos…") } else {
                    ContentUnavailableView("No hay restos", systemImage: "checkmark.circle", description: Text(store.error ?? "Todo lo que veo tiene dueño."))
                }
            } else if sorted.isEmpty {
                if let program = store.installed(search) {
                    ContentUnavailableView {
                        Label("\(program.name) está instalado", systemImage: "checkmark.circle")
                    } description: {
                        Text("Lo suyo no son restos: está en Desinstalar.")
                    } actions: {
                        Button("Ver en Desinstalar") { uninstall(program) }.buttonStyle(PillButtonStyle())
                    }
                } else { ContentUnavailableView.search(text: search) }
            }
        }
        // Lo que deja de verse deja de estar elegido.
        .onChange(of: search) { selection = [] }
        .onChange(of: showSmall) { selection = [] }
        .safeAreaInset(edge: .top) { SearchField(prompt: "Programa o ruta", text: $search) }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading) {
                Text("\(pending.flatMap(\.traces).totalSize.text) localizados").font(.headline)
                Pills(options: [true, false], selection: $bySize) { Text($0 ? "Tamaño" : "Nombre") }
                    .accessibilityElement(children: .contain).accessibilityLabel("Orden")
                if !minor.isEmpty { Toggle("Ver \(minor.count) desconocidos de menos de 1 MB", isOn: $showSmall) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.bar)
        }
    }

    @ViewBuilder private func section(_ title: String, _ items: [Leftover]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    HStack {
                        Image(systemName: item.certainty.symbol).foregroundStyle(item.certainty.color).accessibilityLabel(item.certainty.title)
                        Text(item.name).lineLimit(1)
                        Spacer()
                        if item.traces.contains(where: { store.ticked.contains($0.path) }) { Image(systemName: "checkmark").accessibilityLabel("Marcado") }
                        Text(item.size.text).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .tag(item.id)
                }
            }
        }
    }
}

struct LeftoverDetail: View {
    @EnvironmentObject private var store: Store
    let chosen: Set<String>

    var body: some View {
        Group {
            let items = store.leftovers.filter { chosen.contains($0.id) }
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    header(items).cardStyle().padding([.horizontal, .top], 16)
                    CardList {
                        ForEach(items) { item in
                            CardSection(title: items.count > 1 ? item.name : "", items: item.traces) { trace in
                                TraceRow(trace: trace, ticked: $store.ticked) { answers(trace) }
                            }
                        }
                    }
                    .id(chosen)
                }
            } else {
                ContentUnavailableView("Elige un programa", systemImage: "sparkle.magnifyingglass",
                                       description: Text("Verás qué dejó, dónde está y por qué creo que sobra. Con Mayúsculas o ⌘ eliges varios."))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RemovalBar(traces: store.leftovers.flatMap(\.traces).filter { store.ticked.contains($0.path) && $0.isRemovable })
        }
    }

    private func header(_ items: [Leftover]) -> some View {
        let traces = items.flatMap(\.traces)
        let places = "\(traces.totalSize.text) en \(traces.count) \(traces.count == 1 ? "sitio" : "sitios")"
        return VStack(alignment: .leading, spacing: 8) {
            if items.count == 1, let item = items.first {
                Text(item.name).font(.title3.weight(.semibold))
                Text("\(item.certainty.title): \(item.certainty.explanation.lowercased()). Ocupa \(places).").foregroundStyle(.secondary)
            } else {
                Text("\(items.count) elegidos").font(.title3.weight(.semibold))
                Text("Ocupan \(places).").foregroundStyle(.secondary)
            }
            if traces.count > 1 {
                let free = traces.filter { $0.isRemovable && $0.isHarmless && store.memory.lessons[$0.path] == nil }.map(\.path)
                HStack {
                    Button("Marcar todos") { store.ticked.formUnion(free) }.disabled(store.ticked.isSuperset(of: free))
                    Button("Desmarcar todos") { store.ticked.subtract(traces.map(\.path)) }.disabled(store.ticked.isDisjoint(with: traces.map(\.path)))
                    Button("No son basura") { store.learn(.notJunk, traces.map(\.path).filter { store.memory.lessons[$0]?.answer.isOwner != true }) }
                }
                .buttonStyle(PillButtonStyle())
                if free.count < traces.count {
                    Text("«Marcar todos» se salta \(traces.count - free.count): tienen avisos, pueden tener datos tuyos o dijiste que no son basura. Márcalos uno a uno.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func answers(_ trace: Trace) -> some View {
        let spared = store.memory.lessons[trace.path]?.answer == .notJunk
        return HStack(spacing: 14) {
            // Pulsarlo otra vez lo olvida.
            Button("No es basura", systemImage: spared ? "checkmark.circle.fill" : "circle") { store.learn(spared ? nil : .notJunk, [trace.path]) }
                .buttonStyle(.plain)
            Menu("Es de…") {
                ForEach(store.programs.filter { $0.kind != .app || $0.isInApplications }) { program in
                    Button(program.name) { store.learn(.belongs(key: program.key, name: program.name), [trace.path]) }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
