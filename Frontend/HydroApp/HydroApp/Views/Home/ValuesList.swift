import SwiftUI

/// Werte-Seite (C79): Jeder Wert hat seine eigene Karte mit zartem Farbschein und großem Symbol. Auffälliges steht oben.
struct ValuesList: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let cards: [HomeCard]
    let gauge: (HomeCard) -> RangeGauge?

    var body: some View {
        let attention = HomeRules.attention(cards)
        VStack(spacing: 12) {
            ForEach(attention + cards.filter { !HomeRules.needsAttention($0) }) { tile($0) }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: attention.map(\.id))
        .staggeredAppear(index: 1)
    }

    @ViewBuilder
    private func tile(_ card: HomeCard) -> some View {
        let content = ValueTile(card: card, gauge: gauge(card))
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

/// Eine Karte: Name, Wert und Zustand (Zeichen und Wort) links, das Symbol rechts, darunter der gute Bereich.
/// Der Farbschein gehört zum Messwert, nie zum Zustand. Den zeigen Zeichen, Wort und bei Auffälligem der Rand.
private struct ValueTile: View {
    let card: HomeCard
    let gauge: RangeGauge?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    /// Ohne aktuellen Wert nimmt die Karte auch ihre Farbe zurück.
    private var tint: Color {
        card.level == .unknown ? HydroColors.inkSecondary : Metric(rawValue: card.id)?.tileTint ?? HydroColors.brand
    }

    var body: some View {
        let level = badgeLevel(card.level)
        let attention = HomeRules.needsAttention(card)
        VStack(alignment: .leading, spacing: 12) {
            if typeSize.isAccessibilitySize {
                // Große Schrift braucht die ganze Breite: Das Symbol steht darüber, nie unter dem Text.
                glyph(size: 32)
                texts(level)
            } else {
                HStack(spacing: 12) {
                    texts(level)
                    glyph(size: 44).frame(width: 60)
                }
            }
            if let gauge { RangeTrack(gauge: gauge, level: card.level, slim: true).accessibilityHidden(true) }
            if let hint = card.hint { Text(hint).font(.hydroBody).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background {
            let strength = scheme == .light ? 1.0 : 1.2
            shape.fill(LinearGradient(colors: [tint.opacity(0.15 * strength), tint.opacity(0.05 * strength)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay { shape.strokeBorder(attention ? level.color : contrast == .increased ? HydroColors.edge : tint.opacity(0.22), lineWidth: attention ? 1.5 : 1) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityValue(["\(level.spokenName): \(card.word)", card.valueText, card.hint].compactMap(\.self).joined(separator: ", "))
    }

    private func texts(_ level: StatusBadge.Level) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(card.title).herbsCardTitleStyle().foregroundStyle(HydroColors.ink)
            let value = card.valueText ?? card.word
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: level.symbol).font(.body.weight(.semibold)).foregroundStyle(level.color)
                Text(value).font(.title2.weight(.semibold).monospacedDigit()).foregroundStyle(HydroColors.ink).rollingNumber(value)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            // Unter der Zahl steht das Wort dazu. Ohne Zahl steht das Wort schon groß da, nur Wasser hat noch einen Satz.
            if let line = card.valueText == nil ? card.statement : card.word {
                Text(line).font(.hydroCaption).foregroundStyle(HydroColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .softChange(card.word)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func glyph(size: CGFloat) -> some View {
        ClimateGlyph(symbol: card.symbol, cardID: card.id, value: card.valueText)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(tint.opacity(0.9))
    }
}
