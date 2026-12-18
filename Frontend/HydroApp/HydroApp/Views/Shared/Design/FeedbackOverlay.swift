import SwiftUI

/// Rückmeldung nach einer Aktion als **schwebende Karte** über dem Inhalt (Regel „Knöpfe ohne Sprung“, H11a).
/// Früher stand die Karte als erstes Element im Scrollinhalt: Beim Drücken eines Knopfes wuchs der Inhalt um die
/// Kartenhöhe, alles darunter sprang nach unten (und wieder hoch, wenn sie verschwand). Als Overlay bleibt das Layout
/// unverändert. Erfolge blenden sich nach 6 s aus, Fehler bleiben bis zur nächsten Aktion oder zum Schließen stehen.
private struct FeedbackOverlay<Card: View>: ViewModifier {
    let feedback: ControlFeedback?
    let dismiss: () -> Void
    @ViewBuilder let card: (ControlFeedback) -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let feedback {
                    card(feedback)
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .frame(maxWidth: 720)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: feedback?.id)
            .task(id: feedback?.id) {
                guard feedback?.kind == .success else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { dismiss() }
            }
    }
}

extension View {
    /// Zeigt `feedback` schwebend über dem Inhalt; ändert weder Höhe noch Scrollposition.
    func feedbackOverlay<Card: View>(_ feedback: ControlFeedback?, dismiss: @escaping () -> Void,
                                     @ViewBuilder card: @escaping (ControlFeedback) -> Card) -> some View {
        modifier(FeedbackOverlay(feedback: feedback, dismiss: dismiss, card: card))
    }
}
