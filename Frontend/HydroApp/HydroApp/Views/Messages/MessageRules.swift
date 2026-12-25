import Foundation

// „Meldungen“ für den Standardmodus: dieselben Ereignisse wie die Entwickleransicht (`EventRules`), aber in
// Alltagssprache, ohne Rohcodes, Revisionsnummern und Grenzwert-Zahlen. Reine Logik ohne UI.
// Die Wörter und Handlungshinweise kommen aus `HomeRules`, damit Startbild und Meldungen dasselbe sagen.

nonisolated struct MessagePresentation: Sendable, Equatable {
    var title: String
    var detail: String?
    var symbol: String
    /// Dringlichkeit; `unknown` = nur zur Information (neutral).
    var level: HomeLevel
}

nonisolated enum MessageRules {
    static func presentation(for event: DeviceEvent) -> MessagePresentation {
        let d = event.data
        switch event.type {
        case "alarm_raised":
            return raised(code: d["code"]?.string ?? "", critical: d["severity"]?.string == "critical", value: d["value"]?.double,
                          limit: d["limit"]?.double)
        case "alarm_cleared":
            let code = d["code"]?.string ?? ""
            if code == "level_empty" || code == "level_pct_low" {
                return .init(title: "Wasser: wieder genug", detail: nil, symbol: "checkmark.circle.fill", level: .good)
            }
            if let metric = AlarmText.metric(of: code) {
                return .init(title: "\(HomeRules.title(for: metric)): wieder in Ordnung", detail: nil,
                             symbol: "checkmark.circle.fill", level: .good)
            }
            return .init(title: "Eine Warnung ist vorbei", detail: nil, symbol: "checkmark.circle.fill", level: .good)
        case "dosing_started":
            return .init(title: "Dünger wird gegeben", detail: sourceText(d["source"]?.string), symbol: "drop.fill", level: .unknown)
        case "dosing_finished":
            return finished(d, source: sourceText(d["source"]?.string))
        case "auto_dose_started":
            return .init(title: "Dünger wird gegeben", detail: automaticText, symbol: "drop.fill", level: .unknown)
        case "auto_dose_finished":
            return finished(d, source: automaticText)
        case "auto_dosing_blocked":
            // Dieselben Worte wie in Start und Pflege. Nur ein Hinweis: Was dringend ist (Tank leer), meldet sein eigener Alarm.
            let text = AutoDosingRules.blocked(d["reason"]?.string.flatMap(AutoDosingBlockReason.init(rawValue:)))
            return .init(title: text.title, detail: text.detail, symbol: text.symbol, level: .notice)
        case "circulation_changed":
            let on = d["on"]?.bool ?? false
            let detail: String? = switch d["reason"]?.string {
            case "manual": "Von dir geschaltet."
            case "schedule": "Nach Zeitplan."
            case "failsafe": "Im Notprogramm."
            default: nil
            }
            return .init(title: on ? "Das Wasser läuft" : "Die Pumpe ist aus", detail: detail,
                         symbol: "arrow.triangle.2.circlepath", level: .unknown)
        case "settings_changed":
            return .init(title: "Einstellungen geändert", detail: nil, symbol: "gearshape.fill", level: .unknown)
        case "failsafe_entered":
            return .init(title: "Das Gerät läuft im Notprogramm",
                         detail: CareRules.failsafeDetail,
                         symbol: "shield.lefthalf.filled.trianglebadge.exclamationmark", level: .action)
        case "failsafe_left":
            return .init(title: "Notprogramm beendet", detail: nil, symbol: "shield.fill", level: .good)
        default:
            // Unbekannter Typ (neuere Firmware): nicht raten, nur neutral weiterreichen.
            return .init(title: "Meldung vom Gerät", detail: nil, symbol: "info.circle", level: .unknown)
        }
    }

    /// Überschrift eines Tages: „Heute“, „Gestern“, sonst das ausgeschriebene Datum (deutsch).
    static func dayTitle(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard day.isDeviceTimeSet else { return EventRules.noTimeTitle }
        let today = calendar.startOfDay(for: now)
        let target = calendar.startOfDay(for: day)
        let diff = calendar.dateComponents([.day], from: target, to: today).day ?? 0
        if diff == 0 { return "Heute" }
        if diff == 1 { return "Gestern" }
        return day.formatted(Date.FormatStyle(date: .complete, time: .omitted).locale(Locale(identifier: "de_DE")))
    }

    /// Derselbe Tag mitten im Satz: „heute“, „gestern“; Wochentage bleiben groß.
    static func dayInSentence(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let title = dayTitle(day, now: now, calendar: calendar)
        return ["Heute", "Gestern"].contains(title) ? title.lowercased() : title
    }

    // MARK: Alarme

    /// Überschrift einer Warnung in Alltagssprache, auch für Mitteilungen.
    static func alarmTitle(_ code: String, critical: Bool) -> String { raised(code: code, critical: critical, value: nil, limit: nil).title }

    private static func raised(code: String, critical: Bool, value: Double?, limit: Double?) -> MessagePresentation {
        let level: HomeLevel = critical ? .action : .notice
        let symbol = critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill"

        if code == "level_empty" {
            return .init(title: "Der Tank ist leer", detail: "Fülle jetzt Wasser nach.", symbol: symbol, level: .action)
        }
        if let metric = AlarmText.metric(of: code), !code.hasPrefix("sensor_error:") {
            switch metric {
            case .levelPct:
                return .init(title: "Zu wenig Wasser", detail: "Fülle Wasser nach.", symbol: symbol, level: level)
            case .ecMsCm, .waterTempC, .lux, .ph:
                let low = code.hasSuffix("_low")
                let (word, hint) = HomeRules.wording(metric, low: low, high: !low)
                return .init(title: "\(HomeRules.title(for: metric)): \(word)", detail: hint, symbol: symbol, level: level)
            default:
                break // Luftwerte: allgemeine Formulierung unten
            }
        }
        // Alle übrigen Alarme (Luft, Sensorfehler, SD, Uhr, Sicherheitsmodus, unbekannt) wie im Startbild.
        let alarm = Alarm(code: code, severity: critical ? .critical : .warning, sinceUtc: Date(timeIntervalSince1970: 0),
                          value: value, limit: limit)
        let item = HomeRules.generalItem(for: alarm)
        return .init(title: item.headline, detail: item.hint, symbol: symbol, level: item.level)
    }

    // MARK: Düngen

    private static let automaticText = "Automatisch."

    private static func finished(_ d: [String: JSONValue], source: String?) -> MessagePresentation {
        guard d["aborted"]?.bool ?? false else {
            return .init(title: "Dünger gegeben", detail: source, symbol: "drop.fill", level: .good)
        }
        return .init(title: "Düngergabe abgebrochen", detail: abortText(d["reason"]?.string) ?? source,
                     symbol: "xmark.circle.fill", level: .notice)
    }

    /// Warum eine Gabe abbrach (API.md Abschnitt 7). `nil` ohne Angabe (ältere Firmware), Unbekanntes bleibt allgemein.
    private static func abortText(_ reason: String?) -> String? {
        switch reason {
        case nil: nil
        case "user": "Von Hand gestoppt."
        case "tank_empty": "Zu wenig Wasser im Tank. Fülle Wasser nach."
        case "sensor_error": "Der Wasserstand ist unklar. Prüfe Sensor und Kabel."
        case "circulation_off": "Die Tauchpumpe stand. Dünger wird nur gegeben, wenn das Wasser läuft."
        case "time_not_set": "Dem Gerät fehlt die Uhrzeit."
        case "wifi_lost": "Das WLAN war weg. Zur Sicherheit wurde gestoppt."
        case "rate_limit": "Es wurde schon genug gedüngt. Das ist ein Schutz."
        case "daily_limit": "Die Tagesmenge ist erreicht."
        case "not_calibrated": "Die Düngerpumpe ist noch nicht eingemessen."
        case "busy": "Das Gerät war gerade beschäftigt."
        case "volume_out_of_range": "Die Menge lag außerhalb des erlaubten Bereichs."
        case "restart": "Das Gerät wurde neu gestartet."
        default: "Das Gerät hat die Gabe beendet."
        }
    }

    private static func sourceText(_ source: String?) -> String? {
        switch source {
        case "app": "Du hast es gestartet."
        case "schedule": "Nach Zeitplan."
        case "calibration": "Beim Einmessen der Düngerpumpe."
        default: nil
        }
    }
}
