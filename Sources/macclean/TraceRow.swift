import SwiftUI

/// Un hallazgo: casilla, ruta, prueba, avisos, tamaño y acceso al Finder. `extra` añade lo propio de cada pantalla.
struct TraceRow<Extra: View>: View {
    let trace: Trace
    @Binding var ticked: Set<String>
    @ViewBuilder let extra: Extra

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle(trace.path.abbreviated, isOn: Binding(
                get: { ticked.contains(trace.path) },
                set: { if $0 { ticked.insert(trace.path) } else { ticked.remove(trace.path) } }
            ))
            .labelsHidden()
            .disabled(!trace.isRemovable)
            VStack(alignment: .leading, spacing: 4) {
                Text(trace.path.abbreviated).textSelection(.enabled)
                Text(trace.proof).font(.callout).foregroundStyle(.secondary)
                if let warning = trace.warning { Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).labelStyle(.warning) }
                if trace.mayHoldData { DataLabel() }
                if !trace.isRemovable {
                    Label("Es del sistema: no se quita desde aquí", systemImage: "lock").font(.callout).foregroundStyle(.secondary)
                } else if trace.needsAdmin {
                    Label("Pedirá tu contraseña", systemImage: "lock").font(.callout).foregroundStyle(.secondary)
                }
                extra
            }
            Spacer(minLength: 12)
            Text(trace.size.text).monospacedDigit()
            FinderButton(path: trace.path)
        }
        .contextMenu {
            Button("Ver en Finder") { Finder.reveal(trace.path) }
            Button("Copiar ruta") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(trace.path, forType: .string)
            }
        }
    }
}

struct DataLabel: View {
    var body: some View { Label("Puede tener datos tuyos", systemImage: "doc.on.doc").font(.callout).labelStyle(.warning) }
}

enum Finder {
    static func reveal(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
}

struct FinderButton: View {
    let path: String

    var body: some View {
        let present = path.isPresent
        Button("Ver en Finder", systemImage: "folder") { Finder.reveal(path) }
            .buttonStyle(.plain)
            .labelStyle(.titleAndIcon)
            .foregroundStyle(.secondary)
            .disabled(!present)
            .help(present ? "Abre su carpeta con el elemento seleccionado" : "Ya no existe")
    }
}

/// Barra con lo marcado y el único botón que quita cosas.
struct RemovalBar: View {
    @EnvironmentObject private var store: Store
    let traces: [Trace]
    var program: Program?
    /// Motivo por el que no se puede quitar ahora.
    var blocked: String?
    @State private var plan: Plan?

    struct Plan: Identifiable {
        let id = UUID()
        let traces: [Trace]
        let program: Program?
    }

    var body: some View {
        HStack {
            if let blocked { Label(blocked, systemImage: "hand.raised.fill").labelStyle(.warning) }
            Spacer()
            Text(traces.isEmpty ? "Nada marcado" : "\(traces.count) marcados · \(traces.totalSize.text)").foregroundStyle(.secondary)
            Button("Revisar y quitar…") { plan = Plan(traces: traces.withoutNested, program: program) }
                .buttonStyle(PillButtonStyle())
                .disabled(traces.isEmpty || blocked != nil || store.scanning)
        }
        .padding(12)
        .background(.bar)
        .sheet(item: $plan) { RemovalSheet(plan: $0) }
    }
}

/// Enseña la lista completa antes de quitar nada y, después, qué ha pasado con cada cosa.
private struct RemovalSheet: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let plan: RemovalBar.Plan
    @State private var working = false
    @State private var outcome: Remover.Outcome?
    @State private var running: [String] = []
    @State private var problem: String?

    /// Homebrew y pipx no pasan por la Papelera.
    private var package: Program? {
        plan.program.flatMap { program in program.kind != .app && plan.traces.contains { $0.path == program.path } ? program : nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let outcome { result(outcome) } else { review }
        }
        .padding(20)
        .frame(width: 620, height: 460)
        .interactiveDismissDisabled(working)
        .onAppear { store.reviewing = true; checkRunning() }
        .onDisappear {
            store.reviewing = false
            // Antes no: la pantalla del programa desaparecería, y esta ventana con ella.
            if let outcome { store.forget(outcome.removed) }
            // Sin un programa puede haber restos nuevos; quitar restos no cambia nada más.
            if outcome != nil, plan.program != nil { Task { await store.scan() } }
        }
    }

    @ViewBuilder private var review: some View {
        let admin = plan.traces.filter(\.needsAdmin).count
        Text("Vas a quitar \(plan.traces.count) elementos (\(plan.traces.totalSize.text))").font(.title3.weight(.semibold))
        CardList(padding: 0) {
            CardSection(items: plan.traces) { trace in
                VStack(alignment: .leading) {
                    HStack { Text(trace.path.abbreviated); Spacer(); Text(trace.size.text).foregroundStyle(.secondary) }
                    if let warning = trace.warning { Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).labelStyle(.warning) }
                    if trace.mayHoldData { DataLabel() }
                }
            }
        }
        Text("Van a la Papelera y puedes recuperarlos desde ella. El espacio se libera al vaciarla.")
        if let package {
            Label("\(package.name) se desinstala con \(package.kind == .homebrew ? "Homebrew" : "pipx"), sin pasar por la Papelera. Para recuperarlo hay que reinstalarlo.", systemImage: "info.circle")
        }
        if admin > 0 { Label("macOS pedirá tu contraseña para \(admin) de ellos. En la Papelera estarán dentro de una carpeta «MacClean», cada uno con su ruta original.", systemImage: "lock") }
        if !running.isEmpty {
            HStack {
                Label("Sigue abierto: \(running.joined(separator: ", ")). Ciérralo para continuar.", systemImage: "exclamationmark.triangle.fill").labelStyle(.warning)
                Button("Comprobar otra vez", action: checkRunning).buttonStyle(PillButtonStyle())
            }
        }
        if let problem { Label(problem, systemImage: "xmark.octagon.fill").labelStyle(.critical) }
        HStack {
            if working { ProgressView().controlSize(.small); Text("Quitando…") }
            Spacer()
            Button("Cancelar", role: .cancel) { dismiss() }
                .buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 8)
                .keyboardShortcut(.cancelAction).disabled(working)
            Button("Quitar") { Task { await remove() } }.buttonStyle(PillButtonStyle()).disabled(working || !running.isEmpty)
        }
    }

    @ViewBuilder private func result(_ outcome: Remover.Outcome) -> some View {
        let untouched = plan.traces.count - outcome.removed.count - outcome.failures.count
        Text(outcome.failures.isEmpty ? "Hecho: \(outcome.removed.count) elementos quitados" : "No se ha podido quitar todo").font(.title3.weight(.semibold))
        CardList(padding: 0) {
            CardSection(title: "Han fallado", items: outcome.failures) { failure in
                VStack(alignment: .leading) {
                    Text(failure.path.abbreviated)
                    Label(failure.reason, systemImage: "xmark.octagon.fill").font(.callout).labelStyle(.critical).textSelection(.enabled)
                }
            }
            if !outcome.removed.isEmpty { TitledCard(title: "Quitados") { ForEach(outcome.removed, id: \.self) { Text($0.abbreviated) } } }
        }
        if untouched > 0 { Text("Los otros \(untouched) no se han tocado.") }
        HStack {
            Button("Abrir la Papelera") { NSWorkspace.shared.open(URL(fileURLWithPath: "~/.Trash".expanded)) }
            Spacer()
            Button("Cerrar") { dismiss() }.keyboardShortcut(.defaultAction)
        }
        .buttonStyle(PillButtonStyle())
    }

    private func checkRunning() {
        do {
            running = try Remover.running(in: plan.traces.map(\.path) + [plan.program?.path].compactMap { $0 })
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func remove() async {
        checkRunning()
        guard running.isEmpty, problem == nil else { return }
        working = true
        defer { working = false }
        do {
            if try await !store.stillHolds(plan.traces, of: plan.program) {
                problem = "Algo ha cambiado desde la última búsqueda y alguno de estos ahora lo usa otro programa. Cancela y vuelve a buscar."
                return
            }
            outcome = await Remover.remove(plan.traces, of: plan.program)
        } catch { problem = error.localizedDescription }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text).textFieldStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: Capsule())
        .padding(10)
        .background(.bar)
    }
}
