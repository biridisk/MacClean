import SwiftUI

struct ProgramList: View {
    @EnvironmentObject private var store: Store
    @Binding var selection: String?
    @State private var search = ""

    private func matching(_ filter: (Program) -> Bool) -> [Program] {
        store.programs.filter { filter($0) && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)) }
    }

    var body: some View {
        List(selection: $selection) {
            section("Aplicaciones", matching(\.canUninstall))
            section("Homebrew", matching { $0.kind == .homebrew })
            section("Python (pipx)", matching { $0.kind == .pipx })
        }
        .safeAreaInset(edge: .top) { SearchField(prompt: "Programa", text: $search) }
        .overlay { if store.programs.isEmpty, store.scanning { ProgressView("Mirando qué tienes instalado…") } }
    }

    @ViewBuilder private func section(_ title: String, _ programs: [Program]) -> some View {
        if !programs.isEmpty {
            Section("\(title) (\(programs.count))") {
                ForEach(programs) { program in
                    HStack { ProgramIcon(program: program).frame(width: 20, height: 20); Text(program.name).lineLimit(1) }.tag(program.id)
                }
            }
        }
    }
}

private extension Program {
    /// Las de Apple que vienen con macOS están en /System y no se pueden quitar.
    var canUninstall: Bool { isInApplications && bundleID != "com.apple.Safari" && bundleID != Bundle.main.bundleIdentifier }
}

private struct ProgramIcon: View {
    let program: Program

    var body: some View {
        if program.kind == .app {
            Image(nsImage: NSWorkspace.shared.icon(forFile: program.path)).resizable()
        } else {
            Image(systemName: program.kind == .homebrew ? "mug" : "terminal").foregroundStyle(.secondary)
        }
    }
}

struct UninstallDetail: View {
    @EnvironmentObject private var store: Store
    let id: String?

    var body: some View {
        if let program = store.programs.first(where: { $0.id == id }) {
            // Una vista nueva por programa y por búsqueda: nunca quedan casillas de lo anterior.
            ProgramFootprint(program: program).id("\(program.id)#\(store.scanNumber)")
        } else {
            ContentUnavailableView("Elige un programa", systemImage: "trash",
                                   description: Text("Verás todo lo que dejaría. También puedes arrastrar aquí una app desde el Finder."))
        }
    }
}

private struct ProgramFootprint: View {
    @EnvironmentObject private var store: Store
    let program: Program
    @State private var footprint: Store.Footprint?
    @State private var ticked: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                ProgramIcon(program: program).scaledToFit().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(program.name).font(.title3.weight(.semibold))
                    if let footprint {
                        Text("Ocupa \(footprint.traces.totalSize.text) en \(footprint.traces.count) \(footprint.traces.count == 1 ? "sitio" : "sitios").").foregroundStyle(.secondary)
                        if !footprint.companions.isEmpty {
                            Label("Quedan otros programas del mismo fabricante (\(Set(footprint.companions).sorted().joined(separator: ", "))): lo que comparten no sale en la lista.", systemImage: "info.circle")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .cardStyle()
            .padding([.horizontal, .top], 16)
            if let footprint {
                CardList {
                    let others = footprint.traces.filter { $0.path != program.path }
                    section("El programa", "", footprint.traces.filter { $0.path == program.path })
                    section("Ajustes, cachés y registros", "Vienen marcados, salvo los que tienen algún aviso.", others.filter { !$0.mayHoldData })
                    section("Puede tener datos tuyos", "No viene marcado: míralo antes de decidir.", others.filter(\.mayHoldData))
                }
            } else {
                ProgressView("Calculando qué dejaría…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RemovalBar(
                traces: footprint?.traces.filter { ticked.contains($0.path) && $0.isRemovable } ?? [], program: program,
                blocked: blocked
            )
        }
        .task {
            guard let found = await store.footprint(of: program), !Task.isCancelled else { return }
            ticked = found.suggested
            footprint = found
        }
    }

    private var blocked: String? {
        guard let footprint, ticked.contains(program.path) else { return nil }
        if footprint.traces.contains(where: { $0.path == program.path && !$0.isRemovable }) { return "El programa es del sistema y no se puede quitar desde aquí" }
        return footprint.dependents.isEmpty ? nil : "Lo necesitan: \(footprint.dependents.joined(separator: ", "))"
    }

    private func section(_ title: String, _ note: String, _ traces: [Trace]) -> some View {
        CardSection(title: title, note: note, items: traces) { trace in
            TraceRow(trace: trace, ticked: $ticked) {
                if let answer = store.memory.lessons[trace.path]?.answer {
                    Label("Tu respuesta: \(answer.text.lowercased())", systemImage: "graduationcap").font(.callout)
                }
            }
        }
    }
}
