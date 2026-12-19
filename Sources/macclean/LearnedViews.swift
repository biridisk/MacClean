import SwiftUI

struct LearnedNotes: View {
    var body: some View {
        CardList {
            TitledCard(title: "No es basura") { Text("No te lo propongo para quitar. Sigue visible al final de Restos.") }
            TitledCard(title: "Es de…") { Text("Sale de Restos y aparece al desinstalar ese programa. También lo que confirmas en Probar.") }
            TitledCard(title: "Olvidar") { Text("Borra la respuesta. No toca el archivo.") }
        }
    }
}

struct LessonList: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let lessons = store.memory.lessons.values.sorted { $0.path < $1.path }
        if lessons.isEmpty {
            ContentUnavailableView("Todavía no he aprendido nada", systemImage: "graduationcap",
                                   description: Text("Responde «No es basura» o «Es de…» en Restos. Aquí verás cada respuesta y podrás olvidarla."))
        } else {
            CardList {
                section("No es basura", lessons.filter { !$0.answer.isOwner })
                section("Es de…", lessons.filter(\.answer.isOwner))
            }
        }
    }

    private func section(_ title: String, _ lessons: [Memory.Lesson]) -> some View {
        CardSection(title: title, items: lessons) { lesson in
            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text(lesson.path.abbreviated).textSelection(.enabled)
                    Text(lesson.answer.text + (lesson.seenInTrial == true ? ", visto en una prueba" : "")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                FinderButton(path: lesson.path)
                Button("Olvidar") { store.learn(nil, [lesson.path]) }.buttonStyle(PillButtonStyle())
            }
        }
    }
}
