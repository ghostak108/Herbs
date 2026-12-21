import SwiftUI

/// Kleines Kartensymbol mit Bewegung für „Luft“ (Thermometer, wippt bei neuem Wert) und „Licht“ (Sonne pulst sanft).
/// Andere Karten bleiben ruhig. Bei „Bewegung reduzieren“ steht alles still; die Größe ändert sich nie (kein Layoutsprung).
struct ClimateGlyph: View {
    let symbol: String
    let cardID: String
    /// Der gezeigte Wert; ändert er sich, wippt das Thermometer einmal.
    let value: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let image = Image(systemName: symbol)
        switch cardID {
        case Metric.lux.rawValue:
            image.symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
        case Metric.airTempC.rawValue:
            image.symbolEffect(.bounce, options: .nonRepeating, value: reduceMotion ? nil : value)
        default:
            image
        }
    }
}
