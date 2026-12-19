import Foundation

/// Programa cuyo rastro no se deduce por el nombre de sus carpetas.
struct Known {
    let name: String
    /// Identificadores de la app (vale el principio: «com.docker» cubre «com.docker.docker»).
    var ids: [String] = []
    /// Órdenes de terminal que demuestran que sigue instalado.
    var commands: [String] = []
    /// Solo carpetas exclusivas suyas: las compartidas con otros programas no se ponen. Admite «*» al final.
    var paths: [String] = []
    /// Aviso si puede guardar trabajo del usuario.
    var warning: String?
}

/// Lo único que hay que tocar para ir perfilando la app.
enum Catalog {
    static let programs: [Known] = [
        Known(name: "OrbStack", ids: ["dev.kdrag", "dev.kdrag0n", "dev.orbstack"],
              paths: ["~/.orbstack", "~/Library/Group Containers/HUAQ24HBR6.dev.orbstack"],
              warning: "Su disco virtual puede contener contenedores, volúmenes o bases de datos que creaste."),
        Known(name: "Docker", ids: ["com.docker"], commands: ["docker"], paths: ["~/.docker"],
              warning: "Puede guardar credenciales de registros de imágenes."),
        Known(name: "Kubernetes", commands: ["kubectl"], paths: ["~/.kube"],
              warning: "Puede guardar accesos a servidores."),
        Known(name: "Visual Studio Code", ids: ["com.microsoft.VSCode"], commands: ["code"],
              paths: ["~/.vscode", "~/.vscode-shared", "~/Library/Application Support/Code"]),
        Known(name: "Cline", ids: ["com.microsoft.VSCode"], commands: ["cline", "code"], paths: ["~/.cline"],
              warning: "Puede guardar conversaciones y claves de API."),
        Known(name: "Continue", ids: ["com.microsoft.VSCode"], commands: ["cn", "code"], paths: ["~/.continue"],
              warning: "Puede guardar conversaciones y claves de API."),
        Known(name: "GitHub Copilot", ids: ["com.microsoft.VSCode"], commands: ["copilot", "code"], paths: ["~/.copilot"]),
        Known(name: "Cinebench (Maxon)", ids: ["net.maxon"],
              paths: ["~/Library/Preferences/Maxon", "~/Library/Application Support/Maxon", "/Library/Application Support/Maxon"],
              warning: "Maxon guarda aquí también bibliotecas y complementos de sus otros programas."),
        Known(name: "eqMac", ids: ["com.bitgapp.eqmac"], paths: ["/Library/Audio/Plug-Ins/HAL/eqMac.driver"]),
        Known(name: "Malwarebytes", ids: ["com.malwarebytes"], paths: ["/Library/Application Support/Malwarebytes"]),
        Known(name: "OnyX", ids: ["com.titanium.OnyX"]),
        Known(name: "AppCleaner", ids: ["net.freemacsoft.AppCleaner"]),
        Known(name: "FreeCAD", ids: ["org.freecad", "com.freecad"], paths: ["~/Library/Caches/FreeCADStartThumbnails"]),
        Known(name: "Autodesk Fusion", ids: ["com.autodesk"],
              paths: ["~/Library/Application Support/Fusion", "~/Library/Application Support/Fusion 360 CAM",
                      "~/Library/Caches/Fusion", "~/Library/Caches/ADPWebView"]),
        Known(name: "Android Studio", ids: ["com.google.android.studio", "com.android", "jetbrains", "main.kts"],
              paths: ["~/.android-studio", "~/Library/Application Support/Google/AndroidStudio*", "~/Library/Caches/Google/AndroidStudio*",
                      "~/Library/Logs/Google/AndroidStudio*", "~/Library/Application Support/kotlin"]),
        Known(name: "Gradle y SDK de Android", ids: ["com.google.android.studio"], commands: ["gradle"],
              paths: ["~/.gradle", "~/.android", "~/Library/Android"],
              warning: "Tus proyectos de Android pueden usarlo. En ~/.android están los móviles virtuales y la clave de firma de pruebas."),
        Known(name: "Maven", commands: ["mvn"], paths: ["~/.m2"], warning: "Puede guardar credenciales de repositorios en settings.xml."),
        Known(name: "Native Access", ids: ["com.native-instruments.nativeaccess2"],
              paths: ["/Library/LaunchDaemons/com.native-instruments.NativeAccess.Helper2.plist",
                      "/Library/PrivilegedHelperTools/com.native-instruments.NativeAccess.Helper2"]),
        Known(name: "Ollama", ids: ["com.electron.ollama"], commands: ["ollama"], paths: ["~/.ollama"]),
        Known(name: "Arduino", ids: ["cc.arduino"], commands: ["arduino-cli"], paths: ["~/.arduinoIDE", "~/Library/Arduino15"]),
    ]

    /// Carpetas de proyectos de la carpeta de usuario: las que empiezan por uno de estos nombres («Proyectos web»).
    static let projects: [String] = {
        let names = ["developer", "projects", "proyectos", "code", "github", "repos"]
        let home = (try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory())) ?? []
        return home.filter { folder in names.contains { folder.lowercased().hasPrefix($0) } }.sorted()
    }()
    /// Dónde buscar apps y hasta qué profundidad.
    static let appFolders: [(String, Int)] = [
        ("/Applications", 4), ("/System/Applications", 3), ("~/Applications", 4), ("~/Downloads", 7), ("~/Desktop", 4),
        ("~/Documents", 4), ("/Library/Application Support", 5), ("~/Library/Application Support", 5), ("/opt/homebrew/Cellar", 3),
    ] + projects.map { ("~/" + $0, 5) }
    /// Dónde mira «Probar» qué ha aparecido, y hasta qué profundidad. Homebrew no está: lleva su propio registro.
    static let watchedFolders: [(String, Int)] = [
        ("~", 1), ("~/Library", 1), ("~/Library/Application Support", 2), ("~/Library/Caches", 2), ("~/Library/Preferences", 1),
        ("~/Library/Logs", 1), ("~/Library/Containers", 1), ("~/Library/Group Containers", 1), ("~/Library/HTTPStorages", 1),
        ("~/Library/WebKit", 1), ("~/Library/Application Scripts", 1), ("~/Library/LaunchAgents", 1), ("~/Library/Services", 1),
        ("~/Library/Audio/Plug-Ins", 2), ("~/.config", 1), ("~/.cache", 1), ("~/.local/share", 1), ("~/.local/bin", 1), ("~/Documents", 1),
        ("/Applications", 1), ("/Library", 1), ("/Library/Application Support", 2), ("/Library/Caches", 1), ("/Library/Preferences", 1),
        ("/Library/Logs", 1), ("/Library/LaunchAgents", 1), ("/Library/LaunchDaemons", 1), ("/Library/PrivilegedHelperTools", 1),
        ("/Library/Extensions", 1), ("/Library/Frameworks", 1), ("/Library/PreferencePanes", 1), ("/Library/Audio/Plug-Ins", 2),
        ("/usr/local", 2), ("/Users/Shared", 1), ("/private/var/db/receipts", 1),
    ]
    /// Servicios que muchos programas llevan dentro, con una subcarpeta para cada uno.
    static let sharedByApps: Set<String> = ["~/Library/Caches/SentryCrash", "~/Library/Caches/io.sentry"]
    static let heavyFolders: Set<String> = [
        ".build", ".git", "node_modules", "site-packages", "installed-packages", "DerivedData", "Intermediates.noindex",
    ]
    /// Carpetas de ~ que no se recorren buscando enlaces rotos y entornos de Python.
    static let skippedInHome: Set<String> = Set(["Library", "Music", "Movies", "Pictures", ".Trash", ".claude"] + projects)

    /// Nunca son restos: macOS, la terminal, credenciales o carpetas comunes a muchos programas.
    static let protectedHome: Set<String> = [
        ".ssh", ".gnupg", ".Trash", ".DS_Store", ".CFUserTextEncoding", ".config", ".local", ".cache", ".gitconfig",
        ".zshrc", ".zprofile", ".zshenv", ".zsh_history", ".zsh_sessions", ".viminfo", ".netrc", ".swiftpm",
        ".emulator_console_auth_token", ".aws", ".npmrc", ".git-credentials", ".bash_profile", ".bashrc", ".profile", ".vimrc",
        ".password-store", ".bash_history", ".zcompdump", ".lesshst", ".ollama_history", ".claude", ".claude.json", ".claude.json.backup",
    ]
    static let systemIDs = [
        "com.apple", "group.com.apple", "systemgroup.com.apple", "is.workflow", "org.cups", "org.swift", "com.trolltech",
        "com.qtproject",
    ]
    static func isSystem(_ folder: String) -> Bool { folder.hasPrefix("com.apple.") || systemNames.contains(folder.normalized) }
    static let systemNames = appleNames.union(sharedNames)
    /// No son de Apple, pero en ellas hay cosas de varios programas.
    private static let sharedNames = Set(["Audio", "Avid", "CreativeCloud", "Google", "Homebrew", "Mozilla", "pip"].map(\.normalized))
    static let appleNames: Set<String> = Set([
        "Animoji", "App Store", "Apple", "Automator", "AddressBook", "BTServer", "ByHost", "CallHistoryDB",
        "CallHistoryTransactions", "CloudDocs", "ColorSync", "contactsd", "ControlCenter", "CoreSimulator", "CrashReporter",
        "DiagnosticReports", "DifferentialPrivacy", "DirectoryService", "DiskImages", "Dock", "familycircled", "FaceTime", "FileProvider",
        "GameKit", "GarageBand", "GeoServices", "homeenergyd", "iCloud", "icdd", "icloudmailagent", "identityservicesd",
        "iLifeMediaBrowser", "Instruments", "Knowledge", "livefsd", "locationaccessstored", "Logging", "Logic",
        "networkserviceproxy", "OpenDirectory", "PassKit", "ProApps", "Script Editor", "Spotlight", "SyncServices",
        "SystemConfiguration", "tipsd", "transparencyd", "videosubscriptionsd", "Xcode", "Xsan", "man", "FamilyCircle",
        "PhotosUpgrade", "SiriTTS", "askpermissiond", "CloudKit", "GameCenter", "stickersd", "cups", "Assistant", "Baseband", "Desktop Pictures",
        "PrivacyPreservingMeasurement", "WindowServer", "hidfw-crashlogs", "AppAnalytics",
    ].map(\.normalized))
}
