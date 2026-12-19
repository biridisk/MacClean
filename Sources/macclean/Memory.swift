import Foundation

/// Lo aprendido: qué quiere conservar el usuario y de quién es cada cosa. Todo se puede ver y olvidar.
struct Memory {
    enum Answer: Codable, Equatable {
        case notJunk
        case belongs(key: String, name: String)

        var text: String {
            switch self {
            case .notJunk: "No es basura"
            case .belongs(_, let name): "Es de \(name)"
            }
        }
        var isOwner: Bool { if case .belongs = self { true } else { false } }
    }
    struct Lesson: Codable, Identifiable {
        let path: String
        let answer: Answer
        /// No lo dedujo nadie: apareció durante una prueba.
        var seenInTrial: Bool?
        var id: String { path }

        /// Pide conservar lo que hay ahí: lo dijo el usuario, o es de algo que sigue instalado.
        func protects(_ inventory: Inventory) -> Bool {
            guard case .belongs(let key, _) = answer else { return true }
            return inventory.programs.contains { $0.key == key }
        }
    }

    private static let key = "aprendido"
    private(set) var lessons: [String: Lesson] = [:]
    /// Lo guardado no se entiende: se avisa, porque los «No es basura» han dejado de proteger.
    private(set) var problem: String?

    init() {
        guard let saved = UserDefaults.standard.string(forKey: Self.key) else { return }
        do {
            lessons = Dictionary(try JSONDecoder().decode([Lesson].self, from: Data(saved.utf8)).map { ($0.path, $0) }) { $1 }
        } catch {
            // Se aparta en vez de perderlo: lo siguiente que se aprenda escribiría encima.
            UserDefaults.standard.set(saved, forKey: Self.key + "-ilegible")
            problem = "No puedo leer lo aprendido. Lo he apartado y empiezo de cero: tus «No es basura» ya no cuentan."
        }
    }

    /// Todas o ninguna. `answer` nil: se olvidan.
    mutating func learn(_ answer: Answer?, paths: some Sequence<String>, seenInTrial: Bool = false) throws {
        var new = lessons
        for path in paths { new[path] = answer.map { Lesson(path: path, answer: $0, seenInTrial: seenInTrial ? true : nil) } }
        let list = new.values.sorted { $0.path < $1.path }
        UserDefaults.standard.set(String(decoding: try JSONEncoder().encode(list), as: UTF8.self), forKey: Self.key)
        lessons = new
    }
}
