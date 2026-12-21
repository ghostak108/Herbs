import SwiftUI

/// Farben und Schriftstile der Marke Herbs (Palette von Noah freigegeben, 2026-12-15). Werte im Asset-Katalog
/// (hell/dunkel); `run-contrast-tests.sh` prüft die Paare. Die Hydro-Farben bleiben für die bisherigen Bildschirme.
enum HerbsColors {
    /// Markenfläche (Vorlage: sattes Grün).
    static let green = Color("HerbsGreen")
    /// Verlaufsende und Fläche für kleinen Text auf Grün.
    static let greenDeep = Color("HerbsGreenDeep")
    /// Text, Logo und Linien auf Grün; Fläche des Pillen-Buttons.
    static let cream = Color("HerbsCream")
    /// Text auf dem Creme-Button.
    static let creamInk = Color("HerbsCreamInk")
    /// Hintergrund späterer Herbs-Bildschirme (H3-H5).
    static let paper = Color("HerbsPaper")
}

/// Alle Stile nutzen die System-Serif bzw. Dynamic-Type-Textstile (wachsen bis zur größten Stufe mit).
extension Font {
    /// Wortmarke „HERBS“ (Großbuchstaben und `kerning` setzt `HerbsWordmark`).
    static let herbsWordmark = Font.system(.largeTitle, design: .serif, weight: .semibold)
    static let herbsTitle = Font.system(.title2, design: .serif, weight: .semibold)
    /// Gesperrte Zeile über oder unter Titeln (Großbuchstaben setzt der Aufrufer).
    static let herbsOverline = Font.system(.caption, weight: .semibold)
    /// Hauptaussage im Startbild und Kartentitel (System-Serif).
    static let herbsHero = Font.system(.title, design: .serif, weight: .semibold)
    static let herbsCardTitle = Font.system(.headline, design: .serif, weight: .semibold)
    static let herbsButton = Font.system(.callout, weight: .medium)
}

extension View {
    /// Kartenüberschrift: `herbsCardTitle`, bei den größten Schriftstufen auf etwa 33 pt gedeckelt, damit sie
    /// kleiner bleibt als der Seitentitel (der ist in `HerbsNavigationBar` auf 40 pt gedeckelt). Bis `xxxLarge` unverändert.
    func herbsCardTitleStyle() -> some View {
        font(.herbsCardTitle).dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
