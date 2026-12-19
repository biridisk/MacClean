import Foundation

/// Lista de lo que había antes de probar algo. Comparada con lo de después, dice qué dejó, sin deducirlo.
struct Trial: Codable {
    let started: Date
    private let paths: Set<String>
    private let programs: Set<String>
    private let pluginIDs: Set<String>
    private let commands: Set<String>
    /// Lo que no se pudo leer entonces no se puede comparar ahora.
    let unreadable: [String]

    enum Origin { case program, unknown, other }

    struct Result {
        /// Programas nuevos.
        let programs: [Program]
        /// Lo demás que ha aparecido.
        var traces: [Trace]
        /// Lo instalado ahora, y la parte que ya estaba.
        let now: Inventory, before: Inventory
        /// Sitios que no se pudieron leer antes o ahora: lo que haya ahí no se ve.
        let unreadable: [String]

        /// Aparecer a la vez no basta para ser suyo: tiene que llevar su nombre.
        func origin(of trace: Trace, for program: Program?) -> Origin {
            let others = program.map(before.without) ?? before
            // Lo nuevo dentro de la carpeta de un programa es de ese programa.
            let shared = Set(Catalog.watchedFolders.map(\.0.expanded))
            let labels = [trace.path, trace.path.parentFolder].filter { !shared.contains($0) }.map(Snapshot.label)
            return labels.contains(where: others.uses) ? .other : labels.contains(where: others.removedOwns) ? .program : .unknown
        }
    }

    /// Lo que se va decidiendo sobre lo aparecido.
    struct Review {
        let result: Result
        /// Vacío: no es de ningún programa instalado.
        var ownerID: String { didSet { ticked = ticked.subtracting(suggested(oldValue)).union(suggested(ownerID)) } }
        var customName = ""
        var ticked: Set<String> = []

        init(_ result: Result) {
            self.result = result
            // Una app manda sobre las piezas de Homebrew que haya traído.
            ownerID = (result.programs.first(where: \.isInApplications) ?? result.programs.first)?.id ?? ""
            ticked = suggested(ownerID)
        }

        var owner: Program? { program(ownerID) }
        var name: String { owner?.name ?? customName.trimmingCharacters(in: .whitespaces) }
        private func program(_ id: String) -> Program? { result.now.programs.first { $0.id == id } }
        private func suggested(_ id: String) -> Set<String> {
            Set(result.traces.filter { $0.isRemovable && result.origin(of: $0, for: program(id)) == .program }.map(\.path))
        }
    }

    init(inventory: Inventory, _ reader: DiskReader, folders: [(String, Int)] = Catalog.watchedFolders) {
        started = Date()
        paths = Self.list(folders, reader)
        programs = Set(inventory.programs.map(\.path))
        pluginIDs = Set(inventory.pluginIDs)
        commands = Set(inventory.commands.keys)
        unreadable = Self.worthTelling(reader)
    }

    /// `lessons`: lo que ya está protegido no se vuelve a preguntar.
    func compare(with now: Inventory, _ reader: DiskReader, lessons: [String: Memory.Lesson], folders: [(String, Int)] = Catalog.watchedFolders) -> Result {
        // Los desinstaladores y ayudantes que hay dentro de los datos de otro no son programas.
        let new = now.programs.filter { program in
            (program.kind != .app || program.isInApplications) && !programs.contains(program.path)
                && !unreadable.contains { $0.isInside(program.path) || program.path.isInside($0) }
        }
        let spared = lessons.values.filter { $0.protects(now) }.map(\.path)
        let appeared = Self.list(folders, reader).subtracting(paths).filter { path in
            !unreadable.contains { path.isInside($0) } && !new.contains { path.isInside($0.path) }
                && !spared.contains { path.isInside($0) }
        }
        return Result(
            programs: new,
            traces: appeared.map { Trace(path: $0, proof: "No estaba antes de la prueba", certainty: .high) }.withoutNested,
            now: now,
            before: Inventory(programs: now.programs.filter { programs.contains($0.path) }, pluginIDs: now.pluginIDs.filter(pluginIDs.contains),
                              commands: now.commands.filter { commands.contains($0.key) }),
            unreadable: Set(unreadable + Self.worthTelling(reader)).sorted()
        )
    }

    /// Lo de Apple lo protege macOS y nunca se propone.
    private static func worthTelling(_ reader: DiskReader) -> [String] { reader.unreadable.filter { !$0.contains("/com.apple.") } }

    private static func list(_ folders: [(String, Int)], _ reader: DiskReader) -> Set<String> {
        var found = Set<String>()
        func walk(_ folder: String, depth: Int) {
            for path in reader.children(folder) where !isNoise(path) {
                found.insert(path)
                if depth > 1, path.isFolder { walk(path, depth: depth - 1) }
            }
        }
        for (folder, depth) in folders { walk(folder, depth: depth) }
        return found
    }

    /// Lo que macOS y la terminal crean por su cuenta, y lo de esta misma app.
    private static func isNoise(_ path: String) -> Bool {
        let name = path.fileName
        return Catalog.appleNames.contains(name.normalized) || name.contains("com.apple.") || Catalog.protectedHome.contains(name)
            || (name.hasPrefix(".") && name.hasSuffix(".tmp")) || path.hasSuffix(".bom") || path == file.deletingLastPathComponent().path
            || name.contains(Bundle.main.bundleIdentifier ?? "eus.macclean.app")
    }

    // MARK: - Guardado

    private static let file = URL(fileURLWithPath: "~/Library/Application Support/MacClean/prueba.json".expanded)

    static func saved() throws -> Trial? {
        guard file.path.isPresent else { return nil }
        return try JSONDecoder().decode(Trial.self, from: Data(contentsOf: file))
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }

    static func discard() throws {
        if file.path.isPresent { try FileManager.default.removeItem(at: file) }
    }
}
