import SwiftUI

/// Farben des Designsystems. Die Werte liegen im Asset-Katalog (hell/dunkel); `run-contrast-tests.sh`
/// liest dieselben Colorsets und prüft die Kontraste (Text mind. 4,5 : 1).
enum HydroColors {
    /// Marke (C57): Hauptknöpfe, Auswahl, Tab und Listensymbole. Hell Dunkelgrün, dunkel Sand; Schrift darauf ist `onAccent`.
    static let brand = Color("HydroBrand")
    /// Ampel „alles gut“, sonst nichts: Die Marke ist fast so dunkel wie die Schrift und fiele als Zustand nicht auf.
    static let green = Color("HydroGreen")
    /// Wasser, Pumpe, Füllstand.
    static let water = Color("HydroWater")
    /// Dünger, Akzente.
    static let earth = Color("HydroEarth")
    /// Nur als Fläche; als Textfarbe `sunText` verwenden.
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
    /// Lufttemperatur (gebrannter Ton).
    static let clay = Color("HydroClay")
    /// Licht: Orange, damit es nie wie das Gelb für „Achtung“ aussieht (C79).
    static let light = Color("HydroLight")
    /// Alarm, „jetzt handeln“.
    static let alert = Color("HydroAlert")
    static let background = Color("HydroBackground")
    static let card = Color("HydroCard")
    static let ink = Color("HydroInk")
    static let inkSecondary = Color("HydroInkSecondary")
    /// Feine Kante um Karten und helle Pillen: Weiß auf Sand hat nur 1,03 : 1. Schriftfarbe mit 12 % Deckkraft, bei „Kontrast erhöhen“ 55 %.
    static let edge = Color("HydroEdge")
    /// Text auf gefüllten Flächen in Marke, Grün, Blau, Rot.
    static let onAccent = Color("HydroOnAccent")
}

extension Metric {
    /// Eigene Farbe je Messgröße (Karten-Schein, Verlaufskurven). Keine Warnfarben: Rot/Orange bleiben dem Zustand vorbehalten.
    var accent: Color {
        switch self {
        case .waterTempC: HydroColors.water
        case .ecMsCm: HydroColors.earth
        case .ph: HydroColors.indigo
        case .levelPct: HydroColors.teal
        case .airTempC: HydroColors.clay
        case .airHumidityPct: HydroColors.cyan
        case .lux: HydroColors.light
        // M2: Luftdruck eigene Farbe (Grau-Blau), Wasserstand wie der Füllstand (derselbe Tank).
        case .airPressureHpa: HydroColors.slate
        case .waterLevelPct: HydroColors.teal
        }
    }

    /// Farbe der Karte auf der Werte-Seite (C79): wie im Verlauf, nur der Tank ist blau wie Wasser.
    var tileTint: Color { self == .levelPct ? HydroColors.water : accent }
}
