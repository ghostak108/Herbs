import Foundation

// Bewertung der Dashboard-Kacheln: reine Logik ohne UI, damit sie ohne Simulator prüfbar bleibt.
// Eingaben: Messwert, `sensor_status`, Schwellwert aus `settings.thresholds` und aktive `state.alarms`.

/// Warnstufe einer Kachel. `unavailable` = kein verwertbarer Wert (Sensor fehlt, defekt, nicht verbaut).
nonisolated enum TileLevel: Int, Sendable, Comparable {
    case normal, warning, critical, unavailable

    static func < (a: TileLevel, b: TileLevel) -> Bool { a.rawValue < b.rawValue }
}

nonisolated struct TileAssessment: Sendable, Equatable {
    var level: TileLevel
    /// Kurzer Hinweistext unter dem Wert (z. B. „unter Grenzwert 20 %“); `nil` bei normalem Wert.
    var detail: String?
    /// Wert darf angezeigt werden (auch bei `stale`, dort mit Warnung).
    var showsValue: Bool
    /// `false`: nur der letzte bekannte Stand (`DataStatus` nicht `current`).
    var isCurrent = true

    func asOf(_ data: DataStatus) -> TileAssessment {
        var copy = self
        copy.isCurrent = data == .current
        return copy
    }

    /// Darf die Kachel „gut“ zeigen (grüner Haken)? Alte Werte nie.
    var looksGood: Bool { level == .normal && isCurrent }
    /// Text neben dem Symbol.
    var note: String {
        let text = detail ?? "in Ordnung"
        return isCurrent || level == .unavailable ? text : "zuletzt \(text)"
    }
    /// Für VoiceOver: Dringlichkeit und Grund („Warnung, unter Grenzwert 20 %“).
    var spokenState: String {
        let word = switch level {
        case .normal: "in Ordnung"
        case .warning: "Warnung"
        case .critical: "kritisch"
        case .unavailable: "nicht verfügbar"
        }
        // Ohne Wert steht der Grund schon an dessen Stelle.
        let reason = level == .unavailable ? nil : detail
        return (isCurrent ? "" : "zuletzt ") + word + (reason.map { ", \($0)" } ?? "")
    }
}

/// Deutsche Zahlenformate je Messgröße.
nonisolated enum MetricFormat {
    static let locale = Locale(identifier: "de_DE")

    static func decimals(_ metric: Metric) -> Int {
        switch metric {
        case .airTempC, .waterTempC: 1
        case .airHumidityPct, .lux, .levelPct, .waterLevelPct: 0
        case .airPressureHpa: 1
        case .ecMsCm, .ph: 2
        }
    }

    static func number(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
    }

    static func number(_ value: Double, for metric: Metric) -> String {
        number(value, decimals: decimals(metric))
    }

    /// Wert mit Einheit, z. B. „1,62 mS/cm“.
    static func withUnit(_ value: Double, for metric: Metric) -> String {
        let text = number(value, for: metric)
        return metric.unit.isEmpty ? text : "\(text) \(metric.unit)"
    }
}

nonisolated enum TileAssessor {
    static func assess(metric: Metric,
                       value: Double?,
                       status: SensorStatus?,
                       threshold: Threshold?,
                       alarms: [Alarm]) -> TileAssessment {
        // 1. Sensorzustand: ohne verwertbaren Wert keine Schwellwertprüfung.
        switch status {
        case .notInstalled:
            return TileAssessment(level: .unavailable, detail: "nicht verbaut", showsValue: false)
        case .error:
            return TileAssessment(level: .unavailable, detail: "Sensorfehler", showsValue: false)
        case .missing:
            return TileAssessment(level: .unavailable, detail: "Sensor nicht gefunden", showsValue: false)
        default:
            break
        }
        guard let value else {
            return TileAssessment(level: .unavailable, detail: "kein Messwert", showsValue: false)
        }

        var level = TileLevel.normal
        var detail: String?
        func raise(_ newLevel: TileLevel, _ text: String) {
            if newLevel > level || detail == nil { detail = text }
            level = max(level, newLevel)
        }

        // 2. Veralteter Wert: wird angezeigt, aber als Warnung.
        if status == .stale { raise(.warning, "Wert veraltet") }

        // 3. Grenzwerte aus den Einstellungen. `nil` = keine Grenze.
        if let min = threshold?.min, value < min {
            raise(.warning, "unter Grenzwert \(MetricFormat.withUnit(min, for: metric))")
        }
        if let max = threshold?.max, value > max {
            raise(.warning, "über Grenzwert \(MetricFormat.withUnit(max, for: metric))")
        }

        // 4. Aktive Alarme des Geräts (können strenger sein, z. B. `level_empty` = critical).
        for alarm in alarms where AlarmText.metric(of: alarm.code) == metric {
            raise(alarm.severity == .critical ? .critical : .warning, AlarmText.title(for: alarm.code))
        }

        return TileAssessment(level: level, detail: detail, showsValue: true)
    }

    /// Füllstand als Schalter („OK/Niedrig“): niedrig = unter der unteren Grenze, ohne Grenze unter 50 %.
    static func levelIsLow(value: Double, threshold: Threshold?) -> Bool {
        value < (threshold?.min ?? 50)
    }
}

/// Deutsche Texte zu Alarmcodes (API.md Abschnitt 4). Unbekannte Codes werden generisch angezeigt.
nonisolated enum AlarmText {
    /// Zu welcher Messgröße gehört der Alarm? `nil` bei allgemeinen Alarmen.
    static func metric(of code: String) -> Metric? {
        if code == "level_empty" { return .levelPct }
        if code.hasPrefix("sensor_error:") {
            return Metric(rawValue: String(code.dropFirst("sensor_error:".count)))
        }
        for metric in Metric.allCases where code == "\(metric.rawValue)_low" || code == "\(metric.rawValue)_high" {
            return metric
        }
        return nil
    }

    static func title(for code: String) -> String {
        if code == "level_empty" { return "Tank leer" }
        if code.hasPrefix("sensor_error:") {
            let name = metric(of: code)?.title ?? String(code.dropFirst("sensor_error:".count))
            return "Sensorfehler: \(name)"
        }
        if let metric = metric(of: code) {
            return code.hasSuffix("_low") ? "\(metric.title) zu niedrig" : "\(metric.title) zu hoch"
        }
        switch code {
        case "dosing_limit_reached": return "Dosierlimit erreicht"
        case "sd_error": return "SD-Karte fehlerhaft"
        case "time_not_set": return "Uhrzeit nicht gesetzt"
        case "failsafe_active": return "Notprogramm läuft"
        default: return "Warnung des Geräts (\(code))"
        }
    }
}
