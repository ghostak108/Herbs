import SwiftUI

/// Ein Satz direkt unter dem Seitentitel (Verlauf, Pflege). Gibt es etwas Wichtigeres (`notice`), steht es an derselben Stelle in Gelb,
/// damit darunter nichts verrutscht.
struct PageIntro: View {
    let text: String
    var notice: String?
    /// Gesprochen vor `notice`, wo die Farbe allein es erklärt.
    var spokenPrefix = ""

    var body: some View {
        SwapChange(value: notice, key: { $0 }) { notice, fade in
            Text(notice ?? text)
                .foregroundStyle(notice == nil ? HydroColors.inkSecondary : HydroColors.sunText)
                .modifier(fade)
                .accessibilityLabel(notice.map { spokenPrefix + $0 } ?? text)
        }
        .font(.hydroBody)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)     // nicht größer als der Seitentitel
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, -10)     // gehört zum Seitentitel darüber
    }
}
