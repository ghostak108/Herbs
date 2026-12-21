import SwiftUI

extension View {
    /// Papierhintergrund für `Form`/`List` im Herbs-Look (die Zellen setzt `HerbsForm`).
    func herbsForm() -> some View {
        scrollContentBackground(.hidden).background(HerbsColors.paper)
    }
}

/// `Form`, deren Zellen die Kartenfarbe der übrigen Karten tragen (sonst im Dunkelmodus neutral grau auf grünem Grund).
/// `listRowBackground` wirkt nur auf Zeilen im Inhalt, nicht auf dem `Form` selbst; darum der Container.
struct HerbsForm<Content: View>: View {
    private let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        Form { content.listRowBackground(HydroColors.card) }
    }
}

/// Abschnittstitel in einer `Section` (System-Serif, kein Großbuchstaben-Zwang).
struct HerbsSectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).herbsCardTitleStyle().foregroundStyle(HydroColors.ink).textCase(nil)
    }
}

/// Schalterzeile, die als Ganzes antippbar ist (mind. 44 pt hoch): Ein Tipp auf die Beschriftung schaltet um,
/// nicht nur der Schalter selbst. Zentral, damit alle Schalterzeilen gleich reagieren.
/// Für VoiceOver bleibt nur der Schalter selbst (mit der Beschriftung als Namen) erhalten.
struct HerbsToggleRow<Label: View>: View {
    @Binding var isOn: Bool
    private let label: Label

    init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        _isOn = isOn
        self.label = label()
    }

    var body: some View {
        HStack(spacing: 12) {
            label.frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            Toggle(isOn: $isOn) { label }.labelsHidden()
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }
}
