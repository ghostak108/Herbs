import Foundation

// Regeln für den einfachen Verlauf (Standardmodus): zwei feste Kurven, weitere je nach Sensor (pH, Luft, Licht), grüner Wohlfühlbereich aus den Grenzwerten,
// ein Satz zur letzten Messung. Reine Logik ohne UI; Datenaufbereitung bleibt bei `HistoryModel`/`HistorySeries`.

nonisolated enum SimpleHistoryRules {
    /// Die zwei Kurven der einfachen Ansicht (alle anderen Messgrößen gibt es im Entwicklermodus).
    static let metrics: [Metric] = [.ecMsCm, .waterTempC]

    /// Dazu kommen je nach gemeldeten Sensoren (`sensor_status`): pH (nur mit Sensor), Lufttemperatur und Luftfeuchte (Klimasensor), Licht.
    /// Fehlt der Status oder ist der Sensor „nicht verbaut“, gibt es die Kurve nicht (gleiche Auswahl wie die Karten im Startbild, `HomeRules.opensHistory`).
    static func metrics(sensors: MetricMap<SensorStatus>?) -> [Metric] {
        var result = metrics
        if PhRules.isInstalled(sensors?[.ph]) { result.append(.ph) }
        for metric in [Metric.airTempC, .airHumidityPct, .lux] where ClimateRules.isShown(sensors?[metric]) { result.append(metric) }
        return result
    }

    /// Bereich für das grüne Band: beim pH gilt `ph_guard` (wie bei der Düngesperre), sonst der Grenzwert der Einstellungen.
    static func threshold(for metric: Metric, thresholds: MetricMap<Threshold>?, phGuard: PhGuard?) -> Threshold? {
        let base = thresholds?[metric]
        guard metric == .ph, let band = PhRules.band(phGuard: phGuard, threshold: base) else { return base }
        return Threshold(min: band.lo, max: band.hi)
    }

    /// Wählbare Zeiträume der einfachen Ansicht.
    static let ranges: [HistoryRange] = [.week, .month]

    static func rangeTitle(_ range: HistoryRange) -> String {
        switch range {
        case .week: "7 Tage"
        case .month: "30 Tage"
        case .hour: "1 Stunde"
        case .day: "24 Stunden"
        }
    }

    /// Überschrift der Kurve (wie im Startbild).
    static func title(for metric: Metric) -> String { HomeRules.title(for: metric) }

    /// Wohlfühlbereich = Grenzwerte aus den Einstellungen. Nur eine Grenze ist möglich (offen auf der anderen Seite);
    /// ohne Grenzwerte `nil` (dann gibt es kein grünes Band).
    static func comfortRange(_ threshold: Threshold?) -> (lo: Double?, hi: Double?)? {
        guard let threshold, threshold.min != nil || threshold.max != nil else { return nil }
        return (threshold.min, threshold.max)
    }

    enum Verdict: Sendable, Equatable { case inRange, below, above, noRange }

    /// Liegt der letzte Wert im Wohlfühlbereich? Die Bewertung ist reine Lage zum Band, kein Alarm.
    static func verdict(value: Double, threshold: Threshold?) -> Verdict {
        guard comfortRange(threshold) != nil else { return .noRange }
        if let lo = threshold?.min, value < lo { return .below }
        if let hi = threshold?.max, value > hi { return .above }
        return .inRange
    }

    /// Ein Satz zur letzten Messung, in Alltagssprache.
    static func sentence(for metric: Metric, verdict: Verdict) -> String {
        switch (metric, verdict) {
        case (_, .noRange): "Zuletzt gemessen."
        case (_, .inRange): "Zuletzt im grünen Bereich."
        case (.ecMsCm, .below): "Zuletzt zu wenig Dünger im Wasser."
        case (.ecMsCm, .above): "Zuletzt zu viel Dünger im Wasser."
        case (.waterTempC, .below): "Zuletzt zu kalt."
        case (.waterTempC, .above): "Zuletzt zu warm."
        case (.airTempC, .below): "Zuletzt zu kalt."
        case (.airTempC, .above): "Zuletzt zu warm."
        case (.airHumidityPct, .below): "Zuletzt zu trocken."
        case (.airHumidityPct, .above): "Zuletzt zu feucht."
        case (.lux, .below): "Zuletzt zu dunkel."
        case (.lux, .above): "Zuletzt sehr hell."
        case (.ph, .below): "Zuletzt zu sauer."
        case (.ph, .above): "Zuletzt zu basisch."
        case (_, .below): "Zuletzt unter dem grünen Bereich."
        case (_, .above): "Zuletzt über dem grünen Bereich."
        }
    }

    /// Wert in Alltagsschreibweise (Temperatur ohne Nachkommastelle), für Blase und „Letzter Wert“.
    static func plainValue(_ value: Double, for metric: Metric) -> String {
        switch metric {
        case .waterTempC, .airTempC: "\(MetricFormat.number(value, decimals: 0)) °C"
        default: MetricFormat.withUnit(value, for: metric)
        }
    }

    /// Erklärung der gestrichelten Grenzlinien („oben zu viel, unten zu wenig“); `nil` ohne Grenzen.
    static func legend(for metric: Metric, comfort: (lo: Double?, hi: Double?)?) -> String? {
        let words: (low: String, high: String) = switch metric {
        case .waterTempC, .airTempC: ("zu kalt", "zu warm")
        case .ph: ("zu sauer", "zu basisch")
        case .airHumidityPct: ("zu trocken", "zu feucht")
        case .lux: ("zu dunkel", "zu hell")
        default: ("zu wenig", "zu viel")
        }
        switch (comfort?.lo != nil, comfort?.hi != nil) {
        case (true, true): return "Grenzen: oben \(words.high), unten \(words.low)"
        case (false, true): return "Grenze: darüber ist es \(words.high)"
        case (true, false): return "Grenze: darunter ist es \(words.low)"
        case (false, false): return nil
        }
    }

    /// Y-Bereich so, dass Kurve und Band vollständig sichtbar sind (mit etwas Luft); `nil` ohne Daten.
    static func yDomain(dataMin: Double?, dataMax: Double?, comfort: (lo: Double?, hi: Double?)?) -> ClosedRange<Double>? {
        var lows = [Double](), highs = [Double]()
        if let dataMin { lows.append(dataMin) }
        if let dataMax { highs.append(dataMax) }
        if let lo = comfort?.lo { lows.append(lo) }
        if let hi = comfort?.hi { highs.append(hi) }
        guard let lo = lows.min(), let hi = highs.max() else { return nil }
        let pad = Swift.max((hi - lo) * 0.1, 0.1)
        return (lo - pad)...(hi + pad)
    }
}
