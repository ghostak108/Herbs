import Foundation

/// Bedienhilfen für Grenzwerte im Standardmodus (Schalter + Slider): sinnvoller Einstellbereich, Schrittweite,
/// Alltagswörter und Startwert. Reine Logik, die Prüfung („Minimum nicht über Maximum“) bleibt in `SettingsRules`.
nonisolated enum ThresholdRules {
    enum Bound: Sendable { case lower, upper }

    /// Bereich, den der Slider anbietet (die Hardware kann mehr; Zahlenfelder gibt es im Entwicklermodus).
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

    /// Slider-Bereich für eine Seite: innerhalb des Einstellbereichs, ein vorhandener Wert darf ihn erweitern,
    /// und die untere Grenze bleibt unter der oberen (und umgekehrt).
    static func sliderRange(for metric: Metric, bound: Bound, current: Double?, other: Double?) -> ClosedRange<Double> {
        let base = range(for: metric)
        var lo = base.lowerBound, hi = base.upperBound
        if let current { lo = min(lo, current); hi = max(hi, current) }
        switch bound {
        case .lower: if let other { hi = max(lo, min(hi, other)) }
        case .upper: if let other { lo = min(hi, max(lo, other)) }
        }
        return lo...hi
    }

    /// Wort für „Alarm bei …“ in Alltagssprache.
    static func word(for metric: Metric, bound: Bound) -> String {
        switch (metric, bound) {
        case (.waterTempC, .lower), (.airTempC, .lower): "zu kalt"
        case (.waterTempC, .upper), (.airTempC, .upper): "zu warm"
        case (.ecMsCm, .lower): "zu wenig Nährstoffe"
        case (.ecMsCm, .upper): "zu viele Nährstoffe"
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

    /// Wert, wenn die Grenze eingeschaltet wird: Viertel bzw. Dreiviertel des Bereichs, auf die Schrittweite gerundet
    /// und passend zur Gegenseite.
    static func startValue(for metric: Metric, bound: Bound, other: Double?) -> Double {
        let r = range(for: metric)
        let fraction = bound == .lower ? 0.25 : 0.75
        let raw = r.lowerBound + (r.upperBound - r.lowerBound) * fraction
        let s = step(for: metric)
        let snapped = (raw / s).rounded() * s
        let allowed = sliderRange(for: metric, bound: bound, current: nil, other: other)
        return min(max(snapped, allowed.lowerBound), allowed.upperBound)
    }

    /// Wert auf die Schrittweite runden (Slider-Rauschen, z. B. 0,30000000000000004).
    static func snap(_ value: Double, metric: Metric) -> Double {
        let s = step(for: metric)
        return ((value / s).rounded() * s * 1000).rounded() / 1000
    }
}
