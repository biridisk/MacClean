import SwiftUI

@MainActor
final class Store: ObservableObject {
    @Published private(set) var leftovers: [Leftover] = []
    @Published private(set) var programs: [Program] = []
    @Published private(set) var unreadable: [String] = []
    @Published private(set) var scanning = false
    @Published var error: String?
    @Published private(set) var memory = Memory()
    @Published private(set) var freeSpace: Int64 = 0
    /// Cambia con cada búsqueda: lo calculado con la anterior ya no vale.
    @Published private(set) var scanNumber = 0
    /// Lo marcado en Restos para llevar a la Papelera. No se guarda: cada vez se decide de nuevo.
    @Published var ticked: Set<String> = []

    /// Hay una retirada abierta: buscar ahora cerraría su ventana a medias.
    @Published var reviewing = false
    var canScan: Bool { !scanning && !reviewing }

    /// Prueba en marcha, aunque se haya cerrado la app o reiniciado el Mac.
    @Published private(set) var trial: Trial?
    /// Sigue aquí aunque se cambie de pantalla.
    @Published var trialReview: Trial.Review?
    @Published private(set) var comparing = false
    /// Hay una prueba guardada que no se entiende. No se empieza otra encima sin decirlo.
    @Published private(set) var trialProblem: String?

    private var detector: Detector?
    private var interpretation = 0

    init() {
        do { trial = try Trial.saved() } catch { trialProblem = error.localizedDescription }
    }

    func startTrial() async {
        comparing = true
        defer { comparing = false }
        do {
            trial = try await Task.detached(priority: .userInitiated) {
                let reader = DiskReader()
                let trial = Trial(inventory: try .load(reader), reader)
                try trial.save()
                return trial
            }.value
        } catch { self.error = error.localizedDescription }
    }

    func compareTrial() async {
        guard let trial else { return }
        let lessons = memory.lessons
        comparing = true
        defer { comparing = false }
        do {
            trialReview = try await Task.detached(priority: .userInitiated) {
                let reader = DiskReader()
                var result = trial.compare(with: try .load(reader), reader, lessons: lessons)
                result.traces = Self.measured(result.traces, knownSizes: [:])
                return Trial.Review(result)
            }.value
        } catch { self.error = error.localizedDescription }
    }

    /// Lo confirmado se aprende como «Es de…»: saldrá al desinstalarlo, o en Restos si ya no está.
    func finishTrial(_ review: Trial.Review) async {
        do {
            try memory.learn(.belongs(key: review.owner?.key ?? "prueba:\(review.name)", name: review.name), paths: review.ticked, seenInTrial: true)
            try Trial.discard()
            trial = nil
            trialReview = nil
            await scan()
        } catch { self.error = error.localizedDescription }
    }

    func cancelTrial() {
        do { try Trial.discard(); trial = nil; trialReview = nil; trialProblem = nil } catch { self.error = error.localizedDescription }
    }

    func scan() async {
        guard canScan else { return }
        scanning = true
        defer { scanning = false }
        do {
            let (detector, unreadable) = try await Task.detached(priority: .userInitiated) {
                let reader = DiskReader()
                return (Detector(snapshot: Snapshot(reader), inventory: try .load(reader)), reader.unreadable)
            }.value
            self.detector = detector
            // Lo de Apple lo protege macOS y no se propone nunca: no hace falta verlo.
            self.unreadable = unreadable.filter { !$0.contains("/com.apple.") }
            programs = detector.inventory.programs.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            error = nil
            await interpret(knownSizes: [:])
        } catch {
            // Sin una búsqueda fiable no se deja a la vista, ni marcado, nada de la anterior.
            interpretation += 1
            detector = nil
            leftovers = []
            programs = []
            self.error = error.localizedDescription
        }
        ticked.formIntersection(leftovers.flatMap(\.traces).map(\.path))
        updateFreeSpace()
        scanNumber += 1
    }

    struct Footprint {
        let traces: [Trace]
        let suggested: Set<String>
        let dependents: [String]
        let companions: [String]
    }

    /// El programa y todo lo que quedaría huérfano sin él.
    func footprint(of program: Program) async -> Footprint? {
        guard let detector = taughtDetector else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let itself = Trace(path: program.path, proof: "El propio programa", certainty: .high)
            let traces = Self.measured([itself] + detector.footprint(of: program), knownSizes: [:])
            let suggested = traces.filter { $0.path == program.path || detector.isSafeToSuggest($0) }
            return Footprint(traces: traces, suggested: Set(suggested.map(\.path)), dependents: detector.dependents(on: program),
                             companions: detector.inventory.companions(of: program).map(\.name))
        }.value
    }

    /// Lo quitado desaparece en el acto, sin esperar a otra búsqueda.
    func forget(_ removed: [String]) {
        func isGone(_ path: String) -> Bool { removed.contains { path.isInside($0) } }
        leftovers = leftovers.compactMap { item in
            var item = item
            item.traces.removeAll { isGone($0.path) }
            return item.traces.isEmpty ? nil : item
        }
        programs.removeAll { isGone($0.path) }
        ticked = ticked.filter { !isGone($0) }
        updateFreeSpace()
    }

    private func updateFreeSpace() {
        freeSpace = (try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0
    }

    /// Justo antes de quitar: ¿sigue siendo solo suyo, o sin dueño? Puede haberse instalado algo con la ventana abierta.
    func stillHolds(_ traces: [Trace], of program: Program?) async throws -> Bool {
        guard let snapshot = detector?.snapshot else { throw Failed("No tengo una búsqueda reciente. Cancela y vuelve a buscar.") }
        let lessons = memory.lessons
        return try await Task.detached(priority: .userInitiated) {
            let now = Detector(snapshot: snapshot, inventory: try .load(DiskReader()), lessons: lessons)
            let valid = program.map { [$0.path] + now.footprint(of: $0).map(\.path) } ?? now.leftovers().flatMap(\.traces).map(\.path)
            return Set(traces.map(\.path)).isSubset(of: valid)
        }.value
    }

    /// `answer` nil: se olvida.
    func learn(_ answer: Memory.Answer?, _ paths: [String]) {
        let ownersBefore = paths.contains { memory.lessons[$0]?.answer.isOwner == true }
        do { try memory.learn(answer, paths: paths) } catch { self.error = error.localizedDescription; return }
        ticked.subtract(paths)
        // Solo enseñar un dueño cambia qué es un resto; lo demás cambia cómo se presenta.
        guard ownersBefore || answer?.isOwner == true else { return }
        let sizes = Dictionary(leftovers.flatMap(\.traces).map { ($0.path, $0.size) }) { first, _ in first }
        Task { await interpret(knownSizes: sizes) }
    }

    /// Programa instalado al que se refiere un nombre o una ruta: lo suyo no son restos.
    func installed(_ text: String) -> Program? {
        let label = Snapshot.label(of: text.trimmingCharacters(in: .whitespaces))
        guard label.count >= 3 else { return nil }
        return programs.first { program in
            (program.kind != .app || program.isInApplications) && [program.name, program.bundleID ?? ""].contains { $0.localizedCaseInsensitiveContains(label) }
        }
    }

    private var taughtDetector: Detector? {
        guard var detector else { return nil }
        detector.lessons = memory.lessons
        return detector
    }

    private func interpret(knownSizes: [String: DiskSize]) async {
        guard let detector = taughtDetector else { return }
        interpretation += 1
        let mine = interpretation
        let found = await Task.detached(priority: .userInitiated) {
            detector.leftovers().compactMap { item in
                // La foto del disco es de la última búsqueda: lo quitado desde entonces ya no está.
                let traces = item.traces.filter(\.path.isPresent)
                return traces.isEmpty ? nil : Leftover(id: item.id, name: item.name, traces: Self.measured(traces, knownSizes: knownSizes))
            }
        }.value
        // Si mientras tanto ha empezado otra, manda la más reciente.
        if mine == interpretation { leftovers = found }
    }

    nonisolated private static func measured(_ traces: [Trace], knownSizes: [String: DiskSize]) -> [Trace] {
        traces.map { trace in
            var trace = trace
            trace.size = knownSizes[trace.path] ?? .measure(trace.path)
            return trace
        }.sorted { $0.size.bytes > $1.size.bytes }
    }
}
