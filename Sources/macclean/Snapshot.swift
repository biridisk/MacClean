import Foundation

/// Foto de los sitios donde los programas dejan cosas. Se toma una vez y se interpreta las que haga falta.
struct Snapshot {
    struct Entry {
        let path: String
        /// Identificador («com.x.y») o nombre de carpeta, ya sin extensiones.
        let label: String
        /// El nombre de la carpeta es el del programa («Application Support/Bitwig»).
        let namedAfterOwner: Bool
    }
    /// Algo que apunta a otra ruta: un enlace, un registro de Homebrew, un elemento de arranque.
    struct Reference {
        let path: String
        let target: String
        let what: String
    }
    private(set) var entries: [Entry] = []
    private(set) var references: [Reference] = []
    private(set) var environments: [PythonEnvironment] = []
    /// Lo que existe de cada programa del catálogo.
    private(set) var catalog: [(known: Known, paths: [String])] = []

    private let reader: DiskReader
    private static let suffixes = [".plist", ".binarycookies", ".savedState", ".ShipIt", ".bak", "-updater"]

    init(_ reader: DiskReader) {
        self.reader = reader
        for folder in ["Application Support", "Preferences", "Caches", "Logs"] {
            addEntries("~/Library/\(folder)", foldersNamedAfterOwner: true)
            addEntries("/Library/\(folder)", foldersNamedAfterOwner: true)
        }
        for folder in ["Containers", "Group Containers", "HTTPStorages", "WebKit", "Saved Application State", "Application Scripts"] {
            addEntries("~/Library/\(folder)", foldersNamedAfterOwner: false)
        }
        for folder in ["~/.config", "~/.cache", "~/.local/share"] { addEntries(folder, foldersNamedAfterOwner: true) }
        for folder in ["/private/var/db/receipts", "/Library/PrivilegedHelperTools"] { addEntries(folder, foldersNamedAfterOwner: false) }
        addHiddenHome()
        addDrivers()
        addLaunchItems()
        addCasks()
        for path in ["/usr/local/bin", "/opt/homebrew/bin"].flatMap(reader.children) { addLink(path) }
        walkHome()
        for known in Catalog.programs { catalog.append((known, known.paths.flatMap(existing))) }
    }

    /// «Google/AndroidStudio*» son todas las que empiezan así.
    private func existing(_ path: String) -> [String] {
        let path = path.expanded
        guard path.hasSuffix("*") else { return path.isPresent ? [path] : [] }
        return reader.children(path.parentFolder).filter { $0.hasPrefix(path.dropLast()) }
    }

    /// «4FG648TM2A.group.com.aone.keka.plist» → «com.aone.keka».
    static func label(of path: String) -> String {
        var label = path.fileName
        while let suffix = suffixes.first(where: label.hasSuffix) { label.removeLast(suffix.count) }
        label = label.replacingOccurrences(of: #"^[A-Z0-9]{10}\."#, with: "", options: .regularExpression)
        if label.hasPrefix("group."), !label.hasPrefix("group.com.apple") { label.removeFirst("group.".count) }
        return label
    }

    private mutating func addEntries(_ folder: String, foldersNamedAfterOwner: Bool) {
        // Cada recibo de instalador son dos archivos, .plist y .bom: basta con uno.
        for path in reader.children(folder) where !path.hasSuffix(".bom") {
            let parts = Catalog.sharedByApps.contains(path.abbreviated) ? reader.children(path).filter(\.isFolder) : []
            entries += parts.map { Entry(path: $0, label: sentryApp($0) ?? Self.label(of: $0), namedAfterOwner: true) }
            guard parts.isEmpty else { continue }
            entries.append(Entry(path: path, label: Self.label(of: path), namedAfterOwner: foldersNamedAfterOwner && path.isFolder))
        }
    }

    /// Los informes de fallos de Sentry dicen de qué programa son: «"release":"dev.kdrag0n.MacVirt@2.2.5"».
    private func sentryApp(_ folder: String) -> String? {
        for report in reader.children(folder + "/envelopes") {
            let text = reader.data(report).map { String(decoding: $0, as: UTF8.self) } ?? ""
            if let start = text.range(of: #""release":""#), let end = text[start.upperBound...].firstIndex(where: { "@\"".contains($0) }) {
                return String(text[start.upperBound..<end]).nilIfEmpty
            }
        }
        return nil
    }

    private mutating func addHiddenHome() {
        for path in reader.children("~") where path.fileName.hasPrefix(".") && !Catalog.protectedHome.contains(path.fileName) {
            entries.append(Entry(path: path, label: String(path.fileName.dropFirst()), namedAfterOwner: true))
        }
    }

    private mutating func addDrivers() {
        for path in reader.children("/Library/Audio/Plug-Ins/HAL") {
            if let id = Inventory.bundleID(path, reader) { entries.append(Entry(path: path, label: id, namedAfterOwner: false)) }
        }
    }

    private mutating func addLaunchItems() {
        for path in ["~/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"].flatMap(reader.children) where path.hasSuffix(".plist") {
            entries.append(Entry(path: path, label: String(path.fileName.dropLast(".plist".count)), namedAfterOwner: false))
            let plist = reader.plist(path)
            let program = plist?["Program"] as? String ?? (plist?["ProgramArguments"] as? [String])?.first
            if let program, program.hasPrefix("/") {
                references.append(Reference(path: path, target: program, what: "Se lanza al arrancar y su programa es"))
            }
        }
    }

    private mutating func addCasks() {
        for cask in reader.children("/opt/homebrew/Caskroom") {
            for item in reader.children(cask).filter(\.isFolder).flatMap(reader.children) where item.hasSuffix(".app") {
                if let target = Self.linkTarget(item) {
                    references.append(Reference(path: cask, target: target, what: "Homebrew tiene registrada"))
                }
            }
        }
    }

    private static func linkTarget(_ path: String) -> String? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return nil }
        return URL(fileURLWithPath: target, relativeTo: URL(fileURLWithPath: path.parentFolder + "/")).standardizedFileURL.path
    }

    private mutating func addLink(_ path: String) {
        if let target = Self.linkTarget(path) { references.append(Reference(path: path, target: target, what: "Enlace a")) }
    }

    /// Enlaces y entornos de Python sueltos por la carpeta de usuario, hasta cuatro niveles.
    private mutating func walkHome() {
        var loose: [String] = []
        func walk(_ folder: String, depth: Int) {
            for path in reader.children(folder) where !(depth == 1 && Catalog.skippedInHome.contains(path.fileName)) {
                if path.isLink {
                    addLink(path)
                } else if (path + "/pyvenv.cfg").isPresent {
                    loose.append(path)
                } else if depth < 4, path.isFolder, !Catalog.heavyFolders.contains(path.fileName) {
                    walk(path, depth: depth + 1)
                }
            }
        }
        walk(NSHomeDirectory(), depth: 1)
        environments = PythonEnvironment.describe(loose, reader)
    }
}
