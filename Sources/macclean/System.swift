import Foundation

/// Lee carpetas y apunta las que no se dejan leer, para no dar por visto lo que no se ha visto.
final class DiskReader {
    private(set) var unreadable: [String] = []

    /// Una carpeta que no existe está vacía.
    func children(_ folder: String) -> [String] {
        let folder = folder.expanded
        guard folder.isPresent else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder).sorted().map { folder + "/" + $0 }
        } catch {
            unreadable.append(folder)
            return []
        }
    }

    /// Para lo imprescindible: si existe y no se puede leer, no vale seguir como si estuviera vacía.
    func required(_ folder: String) throws -> [String] {
        let items = children(folder)
        if unreadable.contains(folder.expanded) { throw Failed("No puedo leer \(folder): sin saber qué está instalado no propongo nada.") }
        return items
    }

    func data(_ path: String) -> Data? {
        guard path.isPresent else { return nil }
        let data = FileManager.default.contents(atPath: path)
        if data == nil { unreadable.append(path) }
        return data
    }

    func plist(_ path: String) -> NSDictionary? {
        let plist = NSDictionary(contentsOfFile: path)
        if plist == nil { unreadable.append(path) }
        return plist
    }
}

struct Failed: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Ejecuta una orden y devuelve lo que escribe. Si falla, el error lleva lo que ella misma dice.
func run(_ command: String, _ arguments: [String], environment: [String: String] = [:]) throws -> String {
    let process = Process()
    let output = Pipe(), problems = Pipe()
    process.executableURL = URL(fileURLWithPath: command)
    process.arguments = arguments
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = problems
    try process.run()
    // Las dos salidas se leen a la vez: si una se llenara sin leerla, la orden se quedaría esperando.
    var complaint = Data()
    let reading = DispatchGroup()
    DispatchQueue.global().async(group: reading) { complaint = problems.fileHandleForReading.readDataToEndOfFile() }
    let answer = output.fileHandleForReading.readDataToEndOfFile()
    reading.wait()
    process.waitUntilExit()
    func clean(_ data: Data) -> String { String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    guard process.terminationStatus == 0 else {
        let text = clean(complaint)
        throw Failed(text.isEmpty ? "\(command.fileName) ha fallado (código \(process.terminationStatus))" : text)
    }
    return clean(answer)
}
