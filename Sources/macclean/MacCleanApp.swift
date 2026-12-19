import SwiftUI

struct MacCleanApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        Window("MacClean", id: "principal") {
            MainView()
                .environmentObject(store)
                .frame(minWidth: 980, minHeight: 600)
                .task { await store.scan() }
        }
        .defaultSize(width: 1180, height: 740)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Volver a buscar") { Task { await store.scan() } }.keyboardShortcut("r").disabled(!store.canScan)
            }
        }
    }
}

private enum Page: String, CaseIterable, Identifiable {
    case leftovers = "Restos", uninstall = "Desinstalar", trial = "Probar", learned = "Lo aprendido"
    var id: Self { self }
    var icon: String {
        switch self {
        case .leftovers: "sparkle.magnifyingglass"
        case .uninstall: "trash"
        case .trial: "testtube.2"
        case .learned: "graduationcap"
        }
    }
}

private struct MainView: View {
    @EnvironmentObject private var store: Store
    @AppStorage("pantalla") private var page: Page = .leftovers
    @State private var chosen: Set<String> = []
    @AppStorage("programa") private var program: String?

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                switch page {
                case .uninstall: ProgramList(selection: $program)
                case .trial: TrialSteps()
                case .learned: LearnedNotes()
                case .leftovers: LeftoverList(selection: $chosen, uninstall: show)
                }
                Divider()
                SystemStatus().padding(12)
            }
            .scrollContentBackground(.hidden)
            .frame(minWidth: 300, idealWidth: 340, maxWidth: 460, maxHeight: .infinity)
            Group {
                switch page {
                case .uninstall: UninstallDetail(id: program)
                case .trial: TrialDetail()
                case .learned: LessonList()
                case .leftovers: LeftoverDetail(chosen: chosen)
                }
            }
            .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity)
        }
        .tint(.brand)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Pills(options: Page.allCases, selection: $page, shortcuts: true) {
                    Label($0.rawValue, systemImage: $0.icon).labelStyle(.titleAndIcon).padding(.horizontal, 5)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Volver a buscar", systemImage: "arrow.clockwise") { Task { await store.scan() } }.disabled(!store.canScan)
            }
        }
        .navigationTitle("MacClean")
        .dropDestination(for: URL.self) { urls, _ in
            guard let found = store.programs.first(where: { program in urls.contains { $0.path == program.path } }) else { return false }
            show(found)
            return true
        }
    }

    private func show(_ found: Program) {
        page = .uninstall
        program = found.id
    }
}

private struct SystemStatus: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let problem = store.memory.problem { Label(problem, systemImage: "graduationcap").labelStyle(.critical) }
            if let error = store.error { Label(error, systemImage: "xmark.octagon.fill").labelStyle(.critical) }
            if !store.unreadable.isEmpty {
                Label("No puedo leer \(store.unreadable.count) sitios", systemImage: "lock")
                    .help(store.unreadable.map(\.abbreviated).joined(separator: "\n"))
                Button("Dar acceso…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                }
                .buttonStyle(PillButtonStyle())
            }
            if store.trial != nil { Label("Prueba en marcha", systemImage: "testtube.2").labelStyle(.warning) }
            if store.scanning { HStack { ProgressView().controlSize(.small); Text("Buscando…") } }
            if store.freeSpace > 0 { Text("\(DiskSize(bytes: store.freeSpace).text) libres").foregroundStyle(.secondary) }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
