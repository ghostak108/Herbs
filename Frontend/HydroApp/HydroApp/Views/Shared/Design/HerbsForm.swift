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
        // Schriftfarbe hier gesetzt, sonst stünden Zeilen ohne eigene Farbe in Systemschwarz neben dem Markengrün.
        Form { content.listRowBackground(HydroColors.card).foregroundStyle(HydroColors.ink) }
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

/// Ein Satz am Seitenanfang statt eines zweiten Titels: sagt, was die Seite bewirkt.
struct HerbsIntro: View {
    let text: String?
    init(_ text: String?) { self.text = text }

    var body: some View {
        if let text {
            Text(text).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary).textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 4)
        }
    }
}

extension View {
    /// Eingabefeld auf einer Karte: zarte Herbs-Fläche statt des Systemrahmens (der ist dunkel schwarz). Direkt auf Papier: `fill` = Karte.
    func herbsField(fill: Color = HerbsColors.soft) -> some View {
        textFieldStyle(.plain)
            .foregroundStyle(HydroColors.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(HydroColors.edge))
    }
}

/// Zeile „Name: Wert“ mit lesbarem Wert (das System-Grau von `LabeledContent` hat nur etwa 3,4 : 1).
struct HerbsValueRow: View {
    let title: String
    let value: String
    init(_ title: String, value: String) { self.title = title; self.value = value }
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            // Nebeneinander bliebe beiden nur eine schmale Spalte („Ver-sion des Geräts“).
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value).foregroundStyle(HydroColors.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(title) { Text(value).foregroundStyle(HydroColors.inkSecondary) }
        }
    }
}

/// Schalterzeile, die als Ganzes antippbar ist (mind. 44 pt hoch): Ein Tipp auf die Beschriftung schaltet um,
/// nicht nur der Schalter selbst. Zentral, damit alle Schalterzeilen gleich reagieren.
/// Für VoiceOver bleibt nur der Schalter selbst (mit der Beschriftung als Namen) erhalten.
struct HerbsToggleRow<Label: View>: View {
    @Binding var isOn: Bool
    private let label: Label
    @State private var labelTaps = 0

    init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
        _isOn = isOn
        self.label = label()
    }

    var body: some View {
        HStack(spacing: 12) {
            label.frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            // Grün statt Marke: Im Dunkeln wäre die Marke Sand, der weiße Knopf darauf unsichtbar.
            Toggle(isOn: $isOn) { label }.labelsHidden().tint(HydroColors.green)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .onTapGesture {
            labelTaps += 1
            isOn.toggle()
        }
        // Den Schalter selbst begleitet iOS; nur das Antippen der Zeile braucht eine eigene Haptik.
        .hapticOnChange(labelTaps)
    }
}
