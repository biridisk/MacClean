import SwiftUI

struct TrialSteps: View {
    @EnvironmentObject private var store: Store
    @State private var cancelling = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            step(1, "Antes de instalar", "Apunto todo lo que hay ahora.", current: store.trial == nil)
            step(2, "Instala y prueba", "Instala el programa, ábrelo y úsalo un poco: muchas cosas se crean al usarlo. Puedes cerrar MacClean o reiniciar.",
                 current: store.trial != nil && store.trialReview == nil)
            step(3, "Revisa", "Te enseño lo que ha aparecido. Lo que confirmes saldrá al desinstalarlo.", current: store.trialReview != nil)
            Spacer()
            if store.trial != nil { Button("Cancelar la prueba…") { cancelling = true }.buttonStyle(PillButtonStyle()).disabled(store.comparing) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .confirmationDialog("¿Cancelar la prueba?", isPresented: $cancelling) {
            Button("Cancelar la prueba", role: .destructive) { store.cancelTrial() }
            Button("Seguir probando", role: .cancel) {}
        } message: {
            Text("Olvidaré lo que había antes de empezar y ya no podré decirte qué ha aparecido. No se borra ningún archivo tuyo.")
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String, current: Bool) -> some View {
        HStack(alignment: .top) {
            Image(systemName: "\(number).circle\(current ? ".fill" : "")").font(.title2).foregroundStyle(current ? Color.brand : .secondary)
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardStyle()
    }
}

struct TrialDetail: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        if store.comparing {
            ProgressView("Mirando qué hay en el disco…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let problem = store.trialProblem {
            ContentUnavailableView {
                Label("No puedo leer la prueba guardada", systemImage: "exclamationmark.triangle")
            } description: {
                Text(problem)
            } actions: {
                Button("Descartarla") { store.cancelTrial() }.buttonStyle(PillButtonStyle())
            }
        } else if let review = Binding($store.trialReview) {
            TrialReview(review: review)
        } else if let trial = store.trial {
            ContentUnavailableView {
                Label("Prueba en marcha", systemImage: "testtube.2")
            } description: {
                Text("Empezada \(trial.started.formatted(date: .long, time: .shortened)). Cuando hayas instalado y usado el programa, vuelve aquí.")
                if !trial.unreadable.isEmpty { Text("No pude leer \(trial.unreadable.count) sitios: lo que aparezca ahí no lo veré.") }
            } actions: {
                Button("Ver qué ha aparecido") { Task { await store.compareTrial() } }.buttonStyle(PillButtonStyle())
            }
        } else {
            ContentUnavailableView {
                Label("¿Vas a probar algo?", systemImage: "testtube.2")
            } description: {
                Text("Empieza aquí antes de instalarlo. Después sabré qué dejó, sin tener que deducirlo.")
            } actions: {
                Button("Empezar la prueba") { Task { await store.startTrial() } }.buttonStyle(PillButtonStyle())
            }
        }
    }
}

private struct TrialReview: View {
    @EnvironmentObject private var store: Store
    @Binding var review: Trial.Review

    var body: some View {
        let result = review.result
        let groups = Dictionary(grouping: result.traces) { result.origin(of: $0, for: review.owner) }
        let installed = result.before.programs.filter(\.isInApplications).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ha aparecido esto").font(.title3.weight(.semibold))
                Text(result.programs.isEmpty ? "No veo ningún programa nuevo." : "Programas nuevos: \(result.programs.map(\.name).sorted().joined(separator: ", ")).")
                    .foregroundStyle(.secondary)
                Picker("Es de", selection: $review.ownerID) {
                    ForEach(result.programs) { Text($0.name).tag($0.id) }
                    Divider()
                    ForEach(installed) { Text($0.name).tag($0.id) }
                    Divider()
                    Text("Otra cosa, sin programa instalado").tag("")
                }
                .fixedSize()
                if !result.unreadable.isEmpty {
                    Label("No he podido leer \(result.unreadable.count) sitios: ahí puede haber algo que no ves.", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.warning).help(result.unreadable.map(\.abbreviated).joined(separator: "\n"))
                }
                if review.owner == nil { TextField("Ponle un nombre. Saldrá en Restos con él.", text: $review.customName).textFieldStyle(.roundedBorder).frame(maxWidth: 360) }
            }
            .cardStyle()
            .padding([.horizontal, .top], 16)
            if result.traces.isEmpty {
                ContentUnavailableView("No ha aparecido nada más", systemImage: "checkmark.circle", description: Text("Solo veo cosas nuevas, no cambios dentro de archivos que ya estaban."))
            } else {
                CardList {
                    section("Lleva su nombre", groups[.program] ?? [])
                    section("Apareció a la vez, pero puede ser tuyo o de otro: marca solo lo que sepas que es suyo", groups[.unknown] ?? [])
                    section("Parece de otro programa que ya tenías", groups[.other] ?? [])
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button("Seguir probando") { store.trialReview = nil }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Text("\(review.ticked.count) marcados").foregroundStyle(.secondary)
                Button("Recordar y terminar") { Task { await store.finishTrial(review) } }
                    .buttonStyle(PillButtonStyle())
                    .disabled((!review.ticked.isEmpty && review.name.isEmpty) || !store.canScan)
            }
            .padding(12)
            .background(.bar)
        }
    }

    private func section(_ title: String, _ traces: [Trace]) -> some View {
        CardSection(title: title, items: traces) { TraceRow(trace: $0, ticked: $review.ticked) { EmptyView() } }
    }
}
