import Foundation

// MacClean --informe              → restos, por la terminal
// MacClean --programa <nombre>    → lo que dejaría ese programa («*»: marcado de antemano)
// MacClean                        → ventana
let arguments = CommandLine.arguments
func show(_ trace: Trace, mark: String = " ") {
    print("  \(mark) \(DiskSize.measure(trace.path).text) | \(trace.path.abbreviated) | \(trace.proof)\(trace.warning.map { " | ⚠ \($0)" } ?? "")")
}
func loadDetector() throws -> Detector {
    let reader = DiskReader()
    let detector = Detector(snapshot: Snapshot(reader), inventory: try .load(reader), lessons: Memory().lessons)
    print("Sin poder leer: \(reader.unreadable.map(\.abbreviated))")
    return detector
}

if arguments.contains("--informe") {
    let detector = try loadDetector()
    for item in detector.leftovers().sorted(by: { ($1.certainty, $0.name) < ($0.certainty, $1.name) }) {
        print("\(item.certainty) · \(item.name)")
        item.traces.forEach { show($0) }
    }
} else if let index = arguments.firstIndex(of: "--programa"), arguments.indices.contains(index + 1) {
    let detector = try loadDetector()
    for program in detector.inventory.programs where program.name.localizedCaseInsensitiveCompare(arguments[index + 1]) == .orderedSame {
        print("\(program.name) [\(program.kind)] \(program.path.abbreviated) · lo necesitan: \(detector.dependents(on: program))")
        detector.footprint(of: program).forEach { show($0, mark: detector.isSafeToSuggest($0) ? "*" : " ") }
    }
} else {
    MacCleanApp.main()
}
