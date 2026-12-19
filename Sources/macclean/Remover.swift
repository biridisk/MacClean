import AppKit

/// Lo único de la app que cambia algo en el disco. Los archivos van a la Papelera; nunca se borran.
/// Homebrew y pipx desinstalan lo suyo con su propia orden, para no dejar roto su registro.
enum Remover {
    struct Failure: Identifiable {
        let path: String
        let reason: String
        var id: String { path }
    }
    struct Outcome {
        var removed: [String] = []
        var failures: [Failure] = []
    }

    /// Programas en marcha que viven dentro de lo que se va a quitar, también servicios sin ventana.
    static func running(in paths: [String]) throws -> [String] {
        let executables = try run("/bin/ps", ["-axo", "comm="]).split(separator: "\n").map {
            URL(fileURLWithPath: String($0)).resolvingSymlinksInPath().path
        }
        return Set(executables.filter { executable in paths.contains { executable.isInside($0) } }.map(\.fileName)).sorted()
    }

    /// Primero el programa: si se niega, no se toca nada más. Luego lo que pide contraseña, y al final el resto.
    static func remove(_ traces: [Trace], of program: Program?) async -> Outcome {
        var outcome = Outcome()
        let itself = traces.filter { $0.path == program?.path && !$0.needsAdmin }
        let admin = traces.filter(\.needsAdmin).map(\.path)
        let rest = traces.filter { $0.path != program?.path && !$0.needsAdmin }
        if let program, let trace = itself.first {
            do {
                try await uninstall(program)
                outcome.removed.append(trace.path)
            } catch {
                outcome.failures.append(Failure(path: trace.path, reason: error.localizedDescription))
                return outcome
            }
        }
        if !admin.isEmpty {
            do {
                try await trashAsAdmin(admin)
                outcome.removed += admin
            } catch {
                outcome.failures += admin.map { Failure(path: $0, reason: error.localizedDescription) }
                return outcome
            }
        }
        for trace in rest {
            do {
                // Homebrew y pipx ya se llevan sus propios enlaces.
                if trace.path.isPresent { try await trash(trace.path) }
                outcome.removed.append(trace.path)
            } catch {
                outcome.failures.append(Failure(path: trace.path, reason: error.localizedDescription))
            }
        }
        return outcome
    }

    private static func uninstall(_ program: Program) async throws {
        switch program.kind {
        case .app:
            try await trash(program.path)
        case .homebrew:
            _ = try await inBackground {
                try run("/opt/homebrew/bin/brew", ["uninstall", "--formula", program.name],
                        environment: ["HOMEBREW_NO_AUTOREMOVE": "1", "HOMEBREW_NO_AUTO_UPDATE": "1"])
            }
        case .pipx:
            _ = try await inBackground { try run("/opt/homebrew/bin/pipx", ["uninstall", program.name]) }
        }
    }

    private static func trash(_ path: String) async throws {
        let moved = try await NSWorkspace.shared.recycle([URL(fileURLWithPath: path)])
        if path.isPresent { throw Failed("sigue en su sitio") }
        if path.hasPrefix("~/Library/LaunchAgents/".expanded), let plist = moved.values.first?.path {
            // Ya quitado, se para. Falla si no estaba en marcha, y entonces no hay nada que parar.
            _ = try? await inBackground { try run("/bin/launchctl", ["bootout", "gui/\(getuid())", plist]) }
        }
    }

    private static func inBackground(_ work: @escaping @Sendable () throws -> String) async throws -> String {
        try await Task.detached(operation: work).value
    }

    // MARK: - Administrador

    /// Únicos sitios en los que se actúa como administrador. La carpeta de usuario no está.
    private static let adminFolders = [
        "/Applications/", "/Library/Application Support/", "/Library/Preferences/", "/Library/Caches/", "/Library/Logs/",
        "/Library/Audio/Plug-Ins/", "/Library/LaunchAgents/", "/Library/LaunchDaemons/", "/Library/PrivilegedHelperTools/",
        "/private/var/db/receipts/", "/usr/local/bin/",
    ]

    static func adminMayTouch(_ path: String) -> Bool {
        let parts = path.split(separator: "/")
        return adminFolders.contains { path.hasPrefix($0) && path.count > $0.count }
            && !parts.contains("..") && !parts.contains { $0.hasPrefix("com.apple.") }
            && !path.contains { $0.isNewline }
    }

    /// macOS pide la contraseña en su propia ventana: esta app no la ve ni la guarda.
    /// El administrador aparta las cosas a una carpeta nueva que solo él puede tocar, y es el usuario quien la lleva a la Papelera.
    private static func trashAsAdmin(_ paths: [String]) async throws {
        if let refused = paths.first(where: { !adminMayTouch($0) }) { throw Failed("\(refused) está fuera de los sitios permitidos") }
        let command = moveCommand(paths, owner: getuid())
        let script = "do shell script \"\(appleScriptQuoted(command))\" with prompt \"MacClean quiere mover a la Papelera \(paths.count) elementos del sistema.\" with administrator privileges"
        let folder = try await inBackground { try run("/usr/bin/osascript", ["-e", script]) }
        do {
            try await trash(folder)
        } catch {
            throw Failed("Se ha apartado en \(folder), pero no ha llegado a la Papelera: \(error.localizedDescription)")
        }
    }

    /// Todo o nada: si algo falla, lo ya movido vuelve a su sitio.
    /// Dentro de la carpeta se repite la ruta original, con su dueño y permisos: se sabe de dónde salió y se puede devolver.
    static func moveCommand(_ paths: [String], owner: uid_t) -> String {
        let all = paths.flatMap(withSiblings)
        let items = all.map { shellQuoted($0) + " " + shellQuoted($0.parentFolder) }
        let giveBack = items.map { "give_back " + $0 }.joined(separator: "\n")
        let take = items.map { "take " + $0 }.joined(separator: "\n")
        let stop = all.filter { $0.hasPrefix("/Library/LaunchDaemons/") }
            .map { "/bin/launchctl bootout system \"$D\"" + shellQuoted($0) + " 2>/dev/null" }.joined(separator: "\n")
        // `take` no sigue una carpeta que sea un enlace a otro sitio. `mv -n` no falla al no mover: por eso se comprueba.
        return """
        D=$(/usr/bin/mktemp -d /private/var/tmp/MacClean.XXXXXX) || exit 1
        give_back() {
          if [ -e "$D$1" ] || [ -L "$D$1" ]; then /bin/mv -n "$D$1" "$2/"; fi
          if [ -e "$D$1" ] || [ -L "$D$1" ]; then LEFT=1; fi
        }
        fail() {
          LEFT=
        \(giveBack)
          if [ -n "$LEFT" ]; then echo "No se ha podido mover $1, y parte de lo apartado sigue en $D" >&2
          else /bin/rm -rf "$D"; echo "No se ha podido mover $1. Todo sigue en su sitio" >&2; fi
          exit 1
        }
        take() {
          [ "$(/bin/realpath "$2")" = "$2" ] && /bin/mkdir -p "$D$2" && /bin/mv -n "$1" "$D$2/" && [ ! -e "$1" ] && [ ! -L "$1" ] || fail "$1"
        }
        \(take)
        \(stop)
        /usr/sbin/chown \(owner) "$D" || fail "$D"
        echo "$D"
        """
    }

    /// Un recibo de instalador son dos archivos hermanos.
    private static func withSiblings(_ path: String) -> [String] {
        guard path.hasPrefix("/private/var/db/receipts/"), path.hasSuffix(".plist") else { return [path] }
        return [path, path.dropLast(6) + ".bom"].filter(\.isPresent)
    }

    private static func shellQuoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func appleScriptQuoted(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
