import Foundation

/// Lo que hay instalado ahora mismo.
struct Inventory {
    let programs: [Program]
    let pluginIDs: [String]
    /// Orden de terminal → archivo real al que lleva.
    let commands: [String: String]
    /// Programas que se dan por quitados, para ver qué dejarían.
    let removed: [Program]

    private let ids: [String]
    private let vendors: Set<String>
    private let names: Set<String>
    /// Nombres lo bastante propios como para reconocerlos también por el principio.
    private let distinctiveNames: Set<String>
    private let commandNames: Set<String>

    init(programs: [Program], pluginIDs: [String], commands: [String: String], removed: [Program] = []) {
        self.programs = programs
        self.pluginIDs = pluginIDs
        self.commands = commands
        self.removed = removed
        ids = (programs.compactMap(\.bundleID) + pluginIDs).map { $0.lowercased() }
        vendors = Set(ids.compactMap(Self.vendor))
        let appNames = programs.filter { $0.kind == .app }.map(\.name.normalized)
        distinctiveNames = Set((appNames + ids.flatMap(Self.parts)).filter { $0.count >= 4 && !Self.generic.contains($0) })
        names = distinctiveNames.union(appNames)
        commandNames = Set((commands.keys + programs.filter { $0.kind != .app }.map(\.name)).map(\.normalized))
    }

    private static let generic: Set<String> = [
        "desktop", "studio", "player", "helper", "audio", "apple", "google", "plugin", "driver", "macos", "client",
    ]

    /// «com.autodesk.fusion360» → «com.autodesk».
    private static func vendor(_ id: String) -> String? {
        let parts = id.split(separator: ".")
        return parts.count >= 3 ? parts.prefix(2).joined(separator: ".") : nil
    }

    /// «com.bitwig.studio» → «bitwig» y «studio».
    private static func parts(_ id: String) -> [String] { id.split(separator: ".").dropFirst().map { String($0).normalized } }

    /// Compara por tramos: «com.docker» cubre «com.docker.docker», pero no «com.dockerfoo».
    static func covers(_ prefix: String, _ id: String) -> Bool {
        let (prefix, id) = (prefix.lowercased(), id.lowercased())
        return id == prefix || id.hasPrefix(prefix + ".")
    }

    private static func related(_ a: String, _ b: String) -> Bool { covers(a, b) || covers(b, a) }

    func without(_ program: Program) -> Inventory {
        let gone = [program] + programs.filter { $0.key == program.key && $0.path != program.path }
        return Inventory(
            programs: programs.filter { $0.key != program.key },
            pluginIDs: pluginIDs,
            commands: commands.filter { _, target in !gone.contains { target.isInside($0.path) } },
            removed: gone
        )
    }

    func isMissing(_ path: String) -> Bool { removed.contains { path.isInside($0.path) } || path.isMissing }

    func has(_ known: Known) -> Bool {
        known.commands.contains { commands[$0] != nil } || known.ids.contains { prefix in ids.contains { Self.covers(prefix, $0) } }
    }

    /// Dentro vive una orden de terminal instalada.
    func holdsCommand(_ folder: String) -> Bool { commands.values.contains { $0.isInside(folder) } }

    func removedOwnsID(_ id: String) -> Bool {
        removed.compactMap(\.bundleID).contains { Self.related($0, id) }
    }

    /// Un identificador está en uso si es de algo instalado, si queda algún producto del mismo fabricante
    /// o si hay algo instalado con el nombre de su dueño.
    func usesID(_ id: String, owner: String) -> Bool {
        if ids.contains(where: { Self.related($0, id) }) { return true }
        if removedOwnsID(id) { return false }
        return (Self.vendor(id.lowercased()).map(vendors.contains) ?? false) || usesName(owner)
    }

    func usesName(_ name: String) -> Bool {
        let name = name.normalized
        if removed.contains(where: { $0.name.normalized == name }) { return false }
        return commandNames.contains(name) || names.contains(name) || distinctiveNames.contains { Self.similar($0, name) }
    }

    /// Es su nombre, o el que lleva dentro del identificador. Parecerse no basta.
    func removedOwnsName(_ name: String) -> Bool {
        removed.contains { program in
            let parts = Self.parts(program.bundleID ?? "")
            return ([program.name.normalized, parts.joined()] + parts.filter { !Self.generic.contains($0) }).contains(name.normalized)
        }
    }

    /// «com.bitwig.studio» es un identificador; «Bitwig», un nombre.
    static func isID(_ label: String) -> Bool { label.split(separator: ".").count >= 3 }
    /// Algo instalado lo usa.
    func uses(_ label: String) -> Bool { Self.isID(label) ? usesID(label, owner: "") : usesName(label) }
    /// Lleva el nombre o el identificador de lo que se da por quitado.
    func removedOwns(_ label: String) -> Bool { removedOwnsID(label) || removedOwnsName(label) }

    /// Orden de terminal que sigue instalada y tiene casi el mismo nombre.
    func commandSharing(_ name: String) -> String? {
        commands.keys.sorted().first { Self.similar($0.normalized, name.normalized) }
    }

    /// Otras apps del mismo fabricante: mientras estén, lo compartido cuenta como en uso.
    func companions(of program: Program) -> [Program] {
        guard let vendor = program.bundleID.flatMap({ Self.vendor($0.lowercased()) }) else { return [] }
        return programs.filter { $0.key != program.key && $0.bundleID.flatMap { Self.vendor($0.lowercased()) } == vendor }
    }

    private static func similar(_ a: String, _ b: String) -> Bool {
        a == b || (min(a.count, b.count) >= 4 && (a.hasPrefix(b) || b.hasPrefix(a)))
    }
}

extension Inventory {
    static func load(_ reader: DiskReader) throws -> Inventory {
        // Sin una lista fiable de lo instalado, todo parecería un resto: mejor no proponer nada.
        for folder in ["/Applications", "/System/Applications"] where try reader.required(folder).isEmpty {
            throw Failed("No puedo leer \(folder): sin saber qué está instalado no propongo nada.")
        }
        return Inventory(programs: findApps(reader) + (try findPackages(reader)), pluginIDs: try findPlugins(reader), commands: try findCommands(reader))
    }

    /// Se recorren las carpetas en vez de preguntar a Spotlight: si está desactivado, responde «nada» sin dar error.
    private static func findApps(_ reader: DiskReader) -> [Program] {
        var found = Set([Bundle.main.bundlePath].filter { $0.hasSuffix(".app") })
        func walk(_ folder: String, depth: Int) {
            for item in reader.children(folder) {
                if item.hasSuffix(".app") {
                    found.insert(item)
                } else if depth > 1, !Catalog.isSystem(item.fileName), !Catalog.heavyFolders.contains(item.fileName), item.isFolder {
                    walk(item, depth: depth - 1)
                }
            }
        }
        for (folder, depth) in Catalog.appFolders { walk(folder, depth: depth) }
        // Los .dmg suelen llevar un enlace a /Applications: seguirlo contaría todo otra vez.
        for folder in reader.children("/Volumes").filter({ !$0.isLink }).map({ $0 + "/Applications" }) where !folder.isLink { walk(folder, depth: 2) }
        return found.sorted().compactMap { path in
            // Un paquete a medias fuera de Aplicaciones no es una app; dentro, se avisa de que no se puede leer.
            let installed = path.hasPrefix("/Applications/") || path.hasPrefix("~/Applications/".expanded)
            guard installed || (!path.isLink && (path + "/Contents/Info.plist").isPresent) else { return nil }
            // Sin identificador legible sigue contando como instalada: protege por su nombre.
            return Program(name: String(path.fileName.dropLast(4)), kind: .app, bundleID: bundleID(path, reader), path: path)
        }
    }

    private static func findPackages(_ reader: DiskReader) throws -> [Program] {
        try reader.required("/opt/homebrew/Cellar").filter(\.isFolder).map { Program(name: $0.fileName, kind: .homebrew, bundleID: nil, path: $0) }
            + reader.required("~/Library/Application Support/pipx/venvs").filter(\.isFolder)
            .map { Program(name: $0.fileName, kind: .pipx, bundleID: nil, path: $0) }
    }

    private static func findPlugins(_ reader: DiskReader) throws -> [String] {
        let audio = ["Components", "VST", "VST3", "CLAP"].flatMap { ["/Library/Audio/Plug-Ins/\($0)", "~/Library/Audio/Plug-Ins/\($0)"] }
        return try (audio + ["/Library/Java/JavaVirtualMachines"]).flatMap(reader.required)
            .filter { ($0 + "/Contents").isPresent }.compactMap { bundleID($0, reader) }
    }

    private static func findCommands(_ reader: DiskReader) throws -> [String: String] {
        var found: [String: String] = [:]
        for path in try ["/opt/homebrew/opt", "/opt/homebrew/bin", "/usr/local/bin", "~/.local/bin"].flatMap(reader.required) where !path.isMissing {
            found[path.fileName] = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        }
        return found
    }

    static func bundleID(_ path: String, _ reader: DiskReader) -> String? {
        reader.plist(path + "/Contents/Info.plist")?["CFBundleIdentifier"] as? String
    }
}
