import SwiftUI

/// Leerzustand im Herbs-Look: Blatt-Illustration (wiegt sich sanft), Serif-Titel und ein erklärender Satz.
/// Für „nichts los“-Zustände, die gut sind („alles ruhig“); Fehler und fehlende Verbindung bleiben bei `NoConnectionView`.
struct HerbsEmptyState: View {
    let title: String
    let message: String
    @State private var sway = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            LeafOrnament(size: 120, color: HydroColors.green, opacity: 0.7)
                .rotationEffect(.degrees(sway ? 3 : -3), anchor: .bottomLeading)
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
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { sway = true }
        }
    }
}

#Preview("alles ruhig") {
    HerbsEmptyState(title: "Keine Meldungen, alles ruhig", message: "In den letzten 7 Tagen ist nichts passiert.")
        .background(HerbsColors.paper)
}
