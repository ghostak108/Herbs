import SwiftUI

/// Karte im Herbs-Look: runde Ecken (24 pt), Papierfläche, weicher Schatten (nur hell) und ein feines
/// Blatt-Ornament in der unteren Ecke. Das Ornament ist dekorativ und liegt hinter dem Inhalt.
/// Mit `symbol` und `accent` bekommt jede Karte ein eigenes Gesicht: großes Symbol der Messgröße statt Blatt
/// und ein weicher Farbschein in der oberen Ecke.
struct HerbsCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let ornament: Bool
    private let symbol: String?
    private let accent: Color?
    private let content: Content
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    init(ornament: Bool = true, symbol: String? = nil, accent: Color? = nil, @ViewBuilder content: () -> Content) {
        self.ornament = ornament
        self.symbol = symbol
        self.accent = accent
        self.content = content()
    }

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(HydroColors.card)
                    .overlay {
                        if let accent {
                            RadialGradient(colors: [accent.opacity(scheme == .light ? 0.16 : 0.22), .clear],
                                           center: .topLeading, startRadius: 4, endRadius: 190)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.system(size: 64, weight: .light))
                                .foregroundStyle((accent ?? HydroColors.green).opacity(scheme == .light ? 0.14 : 0.2))
                                .rotationEffect(.degrees(-14))
                                .offset(x: 10, y: 12)
                                .accessibilityHidden(true)
                        } else if ornament {
                            LeafOrnament(size: 72, mirrored: true, color: HydroColors.green, opacity: 0.22)
                        }
                    }
                    .clipShape(shape)
            }
            .shadow(color: scheme == .light ? .black.opacity(0.08) : .clear, radius: 10, y: 3)
    }
}
