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
        case "circulation_changed":
            let on = d["on"]?.bool ?? false
            let mode: String
            switch d["mode"]?.string {
            case "on": mode = "Modus: An"
            case "off": mode = "Modus: Aus"
            case "auto": mode = "Modus: Zeitplan"
            default: mode = ""
            }
            var parts = [mode].filter { !$0.isEmpty }
            if let reason = reasonText(d["reason"]?.string) { parts.append(reason) }
            return .init(title: on ? "Tauchpumpe eingeschaltet" : "Tauchpumpe ausgeschaltet",
                         detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
                         symbol: "arrow.triangle.2.circlepath", tone: .normal)
        case "settings_changed":
            let rev = d["settings_rev"]?.int
            return .init(title: "Einstellungen geändert", detail: rev.map { "Revision \($0)" }, symbol: "gearshape.fill", tone: .normal)
        case "failsafe_entered":
            return .init(title: "Sicherheitsmodus aktiv", detail: "Das Gerät hat die Pumpen in einen sicheren Zustand gesetzt.",
                         symbol: "shield.lefthalf.filled.trianglebadge.exclamationmark", tone: .critical)
        case "failsafe_left":
            return .init(title: "Sicherheitsmodus beendet", detail: nil, symbol: "shield.fill", tone: .good)
        default:
            return .init(title: "Ereignis: \(event.type)", detail: nil, symbol: "questionmark.circle", tone: .normal)
        }
    }

    /// Ereignisse nach Kalendertag (lokale Zeitzone), neueste Tage zuerst; innerhalb eines Tages bleibt die Reihenfolge.
    static func groupedByDay(_ events: [DeviceEvent], calendar: Calendar = .current) -> [(day: Date, events: [DeviceEvent])] {
        var result: [(day: Date, events: [DeviceEvent])] = []
        for event in events.sorted(by: { $0.tUtc > $1.tUtc }) {
            let day = calendar.startOfDay(for: event.tUtc)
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

    private static func reasonText(_ reason: String?) -> String? {
        switch reason {
        case "manual": "manuell"
        case "schedule": "nach Zeitplan"
        case nil: nil
        default: reason
        }
    }

    private static func ml1(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "de_DE")))
    }
}
