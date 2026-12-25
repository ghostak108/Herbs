import SwiftUI

/// Werte-Seite: Was einen Blick braucht, steht einzeln oben, alles andere ruhig untereinander direkt auf dem Blatt.
struct ValuesList: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cards: [HomeCard]
    let gauge: (HomeCard) -> RangeGauge?

    var body: some View {
        let attention = HomeRules.attention(cards)
        let calm = cards.filter { !HomeRules.needsAttention($0) }
        VStack(spacing: 16) {
            ForEach(attention) { card in
                let color = badgeLevel(card.level).color
                HerbsCard(ornament: false, accent: color, fill: HerbsColors.paper) {
                    VStack(alignment: .leading, spacing: 10) {
                        row(card)
                        if let hint = card.hint { Text(hint).font(.hydroBody).foregroundStyle(HydroColors.ink) }
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(color, lineWidth: 1.5))
                .transition(.opacity)
            }
            if !calm.isEmpty {
                VStack(spacing: 14) {
                    ForEach(calm) { card in
                        if card.id != calm.first?.id { Divider() }
                        row(card)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: attention.map(\.id))
        .staggeredAppear(index: 1)
    }

    @ViewBuilder
    private func row(_ card: HomeCard) -> some View {
        let content = ValueRow(card: card, gauge: gauge(card))
        if HomeRules.opensHistory(cardID: card.id) {
            // Tab-Wechsel: die Startseite bleibt unverändert, nichts springt.
            Button {
                app.historyTarget = Metric(rawValue: card.id)
                app.selection = .simpleHistory
            } label: { content }
                .buttonStyle(.plain)
                .accessibilityHint("Öffnet den Verlauf")
                .accessibilityInputLabels([card.title])
        } else { content }
    }
}

/// Eine Zeile: Name und Zustand (Symbol, Wort, Farbe) links, der Wert groß rechts, darunter der gute Bereich.
private struct ValueRow: View {
    let card: HomeCard
    let gauge: RangeGauge?

    var body: some View {
        let level = badgeLevel(card.level)
        VStack(alignment: .leading, spacing: 8) {
            AdaptiveStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Label { Text(card.title) } icon: {
                        ClimateGlyph(symbol: card.symbol, cardID: card.id, value: card.valueText)
                            .foregroundStyle(Metric(rawValue: card.id)?.accent ?? HydroColors.brand)
                            .frame(minWidth: 22)   // gleiche Spalte, damit die Namen untereinander stehen
                    }
                    .herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: level.symbol).foregroundStyle(level.color)
                        // Wasser hat keine Zahl: Dort steht das Wort groß rechts und hier der Satz dazu.
                        Text(card.valueText == nil ? card.statement ?? card.word : card.word).foregroundStyle(HydroColors.inkSecondary)
                    }
                    .font(.hydroCaption)
                    .softChange(card.word)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value = card.valueText ?? (card.statement == nil ? nil : card.word) {
                    Text(value).font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(HydroColors.ink).rollingNumber(value)
                }
            }
            if let gauge { RangeTrack(gauge: gauge, level: card.level, slim: true).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityValue(["\(level.spokenName): \(card.word)", card.valueText].compactMap(\.self).joined(separator: ", "))
    }
}
