import SwiftUI

/// Leerzustand im Herbs-Look: Blatt-Illustration (wiegt sich beim Erscheinen aus und steht dann still), Serif-Titel und ein erklärender Satz.
/// Für „nichts los“-Zustände, die gut sind („alles ruhig“); Fehler und fehlende Verbindung bleiben bei `NoConnectionView`.
struct HerbsEmptyState: View {
    let title: String
    let message: String
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            LeafOrnament(size: 120, color: HydroColors.brand, opacity: 0.7)
                .rotationEffect(.degrees(settled || reduceMotion ? 0 : -9), anchor: .bottomLeading)
                .padding(.bottom, 4)
            Text(title).font(.herbsHero).foregroundStyle(HydroColors.ink)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(message).font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .onAppear {
            // Einmal ausschwingen statt endlos wiegen: kostet danach keinen Strom (vorher 3 % CPU auf einer leeren Seite).
            withAnimation(reduceMotion ? nil : .spring(duration: 1.4, bounce: 0.6)) { settled = true }
        }
    }
}

#Preview("alles ruhig") {
    HerbsEmptyState(title: "Keine Meldungen, alles ruhig", message: "In den letzten 7 Tagen ist nichts passiert.")
        .background(HerbsColors.paper)
}
