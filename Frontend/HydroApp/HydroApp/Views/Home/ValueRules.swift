import Foundation

// Zwei Regeln für den Standardmodus, einmal für alle Bildschirme (C58, Entscheidungen Noah 2026-12-23):
// die Ampel (gut, gelb, rot, kein Urteil) und „Wort statt Zahl mit Einheit“. Reine Anzeige: Sie schaltet, sperrt und meldet nichts.
// Der Entwicklermodus zeigt weiter Zahlen mit Einheit (`MetricFormat.withUnit`).

nonisolated enum ValueRules {
    enum Side: Sendable, Equatable { case inside, low, high }

    /// Lage eines Werts zum guten Bereich. `level`: `good` grün, `notice` gelb, `action` rot, `unknown` grau (kein Urteil).
    struct Verdict: Sendable, Equatable {
        var level: HomeLevel
        var side: Side = .inside
    }

    // MARK: Ampel

    /// Gelb = außerhalb der Grenzen. Rot = um mehr als die halbe Breite des guten Bereichs außerhalb oder über dem Messbereich.
    /// - Mit nur einer Grenze gibt es keine Breite, also höchstens Gelb. Ohne Grenze kein Urteil.
    /// - Licht wird nie rot: Nachts ist es immer dunkel.
    /// - Der EC-Wert bleibt an der Messgrenze stehen (API.md Abschnitt 1). Im Verlauf fehlt der Sensorstatus, dort zählt deshalb der Wert selbst.
    static func verdict(_ value: Double, for metric: Metric, threshold: Threshold?, outOfRange: Bool = false) -> Verdict {
        guard value.isFinite else { return Verdict(level: .unknown) }
        let canBeRed = metric != .lux
        if canBeRed, outOfRange || (metric == .ecMsCm && value >= AutoDosingPlan.ecCeilingMsCm) { return Verdict(level: .action, side: .high) }
        let lo = threshold?.min, hi = threshold?.max
        guard lo != nil || hi != nil else { return Verdict(level: .unknown) }
        var margin = Double.infinity
        if canBeRed, let lo, let hi, hi > lo { margin = (hi - lo) / 2 }
        if let lo, value < lo { return Verdict(level: value < lo - margin ? .action : .notice, side: .low) }
        if let hi, value > hi { return Verdict(level: value > hi + margin ? .action : .notice, side: .high) }
        return Verdict(level: .good)
    }

    /// Das Wort zur Ampel: „gut“, „zu viel Dünger“, „viel zu viel Dünger“.
    static func word(for metric: Metric, _ verdict: Verdict) -> String {
        let low = verdict.side == .low, high = verdict.side == .high
        let word: String = switch metric {
        case .airTempC, .airHumidityPct: low || high ? HomeRules.airWording(metric, low: low).word : "angenehm"
        default: HomeRules.wording(metric, low: low, high: high).word
        }
        return verdict.level == .action ? stronger(word) : word
    }

    /// „zu warm“ wird bei Rot zu „viel zu warm“.
    static func stronger(_ word: String) -> String { word.hasPrefix("zu ") ? "viel \(word)" : word }

    // MARK: Wort statt Einheit

    /// Nur Temperaturen stehen als Zahl da: „21 °C“ versteht jeder. mS/cm, lx, % und pH weichen einem Wort.
    static func showsNumber(_ metric: Metric) -> Bool { metric == .waterTempC || metric == .airTempC }

    /// „21 °C“ oder `nil`, wenn für diese Messgröße ein Wort steht.
    static func number(_ value: Double, for metric: Metric) -> String? {
        showsNumber(metric) ? "\(MetricFormat.number(value, decimals: 0)) °C" : nil
    }

    /// Ein Messwert für sich allein (Blase am Finger, VoiceOver): die Temperatur als Zahl, alles andere als Wort.
    static func reading(_ value: Double, for metric: Metric, threshold: Threshold?) -> String {
        if let number = number(value, for: metric) { return number }
        let verdict = verdict(value, for: metric, threshold: threshold)
        guard verdict.level == .unknown else { return word(for: metric, verdict) }
        return metric == .lux ? (value < HomeRules.darkBelowLux ? "dunkel" : "hell") : "gemessen"
    }
}
