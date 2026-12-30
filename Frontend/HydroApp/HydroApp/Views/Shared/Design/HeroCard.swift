import SwiftUI

/// Karte mit der Pflanze der Startseite als Standbild, darunter der Inhalt (Meldungen, Einstellungen).
struct HeroCard<Content: View>: View {
    let mood: HomeLevel
    var height: CGFloat = 130
    @ViewBuilder let content: Content

    @Environment(\.colorScheme) private var scheme
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            PlantHero(mood: mood, topInset: 10, covered: true, ground: HydroColors.card).frame(height: height)
                .allowsHitTesting(false).accessibilityHidden(true)
            content.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(HydroColors.card)
        .clipShape(shape)
        .overlay(shape.strokeBorder(HydroColors.edge))
        .shadow(color: scheme == .light ? .black.opacity(0.08) : .clear, radius: 10, y: 3)
    }
}
