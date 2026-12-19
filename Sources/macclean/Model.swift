import Foundation

/// Algo instalado que se puede desinstalar.
struct Program: Identifiable, Hashable {
    enum Kind: Hashable { case app, homebrew, pipx }

    let name: String
    let kind: Kind
    let bundleID: String?
    /// La app, o la carpeta donde Homebrew o pipx la tienen.
    let path: String

    var id: String { path }
    /// Identidad que sobrevive a reinstalar: es la que se aprende.
    var key: String { bundleID ?? "\(kind):\(name)" }
    /// Está en una carpeta de Aplicaciones, no suelta en Descargas, en un proyecto o dentro de los datos de otra.
    var isInApplications: Bool { kind == .app && (path.hasPrefix("/Applications/") || path.hasPrefix("~/Applications/".expanded)) }
}

/// Cuánto se fía la app de que algo es un resto.
enum Certainty: Int, Comparable, CaseIterable {
    case low, medium, high

    static func < (a: Certainty, b: Certainty) -> Bool { a.rawValue < b.rawValue }
}

/// Un archivo o carpeta, con la prueba de por qué aparece.
struct Trace: Identifiable, Hashable {
    let path: String
    let proof: String
    let certainty: Certainty
    /// Motivo para pensárselo antes de quitarlo.
    var warning: String?
    var size = DiskSize()
    /// Es de root, o está en una carpeta de root: hace falta la contraseña de administrador.
    let needsAdmin: Bool
    /// Solo es inofensivo lo que está en un sitio conocido de ajustes, cachés o registros. Todo lo demás puede ser trabajo del usuario.
    let mayHoldData: Bool

    var id: String { path }

    init(path: String, proof: String, certainty: Certainty, warning: String? = nil) {
        self.path = path
        self.proof = proof
        self.certainty = certainty
        self.warning = warning
        let owner = (try? FileManager.default.attributesOfItem(atPath: path))?[.ownerAccountID] as? UInt32
        mayHoldData = !path.isLink && !path.hasSuffix(".app") && !Self.disposable.contains(where: path.contains)
            && !(Self.disposableIfPlain.contains(where: path.contains) && !path.hasContents)
        needsAdmin = owner != getuid() || !FileManager.default.isDeletableFile(atPath: path)
    }

    /// Lo de root solo se quita en los sitios en los que la app puede actuar como administrador.
    var isRemovable: Bool { !needsAdmin || Remover.adminMayTouch(path) }

    func warned(_ warnings: String?...) -> Trace {
        var trace = self
        trace.warning = ([warning] + warnings).compactMap { $0 }.joined(separator: "\n").nilIfEmpty
        return trace
    }

    /// Ni datos ni avisos: se puede marcar sin que nadie lo mire uno a uno.
    var isHarmless: Bool { !mayHoldData && warning == nil }

    /// Aquí un archivo suelto o una carpeta vacía son ajustes, pero hay programas que guardan bibliotecas enteras en carpetas.
    private static let disposableIfPlain = ["/Library/Preferences/", "/Library/Application Scripts/"]
    private static let disposable = [
        "/Library/Caches/", "/Library/Logs/", "/Library/Saved Application State/", "/Library/HTTPStorages/",
        "/Library/LaunchAgents/", "/Library/LaunchDaemons/", "/Library/PrivilegedHelperTools/",
        "/Library/Audio/Plug-Ins/HAL/", "/private/var/db/receipts/", "/usr/local/bin/", "/opt/homebrew/",
    ]
}

/// Todo lo que dejó un mismo programa.
struct Leftover: Identifiable {
    let id: String
    let name: String
    var traces: [Trace]

    var certainty: Certainty { traces.map(\.certainty).max() ?? .low }
    var size: DiskSize { traces.totalSize }
    /// Carpeta donde está, o donde está lo que más ocupa.
    var location: String { traces[0].path.parentFolder.abbreviated }
}

extension Sequence where Element == Trace {
    /// Si una carpeta ya está en la lista, sobra lo que tiene dentro.
    var withoutNested: [Trace] {
        filter { trace in !contains { $0.path != trace.path && trace.path.isInside($0.path) } }
    }

    var totalSize: DiskSize {
        reduce(into: DiskSize()) { total, trace in
            total.bytes += trace.size.bytes
            total.incomplete = total.incomplete || trace.size.incomplete
        }
    }
}

struct DiskSize: Hashable {
    var bytes: Int64 = 0
    /// Había algo que no se ha podido leer: el tamaño real es mayor.
    var incomplete = false

    var text: String { (incomplete ? "≥ " : "") + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// Espacio ocupado de verdad (un disco virtual puede aparentar 494 GB y ocupar 4).
    static func measure(_ path: String) -> DiskSize {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        var size = DiskSize()
        func add(_ url: URL) {
            guard let values = try? url.resourceValues(forKeys: keys) else { size.incomplete = true; return }
            guard values.isRegularFile == true else { return }
            if let bytes = values.totalFileAllocatedSize { size.bytes += Int64(bytes) } else { size.incomplete = true }
        }
        let url = URL(fileURLWithPath: path)
        add(url)
        guard path.isFolder else { return size }
        let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) { _, _ in
            size.incomplete = true
            return true
        }
        while let item = walker?.nextObject() as? URL { add(item) }
        return size
    }
}

extension String {
    /// «Tidal-DL_ng» → «tidaldlng»: para comparar nombres escritos de distinta forma.
    var normalized: String { lowercased().filter { $0.isLetter || $0.isNumber } }
    var nilIfEmpty: String? { isEmpty ? nil : self }
    var expanded: String { (self as NSString).expandingTildeInPath }
    var abbreviated: String { (self as NSString).abbreviatingWithTildeInPath }
    var fileName: String { (self as NSString).lastPathComponent }
    var parentFolder: String { (self as NSString).deletingLastPathComponent }
    func isInside(_ folder: String) -> Bool { self == folder || hasPrefix(folder + "/") }

    /// Carpeta con algo dentro. Si no se puede mirar, se supone que sí.
    var hasContents: Bool { isFolder && (try? FileManager.default.contentsOfDirectory(atPath: self).isEmpty) != true }
    /// Carpeta de verdad: un enlace a una carpeta no cuenta.
    var isFolder: Bool { mode(lstat) == S_IFDIR }
    var isLink: Bool { mode(lstat) == S_IFLNK }
    /// Hay algo con ese nombre, aunque sea un enlace roto.
    var isPresent: Bool { mode(lstat) != nil }
    /// Se sabe que no existe. Si falta permiso para mirar, o es un disco desconectado, no se sabe.
    var isMissing: Bool {
        if hasPrefix("/Volumes/") { return false }
        var info = stat()
        return stat(self, &info) != 0 && (errno == ENOENT || errno == ENOTDIR)
    }

    private func mode(_ query: (UnsafePointer<CChar>, UnsafeMutablePointer<stat>) -> Int32) -> mode_t? {
        var info = stat()
        return query(self, &info) == 0 ? info.st_mode & S_IFMT : nil
    }
}
