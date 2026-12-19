import Foundation

/// Entorno virtual de Python y quién lo usa.
struct PythonEnvironment {
    let path: String
    /// Carpeta del Python con el que se creó.
    let base: String
    let usedBy: [String]

    /// Los sueltos que se han encontrado, más los que gestiona pipx.
    static func describe(_ loose: [String], _ reader: DiskReader) -> [PythonEnvironment] {
        let mentions = mentions(of: loose, reader)
        let pipx = reader.children("~/Library/Application Support/pipx/venvs").filter(\.isFolder)
        return loose.map { PythonEnvironment(path: $0, base: pythonBase($0), usedBy: mentions[$0] ?? []) }
            + pipx.map { PythonEnvironment(path: $0, base: pythonBase($0), usedBy: ["pipx"]) }
    }

    private static func pythonBase(_ environment: String) -> String {
        let text = (try? String(contentsOfFile: environment + "/pyvenv.cfg", encoding: .utf8)) ?? ""
        let line = text.split(separator: "\n").first { $0.hasPrefix("home = ") }
        return line.map { URL(fileURLWithPath: String($0.dropFirst("home = ".count))).resolvingSymlinksInPath().path } ?? ""
    }

    /// Qué archivos nombran cada entorno: los proyectos y la configuración de la terminal.
    private static func mentions(of environments: [String], _ reader: DiskReader) -> [String: [String]] {
        let home = NSHomeDirectory()
        var found: [String: [String]] = [:]
        func search(_ file: String) {
            guard let text = reader.data(file).map({ String(decoding: $0, as: UTF8.self) }) else { return }
            for path in environments {
                let tail = path.dropFirst(home.count)
                if [path, "~" + tail, "$HOME" + tail, "${HOME}" + tail].contains(where: text.contains) {
                    found[path, default: []].append(file)
                }
            }
        }
        for name in [".zshrc", ".zprofile", ".zshenv"] { search(home + "/" + name) }
        // Un entorno dentro de la carpeta de un proyecto es de ese proyecto.
        for path in environments {
            if let owner = ["pyproject.toml", "requirements.txt", "setup.py"].map({ path.parentFolder + "/" + $0 }).first(where: \.isPresent) {
                found[path, default: []].append(owner)
            }
        }
        // La propia app nombra entornos en sus notas: eso no es usarlos.
        let heavy = Catalog.heavyFolders.union(["build", "MacClean"])
        let kinds: Set<String> = ["sh", "py", "md", "swift", "command", "plist", "toml", "json", "yml"]
        for folder in Catalog.projects.map({ home + "/" + $0 }) {
            _ = reader.children(folder)  // si no se puede leer, queda apuntado
            let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.fileSizeKey])
            while let url = walker?.nextObject() as? URL {
                if heavy.contains(url.lastPathComponent) { walker?.skipDescendants(); continue }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if kinds.contains(url.pathExtension), size < 1_000_000 { search(url.path) }
            }
        }
        return found
    }
}
