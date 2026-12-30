import SwiftUI

/// Kartenkopf (C59): großer Titel, rechts das Ampelzeichen, darunter ein kurzer Satz, dessen erstes Wort die Farbe der Ampel trägt.
/// Das Zeichen ist immer gleich breit und das Wort steht im Satz, deshalb verdrängt auch „Viel zu viel Dünger“ nie den Titel.
struct StatusHeader: View {
    /// Alles, was gemeinsam wechselt. Ein Wert, damit nie der alte Satz die neue Farbe trägt.
    struct Status: Equatable {
        var level: StatusBadge.Level
        var word: String
        /// Rest des Satzes samt Trenner, z. B. „ · das Wasser hat 21 °C“.
        var rest = ""
        /// Eigenes Zeichen statt der Ampel.
        var symbol: String?

        /// „unbekannt: hell“ verwirrt: Ohne Urteil sagt das Wort schon alles.
        var spoken: String {
            let sentence = word + rest.replacingOccurrences(of: " · ", with: ", ")
            return level == .neutral ? sentence : "\(level.spokenName): \(sentence)"
        }
    }

    let title: String
    let status: Status
    /// Sätze, zwischen denen ein Tipp wechselt: Der längste gibt die Höhe vor, damit darunter nichts verrutscht (Pflege).
    var reserved: [Status] = []
    /// Ganze Aussagen als Titel („Wasserstand unklar: Die Pumpe ist aus“) brauchen mehr als eine Zeile.
    var titleLines = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(title).font(.herbsTitle).foregroundStyle(HydroColors.ink)
                    .lineLimit(lineLimit).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: lineLimit > 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                SwapChange(value: status, key: { $0.level }) { status, fade in
                    // Der unsichtbare Kreis gibt das Maß vor: Das Dreieck ist niedriger, sonst wäre die Karte bei Rot kürzer.
                    Image(systemName: "circle.fill").hidden()
                        .overlay { Image(systemName: status.symbol ?? status.level.symbol).foregroundStyle(status.level.color).fixedSize() }
                        .font(.title.weight(.semibold)).modifier(fade)
                }
                .accessibilityHidden(true)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // bleibt kleiner als der Seitentitel
            ZStack(alignment: .topLeading) {
                // Platz für die üblichen Sätze, damit die Karte beim Wechsel des Zustands gleich hoch bleibt.
                Text(" ").lineLimit(lines, reservesSpace: true).accessibilityHidden(true)
                ForEach(Array(reserved.enumerated()), id: \.offset) { _, other in
                    sentence(other).fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                }
                SwapChange(value: status, key: { $0.word }) { status, fade in
                    sentence(status).fixedSize(horizontal: false, vertical: true).modifier(fade)
                        .accessibilityLabel(status.spoken)
                }
            }
            .font(.subheadline)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        }
    }

    /// Bei Bedienungshilfen-Schrift trennt sich „Wassertempera-tur“: In einer Zeile wäre es auf halbem Weg zu 200 % abgeschnitten (C77).
    private var lineLimit: Int { typeSize.isAccessibilitySize ? max(titleLines, 2) : titleLines }
    private var lines: Int { typeSize > .xLarge ? 2 : 1 }

    private func sentence(_ status: Status) -> Text {
        let word = Text(status.word).fontWeight(.semibold).foregroundStyle(status.level.color)
        return Text("\(word)\(Text(status.rest).foregroundStyle(HydroColors.inkSecondary))")
    }
}

extension StatusHeader.Status {
    init(_ line: CareLine, symbol: String? = nil) {
        self.init(level: badgeLevel(line.level), word: line.word, rest: line.rest, symbol: symbol)
    }
}
