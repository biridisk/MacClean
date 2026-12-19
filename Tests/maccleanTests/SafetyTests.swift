import XCTest
@testable import macclean

/// Lo que no puede fallar: qué toca el administrador, que sea todo o nada, y qué se considera en uso.
final class SafetyTests: XCTestCase {
    private var folder = ""

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("macclean-\(UUID())").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        folder = try macclean.run("/bin/realpath", [path])
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(atPath: folder) }

    private func file(_ name: String) throws -> String {
        let path = folder + "/" + name
        try FileManager.default.createDirectory(atPath: path.parentFolder, withIntermediateDirectories: true)
        try "x".write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }
    /// La misma orden y el mismo entrecomillado que en la app, sin privilegios.
    private func move(_ paths: [String]) throws -> String {
        let command = Remover.appleScriptQuoted(Remover.moveCommand(paths, owner: getuid()))
        return try macclean.run("/usr/bin/osascript", ["-e", "do shell script \"\(command)\""])
    }

    func testAdminOnlyTouchesItsFolders() {
        for path in ["/Library/Audio/Plug-Ins/HAL/eqMac.driver", "/usr/local/bin/docker"] { XCTAssertTrue(Remover.adminMayTouch(path), path) }
        for path in ["/Library/Caches/", "/Library/Caches/../../etc", "/Library/Preferences/com.apple.x.plist", "/System/x", "/etc/sudoers",
                     "/usr/local/bin/a\nb", NSHomeDirectory() + "/Documents", "/Library/CachesX/y"] {
            XCTAssertFalse(Remover.adminMayTouch(path), path)
        }
    }

    func testMovesEverythingKeepingItsRoute() throws {
        let odd = try file("a/con 'comi\"lla $(touch x) \\"), link = folder + "/a/roto"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/no/existe")
        let moved = try move([odd, link])
        for path in [odd, link] { XCTAssertFalse(path.isPresent); XCTAssertTrue((moved + path).isPresent) }
        try FileManager.default.removeItem(atPath: moved)
    }

    func testGivesEverythingBackIfOneFails() throws {
        let one = try file("a/uno"), inside = try file("real/dos")
        try FileManager.default.createSymbolicLink(atPath: folder + "/trampa", withDestinationPath: folder + "/real")
        for bad in [folder + "/trampa/dos", folder + "/a/no existe"] {
            XCTAssertThrowsError(try move([one, bad]))
            XCTAssertTrue(one.isPresent && inside.isPresent)
        }
    }

    func testNamesInUse() {
        func app(_ name: String, _ id: String) -> Program { Program(name: name, kind: .app, bundleID: id, path: "/Applications/\(name).app") }
        let bitwig = app("Bitwig Studio", "com.bitwig.studio"), zed = app("Zed", "dev.zed.Zed")
        let all = Inventory(programs: [bitwig, zed], pluginIDs: [], commands: ["arduino-cli": "/opt/homebrew/Cellar/arduino-cli/1/bin/arduino-cli"])
        XCTAssertTrue(all.usesName("Zed") && all.usesName("Bitwig"))
        XCTAssertFalse(all.usesName("Zedd"))
        XCTAssertEqual(all.commandSharing("arduino"), "arduino-cli")
        let without = all.without(bitwig)
        XCTAssertFalse(without.usesName("Bitwig"))
        XCTAssertTrue(without.removedOwnsName("Bitwig"))
        XCTAssertFalse(without.removedOwnsName("Bitwiggle"))
        XCTAssertFalse(Inventory.covers("com.docker", "com.dockerfoo"))
    }

    func testPreferenceFoldersMayHoldData() throws {
        func trace(_ path: String) -> Trace { Trace(path: path, proof: "", certainty: .low) }
        XCTAssertTrue(trace(try file("Library/Preferences/Maxon/library").parentFolder).mayHoldData)
        XCTAssertFalse(trace(try file("Library/Preferences/com.x.y.plist")).mayHoldData)
        XCTAssertFalse(trace(try file("Library/Caches/x/y").parentFolder).mayHoldData)
        XCTAssertTrue(trace(try file("Documents/x")).mayHoldData)
    }

    private func app(_ name: String, _ id: String) -> Program { Program(name: name, kind: .app, bundleID: id, path: "/Applications/\(name)-de-prueba.app") }
    private func inventory(_ programs: [Program], plugins: [String] = []) -> Inventory { Inventory(programs: programs, pluginIDs: plugins, commands: [:]) }
    private func detector(_ programs: [Program], plugins: [String] = [], _ lessons: [Memory.Lesson]) -> Detector {
        Detector(snapshot: Snapshot(DiskReader()), inventory: inventory(programs, plugins: plugins), lessons: Dictionary(uniqueKeysWithValues: lessons.map { ($0.path, $0) }))
    }

    func testTrialFindsOnlyWhatAppeared() throws {
        let old = app("Vieja", "com.vieja.Vieja"), new = app("Nueva", "com.nueva.Nueva")
        let inner = Program(name: "Uninstall Nueva", kind: .app, bundleID: nil, path: folder + "/Support/Nueva/Uninstall Nueva.app")
        _ = try file("Support/Vieja/datos"); let answered = try file("Support/Google/viejo")
        let folders = [(folder + "/Support", 2), (folder + "/Prefs", 1)]
        let before = Trial(inventory: inventory([old], plugins: ["com.antes.plugin"]), DiskReader(), folders: folders)
        _ = try file("Support/Nueva/a"); _ = try file("Support/cosarara/a"); _ = try file("Support/Vieja/cache-nueva"); _ = try file("Support/Google/Nueva")
        for name in ["com.nueva.Nueva", "com.vieja.Vieja", "com.marca.plugin", "com.antes.plugin"] { _ = try file("Prefs/\(name).plist") }
        _ = try file("Support/respondida/a")
        let spared = folder + "/Support/respondida"
        XCTAssertTrue(answered.isPresent)

        let result = before.compare(with: inventory([old, new, inner], plugins: ["com.antes.plugin", "com.marca.plugin"]), DiskReader(),
                                    lessons: [spared: .init(path: spared, answer: .notJunk)], folders: folders)
        XCTAssertEqual(result.programs, [new], "Un desinstalador dentro de los datos no es un programa")
        let groups = Dictionary(grouping: result.traces) { result.origin(of: $0, for: new) }.mapValues { Set($0.map { String($0.path.dropFirst(folder.count + 1)) }) }
        XCTAssertEqual(groups[.program], ["Support/Nueva", "Support/Google/Nueva", "Prefs/com.nueva.Nueva.plist"])
        XCTAssertEqual(groups[.unknown], ["Support/cosarara", "Prefs/com.marca.plugin.plist"])
        XCTAssertEqual(groups[.other], ["Support/Vieja/cache-nueva", "Prefs/com.vieja.Vieja.plist", "Prefs/com.antes.plugin.plist"])
        XCTAssertEqual(Trial.Review(result).ticked.count, 3)
    }

    func testLearnedButSharedCarriesWarning() throws {
        let path = try file("Library/Caches/com.fabricante.helper/x").parentFolder
        let foo = app("Foo", "com.fabricante.Foo"), bar = app("Bar", "com.fabricante.Bar")
        let lesson = Memory.Lesson(path: path, answer: .belongs(key: foo.key, name: "Foo"), seenInTrial: true)
        func found(_ programs: [Program]) -> Trace? { detector(programs, [lesson]).footprint(of: foo).first { $0.path == path } }
        XCTAssertEqual(found([foo])?.isHarmless, true)
        XCTAssertEqual(found([foo, bar])?.isHarmless, false)
        XCTAssertNil(detector([foo], [lesson]).leftovers().flatMap(\.traces).first { $0.path == path })
    }

    func testFolderHoldingSomethingSparedCarriesWarning() throws {
        let inner = try file("Library/Caches/Compartida/Foo/x").parentFolder, parent = inner.parentFolder
        let mine = Memory.Lesson(path: parent, answer: .belongs(key: "com.nadie.Nada", name: "Nada"))
        func found(_ answer: Memory.Answer) -> Trace? {
            detector([app("Foo", "com.foo.Foo")], [mine, .init(path: inner, answer: answer)]).leftovers().flatMap(\.traces).first { $0.path == parent }
        }
        XCTAssertEqual(found(.notJunk)?.isHarmless, false)
        XCTAssertEqual(found(.belongs(key: "com.foo.Foo", name: "Foo"))?.isHarmless, false)
        XCTAssertEqual(found(.belongs(key: "com.otra.Otra", name: "Otra"))?.isHarmless, true)
    }

    func testUpdaterFolderBelongsToItsApp() {
        let without = inventory([app("OpenCode", "ai.opencode.desktop")]).without(app("OpenCode", "ai.opencode.desktop"))
        XCTAssertTrue(without.removedOwns(Snapshot.label(of: "/x/@opencodedesktop-updater")))
    }
}
