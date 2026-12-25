import SwiftUI

/// Zeile mit Pfeil in einer Karte (Einstellungen, C63): Symbol, Titel, rechts ein kurzer Wert, darunter auf Wunsch ein Satz.
/// Als Beschriftung eines `NavigationLink`; die ganze Zeile ist antippbar.
struct CardRow: View {
    let title: String
    var symbol: String?
    var value = ""
    var detail: String?
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 26.0

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(HydroColors.brand).frame(width: symbolWidth).accessibilityHidden(true)
            }
            // Bei größter Schrift rückt der Wert unter den Titel, sonst bricht der mitten im Wort um.
            AdaptiveStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(HydroColors.ink)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(HydroColors.inkSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)     // kein `Spacer`: Der hielte untereinander eine Lücke frei
                if !value.isEmpty { Text(value).foregroundStyle(HydroColors.inkSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            CardChevron()
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 48)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)     // nie größer als der Seitentitel
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Seite aus Karten unter einem Seitensatz (Einstellungen, Hilfe).
struct CardPage<Content: View>: View {
    var intro: String?
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let intro { PageIntro(text: intro) }
                content
            }
            .foregroundStyle(HydroColors.ink)
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            // Fließtext nie größer als der Seitentitel.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

/// Pfeil am Ende einer Zeile, die weiterführt.
struct CardChevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(HydroColors.inkSecondary)
            .accessibilityHidden(true)
    }
}

/// Karte aus Zeilen mit feinen Trennlinien.
struct RowCard<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        HerbsCard(ornament: false) {
            VStack(spacing: 4) {
                ForEach(items) { item in
                    VStack(spacing: 4) {
                        if item.id != items.first?.id { Divider() }
                        row(item)
                    }
                }
            }
            .padding(.vertical, -8)
        }
    }
}
