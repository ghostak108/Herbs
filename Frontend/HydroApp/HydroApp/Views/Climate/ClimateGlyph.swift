import SwiftUI

/// Kleines Kartensymbol mit Bewegung für „Luft“ (Thermometer, wippt bei neuem Wert) und „Licht“ (Sonne pulst
/// dreimal, sobald die Karten zu sehen sind; Dauerpuls kostete mehr als die halbe CPU-Last der Werte-Seite, C45).
/// Andere Karten bleiben ruhig. Bei „Bewegung reduzieren“ und solange der Bereich ruht (`decorResting`) steht alles still; die Größe ändert sich nie (kein Layoutsprung).
struct ClimateGlyph: View {
    let symbol: String
    let cardID: String
    /// Der gezeigte Wert; ändert er sich, wippt das Thermometer einmal.
    let value: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.decorResting) private var resting
    /// Auslöser: gezeigter Wertwechsel (Thermometer) oder Ende der Pause (Sonne).
    @State private var plays = 0

    var body: some View {
        let image = Image(systemName: symbol)
        switch cardID {
        case Metric.lux.rawValue:
            image.symbolEffect(.pulse, options: .repeat(3), value: plays)
                .onChange(of: resting, initial: true) { if !reduceMotion && !resting { plays += 1 } }
        case Metric.airTempC.rawValue:
            image.symbolEffect(.bounce, options: .nonRepeating, value: plays)
                .onChange(of: value) { if !reduceMotion && !resting { plays += 1 } }
        default:
            image
        }
    }
}
