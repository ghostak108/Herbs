import SwiftUI

/// Karte im Herbs-Look: runde Ecken (24 pt), feine Kante, weicher Schatten (nur hell) und ein feines
/// Blatt-Ornament in der unteren Ecke. Das Ornament ist dekorativ und liegt hinter dem Inhalt.
/// `accent` legt einen weichen Farbschein in die obere Ecke.
struct HerbsCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let ornament: Bool
    private let accent: Color?
    private let fill: Color
    private let content: Content
    private let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    init(ornament: Bool = true, accent: Color? = nil, fill: Color = HydroColors.card, @ViewBuilder content: () -> Content) {
        self.ornament = ornament
        self.accent = accent
        self.fill = fill
        self.content = content()
    }

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(fill)
                    .overlay {
                        if let accent {
                            RadialGradient(colors: [accent.opacity(scheme == .light ? 0.16 : 0.22), .clear],
                                           center: .topLeading, startRadius: 4, endRadius: 190)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if ornament {
                            LeafOrnament(size: 72, mirrored: true, color: HydroColors.brand, opacity: 0.22)
                        }
                    }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(HydroColors.edge))
                    // Am Hintergrund, nicht an der Karte: Sonst werfen auch Knöpfe und Text darauf einen grauen Schein (C81).
                    .compositingGroup()
                    .shadow(color: scheme == .light ? .black.opacity(0.08) : .clear, radius: 10, y: 3)
            }
    }
}
