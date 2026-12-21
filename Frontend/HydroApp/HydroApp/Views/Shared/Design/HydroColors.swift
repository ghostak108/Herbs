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
    /// Verlauf: Grenzlinien und Kurven (Grafik mindestens 3 : 1 auf der Karte, im Kontrasttest geprüft).
    static let limit = Color("HydroLimit")
    static let teal = Color("HydroTeal")
    static let cyan = Color("HydroCyan")
    static let indigo = Color("HydroIndigo")
    /// Luftdruck: ruhiges Grau-Blau (Hintergrundwert, keine Pflanzengröße; nicht mit der Luftfeuchte in Cyan zu verwechseln).
    static let slate = Color("HydroSlate")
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
        case .ph: HydroColors.indigo
        case .levelPct: HydroColors.teal
        case .airTempC: .brown
        case .airHumidityPct: HydroColors.cyan
        case .lux: HydroColors.sunText
        // M2: Luftdruck eigene Farbe (Grau-Blau), Wasserstand wie der Füllstand (derselbe Tank).
        case .airPressureHpa: HydroColors.slate
        case .waterLevelPct: HydroColors.teal
        }
    }
}
