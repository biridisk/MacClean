import Foundation

/// Interpreta la foto del disco frente a lo instalado. No toca nada.
struct Detector {
    let snapshot: Snapshot
    let inventory: Inventory
    var lessons: [String: Memory.Lesson] = [:]

    func leftovers() -> [Leftover] {
        Dictionary(grouping: traces(inventory)) { $0.owner.normalized }.map { key, items in
            let known = Catalog.programs.first { $0.name.normalized == key }
            return Leftover(id: key, name: known?.name ?? items[0].owner, traces: items.map(\.trace).withoutNested)
        }
    }

    /// Lo que dejaría un programa: lo que pasa a ser huérfano si se da por quitado.
    func footprint(of program: Program) -> [Trace] {
        let already = Set(traces(inventory).map(\.trace.path))
        let after = traces(inventory.without(program)).map(\.trace).filter { !already.contains($0.path) && !$0.path.isInside(program.path) }
        let copies = inventory.programs.filter { $0.key == program.key && $0.path != program.path }
        return after.withoutNested.map { $0.warned(copies.first.map { "Tienes otra copia que también lo usa: \($0.path.abbreviated)" }) }
    }

    /// Lo que se puede marcar de antemano al desinstalar: ni datos, ni dudas, ni lo que el usuario dijo que no es basura.
    func isSafeToSuggest(_ trace: Trace) -> Bool {
        trace.isHarmless && lessons[trace.path]?.answer != .notJunk
    }

    /// Qué dejaría de funcionar sin él.
    func dependents(on program: Program) -> [String] {
        guard program.kind == .homebrew else { return [] }
        let pipx = program.name == "pipx" ? inventory.programs.filter { $0.kind == .pipx }.map(\.name) : []
        return pipx + snapshot.environments.filter { $0.base.isInside(program.path) }.map(\.path.abbreviated)
    }

    private typealias Owned = (owner: String, trace: Trace)

    private func traces(_ inventory: Inventory) -> [Owned] {
        // Lo que tiene su propia regla no se juzga además por el nombre.
        let claimed = Set(snapshot.catalog.flatMap(\.paths) + snapshot.environments.map(\.path))
        let found = fromReferences(inventory) + fromCatalog(inventory)
            + snapshot.entries.filter { !claimed.contains($0.path) }.compactMap { fromEntry($0, inventory) }
            + fromEnvironments(inventory)
        // Un arranque puede salir por su nombre y por su destino: vale la primera prueba, que es la más fuerte.
        var seen = Set<String>()
        let spared = lessons.values.filter { $0.protects(inventory) && $0.path.isPresent }
        return (found.filter { lessons[$0.trace.path]?.answer.isOwner != true } + fromLessons(inventory))
            .filter { seen.insert($0.trace.path).inserted }
            .map { ($0.owner, cautioned($0.trace, spared, inventory)) }
    }

    /// Motivos para pensárselo que valen para cualquier hallazgo, venga de donde venga.
    private func cautioned(_ trace: Trace, _ spared: [Memory.Lesson], _ inventory: Inventory) -> Trace {
        let inner = spared.first { $0.path != trace.path && $0.path.isInside(trace.path) }
        // Un arranque y su ayudante se llaman igual; si lanza otra cosa, puede ser un guion propio.
        let launched = snapshot.references.first {
            $0.path == trace.path && $0.target.isPresent && !inventory.isMissing($0.target) && Snapshot.label(of: $0.target) != Snapshot.label(of: trace.path)
        }
        let program = inventory.programs.first { ($0.kind != .app || $0.isInApplications) && $0.path != trace.path && $0.path.isInside(trace.path) }
        return trace.warned(program.map { "Dentro está \($0.name), que sigue instalado" },
                            inner.map { "Dentro está \($0.path.abbreviated), y me dijiste: \($0.answer.text.lowercased())" },
                            launched.map { "Apunta a \($0.target.abbreviated), que sigue existiendo" })
    }

    private func fromLessons(_ inventory: Inventory) -> [Owned] {
        lessons.values.compactMap { lesson in
            guard case .belongs(_, let name) = lesson.answer, lesson.path.isPresent, !lesson.protects(inventory) else { return nil }
            let label = Snapshot.label(of: lesson.path)
            let shared = inventory.uses(label) || inventory.holdsCommand(lesson.path) || Catalog.isSystem(label)
            return (name, Trace(path: lesson.path, proof: lesson.seenInTrial == true ? "Apareció mientras probabas \(name)" : "Me dijiste que es de \(name)",
                                certainty: .medium, warning: shared ? "También parece usarlo otro programa instalado" : nil))
        }
    }

    private func fromReferences(_ inventory: Inventory) -> [Owned] {
        snapshot.references.filter { inventory.isMissing($0.target) }.map { reference in
            let app = reference.target.split(separator: "/").first { $0.hasSuffix(".app") }
            let state = inventory.removed.isEmpty ? ", que ya no existe" : ""
            return (app.map { String($0.dropLast(4)) } ?? "Enlaces rotos sueltos",
                    Trace(path: reference.path, proof: "\(reference.what) \(reference.target.abbreviated)\(state)", certainty: .high))
        }
    }

    private func fromCatalog(_ inventory: Inventory) -> [Owned] {
        snapshot.catalog.filter { !inventory.has($0.known) }.flatMap { known, paths in
            let state = inventory.removed.isEmpty ? ", que no está instalado" : ""
            return paths.map {
                (known.name, Trace(path: $0, proof: "Es de \(known.name)\(state)", certainty: .medium, warning: known.warning))
            }
        }
    }

    private func fromEntry(_ entry: Snapshot.Entry, _ inventory: Inventory) -> Owned? {
        let label = entry.label
        guard !inventory.holdsCommand(entry.path) else { return nil }
        if Inventory.isID(label) {
            let known = Catalog.programs.first { $0.ids.contains { Inventory.covers($0, label) } }
            let owner = known?.name ?? name(inID: label)
            let lowered = label.lowercased()
            guard !Catalog.systemIDs.contains(where: lowered.hasPrefix), !lowered.contains("com.apple."),
                  !(known.map(inventory.has) ?? false), !inventory.usesID(label, owner: owner) else { return nil }
            if inventory.removed.isEmpty {
                return (owner, Trace(path: entry.path, proof: "Ningún programa instalado usa «\(label)»", certainty: .medium))
            }
            let warning = known != nil || inventory.removedOwns(label) || inventory.removedOwnsName(owner) ? nil
                : "Es de otro programa del mismo fabricante, del que no queda nada más instalado"
            return (owner, Trace(path: entry.path, proof: "Su identificador es «\(label)»", certainty: .medium, warning: warning))
        }
        let known = Catalog.programs.first { $0.name.normalized == label.normalized }
        guard entry.namedAfterOwner, !(known.map(inventory.has) ?? false), !Catalog.systemNames.contains(label.normalized), !inventory.usesName(label) else { return nil }
        if inventory.removed.isEmpty {
            if let known { return (known.name, Trace(path: entry.path, proof: "Es de \(known.name), que no está instalado", certainty: .medium)) }
            return (label, Trace(path: entry.path, proof: "No reconozco ningún programa instalado llamado «\(label)»", certainty: .low))
        }
        let warning = inventory.removedOwnsName(label)
            ? inventory.commandSharing(label).map { "También puede ser de la orden de terminal «\($0)», que sigue instalada" }
            : "No lleva su nombre: lo relaciono solo por el fabricante o por parecido"
        return (label, Trace(path: entry.path, proof: "La carpeta se llama «\(label)»", certainty: .low, warning: warning))
    }

    private func fromEnvironments(_ inventory: Inventory) -> [Owned] {
        snapshot.environments.filter { environment in
            environment.usedBy.isEmpty && !inventory.holdsCommand(environment.path)
                && !snapshot.references.contains { $0.target.isInside(environment.path) && !$0.path.isInside(environment.path) }
        }.map {
            ("Entorno de Python \($0.path.abbreviated)",
             Trace(path: $0.path, proof: "No encuentro ningún proyecto ni configuración de la terminal que lo nombre", certainty: .low))
        }
    }

    private func name(inID id: String) -> String {
        let vague: Set<String> = ["app", "helper", "update", "desktop", "pref", "shared", "installer", "v1", "locks", "cache"]
        return id.split(separator: ".").map(String.init).last { !vague.contains($0.lowercased()) } ?? id
    }
}
