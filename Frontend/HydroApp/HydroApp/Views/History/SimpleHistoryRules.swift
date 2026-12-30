import Foundation

// Regeln für den einfachen Verlauf (Standardmodus): zwei feste Diagramme, weitere je nach Sensor (Luft, Licht), guter Bereich aus den Grenzwerten,
// Zustand als Ampel mit einem kurzen Satz (`ValueRules`). Reine Logik ohne UI; Datenaufbereitung bleibt bei `HistoryModel`/`HistorySeries`/`HistoryBars`.

/// Zustand einer Verlaufskarte: Ampel, farbiges Wort und der Rest des Satzes („Angenehm“ + „ · das Wasser hat 21 °C“).
nonisolated struct HistoryStatus: Sendable, Equatable {
    var level: HomeLevel
    var word: String
    var rest = ""
    /// Keine frischen Werte: Das ganze Diagramm wird grau, damit Altes nie nach „gut“ aussieht.
    var isOld = false
    /// Eigenes Zeichen, wo es keine Ampel gibt (Licht ohne Grenzwerte).
    var symbol: String?

    static let loading = HistoryStatus(level: .unknown, word: "Lade …")
    static let empty = HistoryStatus(level: .unknown, word: "Noch leer", rest: " · es fehlen Messwerte")
    static let failed = HistoryStatus(level: .unknown, word: "Nicht geladen")
}

nonisolated enum SimpleHistoryRules {
    /// Gerät erreichbar, Verlauf nicht: Die Ursache nennt nur der Entwicklermodus (C63, Fund 14).
    static let failureText = "Dein Herbs schickt den Verlauf gerade nicht."

    /// Die zwei Kurven der einfachen Ansicht (alle anderen Messgrößen gibt es im Entwicklermodus).
    static let metrics: [Metric] = [.ecMsCm, .waterTempC]

    /// Dazu kommen je nach gemeldeten Sensoren (`sensor_status`): Lufttemperatur und Luftfeuchte (Klimasensor), Licht.
    /// Fehlt der Status oder ist der Sensor „nicht verbaut“, gibt es die Kurve nicht (gleiche Auswahl wie die Karten im Startbild, `HomeRules.opensHistory`).
    /// Der Säuregrad hat sein Diagramm nur im Entwicklermodus (Noah, 2026-12-23).
    static func metrics(sensors: MetricMap<SensorStatus>?) -> [Metric] {
        var result = metrics
        for metric in [Metric.airTempC, .airHumidityPct, .lux] where ClimateRules.isShown(sensors?[metric]) { result.append(metric) }
        return result
    }

    /// Nährstoffe als Balken (eine Menge), alles andere als Kurve.
    static func showsBars(_ metric: Metric) -> Bool { metric == .ecMsCm }

    /// Wählbare Zeiträume der einfachen Ansicht.
    static let ranges: [HistoryRange] = [.day, .week, .month]

    static func rangeTitle(_ range: HistoryRange) -> String {
        switch range {
        case .week: "7 Tage"
        case .month: "30 Tage"
        case .hour: "1 Stunde"
        case .day: "1 Tag"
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

    /// Ist der letzte Punkt zu alt für ein Urteil? `t` ist der Beginn des Buckets: Der vorletzte ist höchstens zwei Breiten alt, einer darf fehlen.
    static func isOutdated(_ last: SeriesPoint, resolution: Int, now: Date) -> Bool {
        now.timeIntervalSince(last.t) > Double(2 * resolution)
    }

    /// Zeitpunkt in Alltagssprache: „heute, 14:30 Uhr“, „gestern, …“, sonst mit Datum. Zeitzone des Geräts.
    static func timeText(_ date: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let style = Date.FormatStyle(locale: MetricFormat.locale, timeZone: timeZone)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day
        let day = switch days {
        case 0: "heute"
        case 1: "gestern"
        default: date.formatted(style.day().month(.wide))
        }
        return "\(day), \(date.formatted(style.hour().minute())) Uhr"
    }

    /// Ampel und ein kurzer Satz. Ohne frische Daten gibt es kein Urteil, auch kein gutes: nur, von wann der Wert ist (F7).
    static func status(for metric: Metric, last: SeriesPoint, threshold: Threshold?, sensor: SensorStatus?, resolution: Int, data: DataStatus, now: Date,
                       timeZone: TimeZone) -> HistoryStatus {
        guard data == .current, sensor != .stale, !isOutdated(last, resolution: resolution, now: now) else {
            return HistoryStatus(level: .unknown, word: "Alter Stand", rest: " · \(timeText(last.t, now: now, timeZone: timeZone))", isOld: true)
        }
        // Der letzte Punkt kann noch jung sein, obwohl der Sensor schon ausgefallen ist: kein Urteil, wie auf Start (C63).
        if sensor == .error || sensor == .missing {
            return HistoryStatus(level: .unknown, word: "Keine Messung", rest: " · prüfe den Sensor", isOld: true)
        }
        let verdict = ValueRules.verdict(last.avg, for: metric, threshold: threshold, outOfRange: sensor == .outOfRange)
        let rest = explanation(for: metric, value: last.avg, isGood: verdict.side == .inside)
        guard verdict.level == .unknown else {
            return HistoryStatus(level: verdict.level, word: capitalized(ValueRules.word(for: metric, verdict)), rest: rest)
        }
        // Ohne Grenzen: beim Licht nur beschreiben, sonst sagen, dass es kein Urteil gibt.
        guard metric == .lux else { return HistoryStatus(level: .unknown, word: "Gemessen", rest: rest) }
        return HistoryStatus(level: .unknown, word: capitalized(ValueRules.reading(last.avg, for: metric, threshold: threshold)), rest: rest,
                             symbol: last.avg < HomeRules.darkBelowLux ? "moon.fill" : "sun.max.fill")
    }

    /// Was die Karte zeigt, in Worten für jeden. Schließt an das Ampelwort an: „Gut · so viel Dünger ist im Wasser“, „Zu viel Dünger im Wasser“.
    private static func explanation(for metric: Metric, value: Double, isGood: Bool) -> String {
        switch metric {
        case .ecMsCm: isGood ? " · so viel Dünger ist im Wasser" : " im Wasser"
        case .waterTempC: ValueRules.number(value, for: metric).map { " · das Wasser hat \($0)" } ?? ""
        case .airTempC: ValueRules.number(value, for: metric).map { " · die Luft hat \($0)" } ?? ""
        case .airHumidityPct: isGood ? " · so feucht ist die Luft" : " für die Kräuter"
        case .lux: isGood ? " · so viel Licht ist da" : " für die Kräuter"
        default: ""
        }
    }

    private static func capitalized(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst() }

    /// Y-Bereich so, dass Kurve und Band vollständig sichtbar sind (mit etwas Luft); `nil` ohne Daten.
    static func yDomain(dataMin: Double?, dataMax: Double?, comfort: (lo: Double?, hi: Double?)?) -> ClosedRange<Double>? {
        var lows = [Double](), highs = [Double]()
        if let dataMin { lows.append(dataMin) }
        if let dataMax { highs.append(dataMax) }
        if let lo = comfort?.lo { lows.append(lo) }
        if let hi = comfort?.hi { highs.append(hi) }
        guard let lo = lows.min(), let hi = highs.max() else { return nil }
        let pad = Swift.max((hi - lo) * 0.12, 0.1)
        return (lo - pad)...(hi + pad)
    }
}
