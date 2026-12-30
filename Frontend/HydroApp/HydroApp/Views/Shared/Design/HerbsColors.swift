import SwiftUI

/// Farben und Schriftstile der Marke Herbs (Grün `#183A2A` und Sand `#FFFBF2` von Noah, C57, 2026-12-23). Werte im Asset-Katalog
/// (hell/dunkel); `run-contrast-tests.sh` prüft die Paare. Die Hydro-Farben bleiben für die bisherigen Bildschirme.
enum HerbsColors {
    /// Markenfläche (Willkommen).
    static let green = Color("HerbsGreen")
    /// Verlaufsende und Fläche für kleinen Text auf Grün.
    static let greenDeep = Color("HerbsGreenDeep")
    /// Farbton der iPad-Seitenleiste: trägt weiße Schrift (Auswahl) und zeichnet zugleich die übrigen Symbole (C51).
    static let sidebar = Color("HerbsSidebar")
    /// Text, Logo und Linien auf Grün; Fläche des Pillen-Buttons.
    static let cream = Color("HerbsCream")
    /// Text auf dem Creme-Button.
    static let creamInk = Color("HerbsCreamInk")
    /// Hintergrund aller Bildschirme.
    static let paper = Color("HerbsPaper")
    /// Leise Pille auf einer Karte (Weiß auf Weiß wäre unsichtbar).
    static let soft = Color("HerbsSoft")
}

/// Alle Stile nutzen die System-Serif bzw. Dynamic-Type-Textstile (wachsen bis zur größten Stufe mit).
extension Font {
    /// Wortmarke „HERBS“ (Großbuchstaben und `kerning` setzt `HerbsWordmark`).
    static let herbsWordmark = Font.system(.largeTitle, design: .serif, weight: .semibold)
    static let herbsTitle = Font.system(.title2, design: .serif, weight: .semibold)
    /// Gesperrte Zeile über oder unter Titeln (Großbuchstaben setzt der Aufrufer).
    static let herbsOverline = Font.system(.caption, weight: .semibold)
    /// Hauptaussage auf der Startbühne.
    static let herbsStage = Font.system(.largeTitle, design: .serif, weight: .semibold)
    /// Hauptaussage leerer Seiten und Kartentitel (System-Serif).
    static let herbsHero = Font.system(.title, design: .serif, weight: .semibold)
    static let herbsCardTitle = Font.system(.headline, design: .serif, weight: .semibold)
}

extension View {
    /// Kartenüberschrift: `herbsCardTitle`, bei den größten Schriftstufen auf 40 pt (235 %) gedeckelt, damit sie
    /// kleiner bleibt als der Seitentitel (der ist in `HerbsNavigationBar` auf 48 pt gedeckelt). Bis `xxxLarge` unverändert.
    func herbsCardTitleStyle() -> some View {
        font(.herbsCardTitle).dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }
}
