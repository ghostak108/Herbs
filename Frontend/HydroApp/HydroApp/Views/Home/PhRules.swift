import Foundation

// Regeln für die Karte „Säuregrad“ (Start) und die pH-Kurve (Verlauf): reine Logik ohne UI.
// Der „grüne Bereich“ ist die Sperrgrenze `ph_guard` (so entscheidet auch das Gerät über das Düngen); fehlt sie,
// gelten die Grenzwerte der Einstellungen. Zahlen für Ziel-pH erfindet die App nicht.

/// Lage des Messwerts auf der Skala (0 = ganz links/sauer, 1 = ganz rechts/basisch) und grüner Bereich.
nonisolated struct PhGauge: Sendable, Equatable {
    var value: Double
    var position: Double
    /// Grüner Bereich als Anteile der Skala; `nil` = offen auf dieser Seite (`bandHi == nil`: bis zum rechten Rand).
    var bandLo: Double?
    var bandHi: Double?
    var hasBand: Bool
    var verdict: PhRules.Verdict
}

nonisolated enum PhRules {
    /// Dargestellter Ausschnitt der pH-Skala (Wasser für Pflanzen liegt weit innerhalb; Werte außerhalb stoßen am Rand an).
    static let scale: ClosedRange<Double> = 4...9

    /// Grüner Bereich: `ph_guard` hat Vorrang, sonst die Grenzwerte. Ohne jede Grenze `nil`.
    static func band(phGuard: PhGuard?, threshold: Threshold?) -> (lo: Double?, hi: Double?)? {
        if let g = phGuard, g.min != nil || g.max != nil { return (g.min, g.max) }
        if let t = threshold, t.min != nil || t.max != nil { return (t.min, t.max) }
        return nil
    }

    /// Anteil auf der Skala, an den Rändern abgeschnitten.
    static func fraction(_ value: Double) -> Double {
        let f = (value - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return Swift.min(Swift.max(f, 0), 1)
    }

    /// `nil` ohne verwertbaren Messwert (kein Sensor, Fehler, `NaN`).
    static func gauge(value: Double?, phGuard: PhGuard?, threshold: Threshold?) -> PhGauge? {
        guard let value, value.isFinite else { return nil }
        let band = band(phGuard: phGuard, threshold: threshold)
        return PhGauge(value: value, position: fraction(value),
                       bandLo: band?.lo.map(fraction), bandHi: band?.hi.map(fraction), hasBand: band != nil,
                       verdict: verdict(value: value, phGuard: phGuard, threshold: threshold))
    }

    enum Verdict: Sendable, Equatable { case inRange, tooAcidic, tooBasic, noRange }

    static func verdict(value: Double, phGuard: PhGuard?, threshold: Threshold?) -> Verdict {
        guard let band = band(phGuard: phGuard, threshold: threshold) else { return .noRange }
        if let lo = band.lo, value < lo { return .tooAcidic }
        if let hi = band.hi, value > hi { return .tooBasic }
        return .inRange
    }

    /// Kurzer Erklärsatz unter der Skala (Klartext, keine Handlungsanweisung: die steht im Hinweis der Karte).
    static func caption(_ verdict: Verdict) -> String {
        switch verdict {
        case .inRange: "Der Marker liegt im grünen Bereich: Der Säuregrad passt."
        case .tooAcidic: "Der Marker liegt links vom grünen Bereich: Das Wasser ist zu sauer."
        case .tooBasic: "Der Marker liegt rechts vom grünen Bereich: Das Wasser ist zu basisch."
        case .noRange: "Links ist das Wasser sauer, rechts basisch."
        }
    }

    /// Die pH-Kurve zeigt der einfache Verlauf nur, wenn das Gerät einen pH-Sensor meldet.
    static func isInstalled(_ status: SensorStatus?) -> Bool {
        guard let status else { return false }
        return status != .notInstalled && status != .unknown
    }
}
