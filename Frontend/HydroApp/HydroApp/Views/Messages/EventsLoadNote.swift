import SwiftUI

/// „Nicht geladen“ mit „Erneut versuchen“ (Meldungen und Ereignisse). Die App fragt auch von selbst alle 5 s nach.
struct EventsLoadNote: View {
    /// Ein Teil ist da, es fehlt nur Älteres.
    var partial = false
    @Environment(AppState.self) private var app
    @State private var isLoading = false

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 14) {
                StatusHeader(title: partial ? "Ältere fehlen noch" : "Nicht geladen",
                             status: .init(level: .notice, word: "Fehler beim Laden", rest: " · dein Herbs hat nicht richtig geantwortet"))
                // Beim Laden derselbe Knopf, nur gesperrt: Nichts verrutscht.
                Button {
                    isLoading = true
                    Task { await app.reloadEvents(); isLoading = false }
                } label: {
                    Text("Erneut versuchen").multilineTextAlignment(.center).opacity(isLoading ? 0 : 1).overlay { if isLoading { ProgressView() } }
                }
                .buttonStyle(PillButtonStyle(kind: .soft)).disabled(isLoading)
            }
        }
    }
}
