import SwiftUI

/// Blatt-Logo; `size` = Höhe (Breite folgt).
struct HerbsLogo: View {
    var size: CGFloat = 72
    var color: Color = HerbsColors.cream

    var body: some View {
        HerbsLogoShape()
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 16, 2), lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.9, height: size)
            .accessibilityHidden(true)
    }
}

/// Logo der Titelseite: Der Stiel wächst aus dem Boden, die Blätter klappen auf, danach wippen sie ab und zu.
/// Bei „Bewegung reduzieren“ steht es still, im Hintergrund und im Stromsparmodus ruht das Wippen.
struct GrowingHerbsLogo: View {
    var size: CGFloat = 72
    var color: Color = HerbsColors.cream

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stem: CGFloat = 0
    @State private var rightLeaf: CGFloat = 0
    @State private var leftLeaf: CGFloat = 0
    @State private var sway: CGFloat = 0
    @State private var paused = false

    var body: some View {
        HerbsLogoShape(stem: reduceMotion ? 1 : stem, rightLeaf: reduceMotion ? 1 : rightLeaf,
                       leftLeaf: reduceMotion ? 1 : leftLeaf, sway: reduceMotion ? 0 : sway)
            .stroke(color, style: StrokeStyle(lineWidth: max(size / 16, 2), lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.9, height: size)
            .accessibilityHidden(true)
            .decorPause($paused)
            .onAppear {
                // Kurz warten, bis die Abdeckung steht, sonst wächst das Logo ungesehen.
                withAnimation(.easeOut(duration: 0.5).delay(0.3)) { stem = 1 }
                withAnimation(.spring(duration: 0.75, bounce: 0.35).delay(0.6)) { rightLeaf = 1 }
                withAnimation(.spring(duration: 0.75, bounce: 0.35).delay(0.8)) { leftLeaf = 1 }
            }
            .task(id: paused || reduceMotion) {
                guard !paused, !reduceMotion else { return }
                do {
                    try await Task.sleep(for: .seconds(4))
                    while true {
                        withAnimation(.easeInOut(duration: 0.25)) { sway = -9 }
                        try await Task.sleep(for: .seconds(0.25))
                        withAnimation(.easeInOut(duration: 0.3)) { sway = 11 }
                        try await Task.sleep(for: .seconds(0.3))
                        withAnimation(.spring(duration: 0.7, bounce: 0.45)) { sway = 0 }
                        try await Task.sleep(for: .seconds(3.5))
                    }
                } catch { sway = 0 }
            }
    }
}

/// Wortmarke „HERBS“ (System-Serif), optional mit gesperrter Zeile darunter.
struct HerbsWordmark: View {
    var tagline: String?
    var color: Color = HerbsColors.cream
    /// `false`: Untertitel in normaler Schreibung (besser lesbar als gesperrte Versalien, A7).
    var uppercaseTagline = true

    var body: some View {
        VStack(spacing: 14) {
            // `kerning` hängt auch hinter dem letzten Buchstaben Abstand an; links gleich viel Platz lassen, sonst sitzt der Text zu weit links.
            Text("HERBS").font(.herbsWordmark).kerning(3).padding(.leading, 3).foregroundStyle(color)
                .accessibilityLabel("Herbs").accessibilityAddTraits(.isHeader)
            if let tagline {
                if uppercaseTagline {
                    Text(tagline.uppercased()).font(.herbsOverline).kerning(2).padding(.leading, 2).multilineTextAlignment(.center)
                        .foregroundStyle(color)
                } else {
                    Text(tagline).font(.callout).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .multilineTextAlignment(.center).foregroundStyle(color)
                }
            }
        }
    }
}
