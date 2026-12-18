import SwiftUI

/// Farben des Designsystems. Die Werte liegen im Asset-Katalog (hell/dunkel); `run-contrast-tests.sh`
/// liest dieselben Colorsets und prüft die Kontraste (Text mind. 4,5 : 1).
enum HydroColors {
    /// Hauptfarbe: Auswahl, Hauptknöpfe, „alles gut“.
    static let green = Color("HydroGreen")
    /// Wasser, Pumpe, Füllstand.
    static let water = Color("HydroWater")
    /// Dünger, Akzente.
    static let earth = Color("HydroEarth")
    /// Nur als Fläche mit `onSun`-Text; als Textfarbe `sunText` verwenden.
    static let sun = Color("HydroSun")
    /// Gelb als Text oder Symbol (Hinweis, „bald nachsehen“).
    static let sunText = Color("HydroSunText")
    /// Alarm, „jetzt handeln“.
    static let alert = Color("HydroAlert")
    static let background = Color("HydroBackground")
    static let card = Color("HydroCard")
    static let ink = Color("HydroInk")
    static let inkSecondary = Color("HydroInkSecondary")
    /// Text auf gefüllten Flächen in Grün, Blau, Rot.
    static let onAccent = Color("HydroOnAccent")
    /// Text auf der gelben Fläche.
    static let onSun = Color("HydroOnSun")
}

extension Metric {
    /// Eigene Farbe je Messgröße (Karten-Schein, Verlaufskurven). Keine Warnfarben: Rot/Orange bleiben dem Zustand vorbehalten.
    var accent: Color {
        switch self {
        case .waterTempC: HydroColors.water
        case .ecMsCm: HydroColors.earth
        case .ph: .indigo
        case .levelPct: .teal
        case .airTempC: .brown
        case .airHumidityPct: .cyan
        case .lux: HydroColors.sunText
        }
    }
}
