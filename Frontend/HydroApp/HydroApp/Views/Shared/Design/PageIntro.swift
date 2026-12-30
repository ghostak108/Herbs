import SwiftUI

/// Ein Satz direkt unter dem Seitentitel (Verlauf, Pflege). Gibt es etwas Wichtigeres (`notice`), steht es an derselben Stelle in Gelb,
/// damit darunter nichts verrutscht. Auf breiten Flächen (`pageTitle`) stehen Titel und Verbindungsanzeige mit hier, bündig zu den Karten.
struct PageIntro: View {
    let text: String
    var notice: String?
    /// Gesprochen vor `notice`, wo die Farbe allein es erklärt.
    var spokenPrefix = ""

    @Environment(\.pageTitle) private var pageTitle

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let pageTitle {
                HStack {
                    Text(pageTitle).font(.herbsHero).foregroundStyle(HydroColors.ink).dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    ConnectionBadge().dynamicTypeSize(...DynamicTypeSize.xxxLarge)     // Ausnahme 200 %: wie in der Leiste
                }
            }
            line
        }
    }

    private var line: some View {
        SwapChange(value: notice, key: { $0 }) { notice, fade in
            Text(notice ?? text)
                .foregroundStyle(notice == nil ? HydroColors.inkSecondary : HydroColors.sunText)
                .modifier(fade)
                .accessibilityLabel(notice.map { spokenPrefix + $0 } ?? text)
        }
        .font(.hydroBody)
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // nicht größer als der Seitentitel
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
        .padding(.top, -10)     // gehört zum Seitentitel darüber
        #else
        .padding(.top, pageTitle == nil ? 0 : -10)     // Unterseiten am Mac: Darüber liegt nur die Fensterleiste
        #endif
    }
}
