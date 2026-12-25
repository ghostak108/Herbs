import Foundation

/// Regeln der Seite „Grenzen“ (Regler mit zwei Griffen, C63): Einstellbereich, Schrittweite, Lage der Griffe und Sätze.
/// Ein Griff ganz am Rand heißt „keine Grenze“ (`nil`, Entscheidung 70). Die Prüfung („Minimum nicht über Maximum“) bleibt in `SettingsRules`.
nonisolated enum ThresholdRules {
    enum Bound: Sendable { case lower, upper }

    /// Bereich, den der Regler anbietet (die Hardware kann mehr; Zahlenfelder gibt es im Entwicklermodus).
    static func range(for metric: Metric) -> ClosedRange<Double> {
        switch metric {
        case .waterTempC: 10...35
        case .airTempC: 5...40
        case .ecMsCm: 0.5...3.5
        case .ph: 4...9
        case .levelPct: 0...100
        case .airHumidityPct: 20...100
        case .airPressureHpa: 950...1050
        case .waterLevelPct: 0...100
        case .lux: 0...60000
        }
    }

    static func step(for metric: Metric) -> Double {
        switch metric {
        case .waterTempC, .airTempC: 0.5
        case .ecMsCm, .ph: 0.1
        case .levelPct, .airHumidityPct, .waterLevelPct: 5
        case .airPressureHpa: 5
        case .lux: 1000
        }
    }

    /// Skala des Reglers. Gespeicherte Grenzen außerhalb des Einstellbereichs (Zahlenfelder im Entwicklermodus) erweitern sie, damit
    /// der Griff sie zeigt, statt sie still zu ändern. `stored` ist der Stand am Gerät, nicht der Entwurf: Sonst schrumpfte die Skala beim Ziehen.
    static func scale(for metric: Metric, stored: Threshold?) -> ClosedRange<Double> {
        let base = range(for: metric), known = [stored?.min, stored?.max].compactMap { $0 }
        return min(base.lowerBound, known.min() ?? base.lowerBound)...max(base.upperBound, known.max() ?? base.upperBound)
    }

    /// Abstand zwischen „keine Grenze“ ganz außen und dem ersten Wert der Skala, in Punkten.
    static let openStop = 26.0

    /// Lage eines Griffs auf einer Spur der Breite `width`.
    static func position(of value: Double?, bound: Bound, scale: ClosedRange<Double>, width: Double) -> Double {
        guard let value else { return bound == .lower ? 0 : width }
        let share = (value - scale.lowerBound) / (scale.upperBound - scale.lowerBound)
        return openStop + min(max(share, 0), 1) * max(width - 2 * openStop, 0)
    }

    /// Grenze an einer Stelle der Spur: gerastet, auf der Skala und mindestens eine Schrittweite von der Gegenseite entfernt.
    static func limit(at position: Double, bound: Bound, other: Double?, metric: Metric, scale: ClosedRange<Double>, width: Double) -> Double? {
        if bound == .lower ? position < openStop / 2 : position > width - openStop / 2 { return nil }
        let share = (position - openStop) / max(width - 2 * openStop, 1)
        return fitted(scale.lowerBound + share * (scale.upperBound - scale.lowerBound), bound: bound, other: other, metric: metric, scale: scale)
    }

    /// Eine Raststufe weiter (VoiceOver). Über den Rand hinaus heißt „keine Grenze“, von dort geht es zurück auf die Skala.
    static func stepped(_ value: Double?, up: Bool, bound: Bound, other: Double?, metric: Metric, scale: ClosedRange<Double>) -> Double? {
        let outward = up == (bound == .upper), edge = bound == .lower ? scale.lowerBound : scale.upperBound
        guard let value else { return outward ? nil : fitted(edge, bound: bound, other: other, metric: metric, scale: scale) }
        if outward, bound == .lower ? value <= edge : value >= edge { return nil }
        return fitted(value + (up ? 1 : -1) * step(for: metric), bound: bound, other: other, metric: metric, scale: scale)
    }

    private static func fitted(_ raw: Double, bound: Bound, other: Double?, metric: Metric, scale: ClosedRange<Double>) -> Double {
        let s = step(for: metric), tolerance = s / 1000
        var value = snap(raw, metric: metric)
        switch bound {
        case .lower:
            let highest = (other ?? scale.upperBound + s) - s
            if value > highest + tolerance { value = snap(((highest + tolerance) / s).rounded(.down) * s, metric: metric) }
        case .upper:
            let lowest = (other ?? scale.lowerBound - s) + s
            if value < lowest - tolerance { value = snap(((lowest - tolerance) / s).rounded(.up) * s, metric: metric) }
        }
        return min(max(value, scale.lowerBound), scale.upperBound)
    }

    /// Welchen Griff ein Finger meint; `nil`: keinen, er wollte wohl scrollen. Liegen beide gleich nah, entscheidet die Zugrichtung.
    static func grabbed(at x: Double, lower: Double, upper: Double, movingRight: Bool) -> Bound? {
        let reach = 28.0, toLower = abs(x - lower), toUpper = abs(x - upper)
        guard min(toLower, toUpper) <= reach else { return nil }
        if max(toLower, toUpper) <= reach, upper - lower < reach { return movingRight ? .upper : .lower }
        return toLower <= toUpper ? .lower : .upper
    }

    /// Der Schwimmerschalter kennt nur leer und voll: Statt eines Reglers gibt es einen Schalter mit diesem Wert.
    static let levelMinimum = 25.0

    /// Der gute Bereich als Satz. Fehlt eine Grenze, steht das ausdrücklich da.
    static func caption(for metric: Metric, threshold: Threshold) -> String {
        switch (threshold.min, threshold.max) {
        case let (low?, high?): "Gut von \(number(low, metric)) bis \(number(high, metric))\(unit(metric))"
        case let (low?, nil): "Gut ab \(number(low, metric))\(unit(metric)) · nach oben keine Grenze"
        case let (nil, high?): "Gut bis \(number(high, metric))\(unit(metric)) · nach unten keine Grenze"
        case (nil, nil): "Keine Grenze, keine Warnung"
        }
    }

    /// Eine Grenze zum Vorlesen, z. B. „16 °C“ oder „keine Grenze“.
    static func spoken(_ value: Double?, metric: Metric) -> String {
        value.map { number($0, metric) + unit(metric) } ?? "keine Grenze"
    }

    /// Kurzes Wort am Ende der Spur: „zu wenig“ unter „Nährstoffe“ genügt.
    static func endWord(for metric: Metric, bound: Bound, value: Double?) -> String {
        guard value != nil else { return "keine Grenze" }
        return metric == .ecMsCm ? (bound == .lower ? "zu wenig" : "zu viel") : word(for: metric, bound: bound)
    }

    private static func number(_ value: Double, _ metric: Metric) -> String {
        let digits = metric == .ecMsCm || metric == .ph ? 1...2 : 0...1
        return value.formatted(.number.precision(.fractionLength(digits)).locale(MetricFormat.locale))
    }

    /// Nur, wo die Zahl allein unklar wäre; „mS/cm“ und „lx“ bleiben dem Entwicklermodus.
    private static func unit(_ metric: Metric) -> String {
        switch metric {
        case .waterTempC, .airTempC: " °C"
        case .airHumidityPct: " %"
        default: ""
        }
    }

    /// Wovor eine Grenze warnt, in Alltagssprache.
    static func word(for metric: Metric, bound: Bound) -> String {
        switch (metric, bound) {
        case (.waterTempC, .lower), (.airTempC, .lower): "zu kalt"
        case (.waterTempC, .upper), (.airTempC, .upper): "zu warm"
        case (.ecMsCm, .lower): "zu wenig Dünger"
        case (.ecMsCm, .upper): "zu viel Dünger"
        case (.ph, .lower): "zu sauer"
        case (.ph, .upper): "zu basisch"
        case (.levelPct, .lower): "zu wenig Wasser"
        case (.levelPct, .upper): "zu voll"
        case (.airHumidityPct, .lower): "zu trocken"
        case (.airHumidityPct, .upper): "zu feucht"
        case (.lux, .lower): "zu dunkel"
        case (.lux, .upper): "zu hell"
        case (.airPressureHpa, .lower): "zu niedriger Luftdruck"
        case (.airPressureHpa, .upper): "zu hoher Luftdruck"
        case (.waterLevelPct, .lower): "zu wenig Wasser"
        case (.waterLevelPct, .upper): "zu voll"
        }
    }

    /// Wert auf die Schrittweite runden (Rauschen, z. B. 0,30000000000000004).
    static func snap(_ value: Double, metric: Metric) -> Double {
        let s = step(for: metric)
        return ((value / s).rounded() * s * 1000).rounded() / 1000
    }
}
