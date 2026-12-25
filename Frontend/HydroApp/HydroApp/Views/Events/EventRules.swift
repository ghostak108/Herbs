import Foundation

// Darstellung der Ereignisse (API.md Abschnitt 7): reine Logik ohne UI, damit sie ohne Simulator prüfbar bleibt.
// Unbekannte Typen und fehlende Felder führen nie zum Absturz, sondern zu einer neutralen Zeile.

/// Wie auffällig eine Ereigniszeile ist.
nonisolated enum EventTone: Sendable, Equatable {
    case normal, info, warning, critical, good
}

nonisolated struct EventPresentation: Sendable, Equatable {
    var title: String
    var detail: String?
    var symbol: String
    var tone: EventTone
}

nonisolated enum EventRules {
    static func presentation(for event: DeviceEvent) -> EventPresentation {
        let d = event.data
        switch event.type {
        case "alarm_raised":
            let code = d["code"]?.string ?? "unbekannt"
            let tone: EventTone = d["severity"]?.string == "critical" ? .critical : .warning
            var detail: String?
            if let metric = AlarmText.metric(of: code), let value = d["value"]?.double {
                detail = "Wert \(MetricFormat.withUnit(value, for: metric))"
                if let limit = d["limit"]?.double { detail! += ", Grenze \(MetricFormat.withUnit(limit, for: metric))" }
            }
            return .init(title: "Alarm: \(AlarmText.title(for: code))", detail: detail,
                         symbol: tone == .critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill", tone: tone)
        case "alarm_cleared":
            let code = d["code"]?.string ?? "unbekannt"
            return .init(title: "Alarm beendet: \(AlarmText.title(for: code))", detail: nil, symbol: "checkmark.circle.fill", tone: .good)
        case "dosing_started":
            var detail = sourceText(d["source"]?.string)
            if let ml = d["volume_ml"]?.double, ml > 0 { detail = "\(ml1(ml)) ml geplant · \(detail)" }
            return .init(title: "Dosierung gestartet", detail: detail, symbol: "drop.fill", tone: .info)
        case "dosing_finished":
            let aborted = d["aborted"]?.bool ?? false
            let ml = d["dosed_ml"]?.double ?? 0
            let detail = "\(ml1(ml)) ml · \(sourceText(d["source"]?.string))"
            return .init(title: aborted ? "Dosierung abgebrochen" : "Dosierung beendet", detail: detail,
                         symbol: aborted ? "xmark.circle.fill" : "drop.fill", tone: aborted ? .warning : .normal)
        case "auto_dose_started":
            return .init(title: "Automatische Dosierung gestartet", detail: doseDetail(d, volume: "volume_ml"), symbol: "drop.fill", tone: .info)
        case "auto_dose_finished":
            let aborted = d["aborted"]?.bool ?? false
            let parts = [doseDetail(d, volume: "dosed_ml"), aborted ? stopText(d["reason"]?.string) : nil].compactMap { $0 }
            return .init(title: aborted ? "Automatische Dosierung abgebrochen" : "Automatische Dosierung beendet",
                         detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
                         symbol: aborted ? "xmark.circle.fill" : "drop.fill", tone: aborted ? .warning : .normal)
        case "auto_dosing_blocked":
            return .init(title: "Automatische Düngung gesperrt", detail: stopText(d["reason"]?.string),
                         symbol: "pause.circle.fill", tone: .warning)
        case "circulation_changed":
            let on = d["on"]?.bool ?? false
            let mode: String
            switch d["mode"]?.string {
            case "on": mode = "Modus: An"
            case "off": mode = "Modus: pausiert"
            case "auto": mode = "Modus: Zeitplan"
            default: mode = ""
            }
            var parts = [mode].filter { !$0.isEmpty }
            if let reason = reasonText(d["reason"]?.string) { parts.append(reason) }
            return .init(title: on ? "Tauchpumpe eingeschaltet" : "Tauchpumpe ausgeschaltet",
                         detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
                         symbol: "arrow.triangle.2.circlepath", tone: .normal)
        case "settings_changed":
            return .init(title: "Einstellungen geändert", detail: nil, symbol: "gearshape.fill", tone: .normal)
        case "failsafe_entered":
            return .init(title: "Notprogramm läuft", detail: "Das Gerät hat die Pumpen in einen sicheren Zustand gesetzt.",
                         symbol: "shield.lefthalf.filled.trianglebadge.exclamationmark", tone: .critical)
        case "failsafe_left":
            return .init(title: "Notprogramm beendet", detail: nil, symbol: "shield.fill", tone: .good)
        default:
            return .init(title: "Ereignis: \(event.type)", detail: nil, symbol: "questionmark.circle", tone: .normal)
        }
    }

    /// Überschrift und Zeitangabe für Ereignisse vor dem ersten Zeitabgleich des Geräts.
    static let noTimeTitle = "Uhrzeit unbekannt"

    /// Uhrzeit eines Ereignisses; ohne gültige Gerätezeit nie „01:00 Uhr“ von 1970.
    static func timeText(_ date: Date, seconds: Bool = false) -> String {
        guard date.isDeviceTimeSet else { return noTimeTitle }
        return date.formatted(Date.FormatStyle(date: .omitted, time: seconds ? .standard : .shortened).locale(Locale(identifier: "de_DE")))
    }

    /// Ereignisse nach Kalendertag (lokale Zeitzone), neueste Tage zuerst; innerhalb eines Tages bleibt die Reihenfolge.
    /// Alles ohne gültige Uhrzeit steht zusammen in einer Gruppe am Ende.
    static func groupedByDay(_ events: [DeviceEvent], calendar: Calendar = .current) -> [(day: Date, events: [DeviceEvent])] {
        var result: [(day: Date, events: [DeviceEvent])] = []
        for event in events.sorted(by: { $0.tUtc > $1.tUtc }) {
            let day = event.tUtc.isDeviceTimeSet ? calendar.startOfDay(for: event.tUtc) : .distantPast
            if let last = result.last, last.day == day { result[result.count - 1].events.append(event) }
            else { result.append((day, [event])) }
        }
        return result
    }

    private static func sourceText(_ source: String?) -> String {
        switch source {
        case "app": "von der App"
        case "schedule": "nach Zeitplan"
        case "calibration": "Kalibrierung"
        default: "unbekannte Quelle"
        }
    }

    /// Menge und EC einer automatischen Dosis, soweit das Gerät sie mitschickt.
    private static func doseDetail(_ d: [String: JSONValue], volume key: String) -> String? {
        let parts = [d[key]?.double.map { "\(ml1($0)) ml" },
                     d["ec_mS_cm"]?.double.map { "EC \(MetricFormat.withUnit($0, for: .ecMsCm))" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Grund für Abbruch oder Sperre (API.md Abschnitte 4 und 7). Unbekanntes erscheint roh, das hilft bei der Fehlersuche.
    private static func stopText(_ reason: String?) -> String? {
        switch reason {
        case nil: nil
        case "user": "von Hand gestoppt"
        case "tank_empty": "Tank leer"
        case "sensor_error": "Sensorfehler"
        case "stale_value": "Messwert veraltet"
        case "out_of_range": "Messwert unplausibel"
        case "ph_out_of_range": "pH außerhalb des Bereichs"
        case "alarm_active": "Alarm aktiv"
        case "circulation_off", "pump_off": "Tauchpumpe aus"
        case "time_not_set": "Gerätezeit nicht gesetzt"
        case "wifi_lost": "WLAN getrennt"
        case "rate_limit": "Stundenlimit erreicht"
        case "daily_limit": "Tageslimit erreicht"
        case "not_calibrated": "nicht kalibriert"
        case "busy": "Gerät beschäftigt"
        case "volume_out_of_range": "Menge außerhalb des Bereichs"
        case "restart": "Neustart"
        case let other?: other
        }
    }

    private static func reasonText(_ reason: String?) -> String? {
        switch reason {
        case "manual": "manuell"
        case "schedule": "nach Zeitplan"
        case "failsafe": "Notprogramm"
        case "dry_run_protection": "Trockenlaufschutz"
        case "dosing": "zum Düngen"
        case nil: nil
        default: reason
        }
    }

    private static func ml1(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE")))
    }
}
