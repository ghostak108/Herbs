import SwiftUI

/// Vollflächiger Markenhintergrund: Verlauf Grün → tiefes Grün (hell und dunkel aus dem Asset-Katalog),
/// optional mit Blatt-Ornamenten in den unteren Ecken.
struct HerbsBackground: View {
    var ornaments = true

    var body: some View {
        LinearGradient(colors: [HerbsColors.green, HerbsColors.greenDeep], startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .bottomLeading) { if ornaments { LeafOrnament() } }
            .overlay(alignment: .bottomTrailing) { if ornaments { LeafOrnament(mirrored: true) } }
            .ignoresSafeArea()
    }
}
