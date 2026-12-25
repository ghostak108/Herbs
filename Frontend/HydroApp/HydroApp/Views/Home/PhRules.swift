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

/// Lage eines Messwerts zum guten Bereich, als Anteile der Leiste (0 = links, 1 = rechts).
nonisolated struct RangeGauge: Sendable, Equatable {
    var position: Double
    var bandLo: Double?
    var bandHi: Double?
    var hasBand: Bool

    var contains: Bool { position >= bandLo ?? 0 && position <= bandHi ?? 1 }
}

extension RangeGauge {
    /// Der gute Bereich füllt die mittlere Hälfte der Leiste, links und rechts bleibt je ein Viertel für „zu wenig“ und „zu viel“.
    nonisolated init?(value: Double, threshold: Threshold?) {
        guard let lo = threshold?.min, let hi = threshold?.max, hi > lo else { return nil }
        self.init(position: min(max(0.25 + (value - lo) / (hi - lo) * 0.5, 0), 1), bandLo: 0.25, bandHi: 0.75, hasBand: true)
    }
}

nonisolated enum PhRules {
    /// Grenzen einer Dashboard-Kachel. Beim pH zählt derselbe Bereich wie auf Start und in den Werten, sonst widersprechen sie sich.
    static func limits(_ metric: Metric, phGuard: PhGuard?, threshold: Threshold?) -> Threshold? {
        guard metric == .ph, let band = band(phGuard: phGuard, threshold: threshold) else { return threshold }
        return Threshold(min: band.lo, max: band.hi)
    }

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

    /// Die pH-Kurve zeigt der einfache Verlauf nur, wenn das Gerät einen pH-Sensor meldet.
    static func isInstalled(_ status: SensorStatus?) -> Bool {
        guard let status else { return false }
        return status != .notInstalled && status != .unknown
    }
}
