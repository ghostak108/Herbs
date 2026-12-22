import Foundation

// Klartext-Regeln für den einfachen „Pflege“-Tab: reine Logik ohne UI (nur Foundation + Modelle), damit sie
// ohne Simulator prüfbar bleibt. Wie bei `ControlRules` sind das **Eingabehilfen**: die verbindlichen
// Prüfungen (Menge, Stundenlimit, Abstand, Trockenlauf) macht das Gerät.

/// Vorlage für den Zeitplan der Tauchpumpe: ein Tagesfenster, optional mit Intervall (`cycle`, API v1.1).
/// **Die Zyklenwerte sind Startversuche** aus Herstellerangaben und Forenerfahrung (`APP-AUSBAU.md` Phase 12), nicht
/// gemessen; endgültige Werte erst nach dem Wassertest mit der echten Pumpe.
nonisolated enum ScheduleTemplate: String, CaseIterable, Identifiable, Sendable {
    case normal, gentle, hot, seedlings, always, night

    var id: Self { self }

    /// Vorlagen mit Pausen zuerst, dann die ohne.
    static let withBreaks: [ScheduleTemplate] = [.normal, .gentle, .hot, .seedlings]
    static let withoutBreaks: [ScheduleTemplate] = [.always, .night]

    /// Die Vorlage, die die App zuerst nennt („Empfohlen“). Startwert, nicht gemessen.
    static let recommended: ScheduleTemplate = .normal

    var title: String {
        switch self {
        case .normal: "Normal"
        case .gentle: "Sparsam"
        case .hot: "Heiße Tage"
        case .seedlings: "Jungpflanzen"
        case .always: "Rund um die Uhr"
        case .night: "Nur nachts"
        }
    }

    /// Name in der Rhythmus-Zeile und im Auswahl-Blatt: die empfohlene Vorlage trägt den Zusatz (Entscheidung 26).
    var listTitle: String { self == Self.recommended ? "\(title) (empfohlen)" : title }

    var symbol: String {
        switch self {
        case .normal: "leaf.fill"
        case .gentle: "drop.halffull"
        case .hot: "thermometer.sun.fill"
        case .seedlings: "leaf"
        case .always: "arrow.triangle.2.circlepath"
        case .night: "moon.stars.fill"
        }
    }

    /// Lokale Zeit der Gerätezeitzone, `HH:mm`. „Rund um die Uhr“ endet um 23:59 (der Vertrag kennt keine
    /// Angabe „24 Stunden“; die eine Minute Pause um Mitternacht ist unschädlich).
    var window: (start: String, end: String) {
        switch self {
        case .normal: ("06:00", "21:00")
        case .gentle, .hot, .seedlings: ("06:00", "22:00")
        case .always: ("00:00", "23:59")
        case .night: ("22:00", "06:00")
        }
    }

    /// `nil` = Dauerbetrieb im Fenster.
    var cycle: CirculationCycle? {
        switch self {
        case .normal: CirculationCycle(onS: 900, offS: 4500)   // alle 90 Minuten 15 Minuten
        case .gentle: CirculationCycle(onS: 300, offS: 3300)   // stündlich 5 Minuten
        case .hot: CirculationCycle(onS: 900, offS: 2700)      // stündlich 15 Minuten
        case .seedlings: CirculationCycle(onS: 300, offS: 900) // alle 20 Minuten 5 Minuten
        case .always, .night: nil
        }
    }

    var detail: String {
        if let cycle {
            return "\(CareRules.rhythmText(cycle)) Jeden Tag von \(CareRules.hourText(window.start)) bis \(CareRules.hourText(window.end)) Uhr."
        }
        switch self {
        case .always: return "Die Pumpe läuft jeden Tag fast ohne Pause."
        case .night: return "Die Pumpe läuft jeden Tag von 22 bis 6 Uhr."
        default: return "Die Pumpe läuft jeden Tag von 6 bis 22 Uhr ohne Pause."
        }
    }

    /// Ersetzt alle Zeitplanzeilen der Tauchpumpe durch genau eine Zeile für alle Wochentage.
    func schedules() -> [CirculationSchedule] {
        [CirculationSchedule(id: "c1", enabled: true, days: Weekday.week, startLocal: window.start, endLocal: window.end, cycle: cycle)]
    }

    /// Welche Vorlage entspricht dem Zeitplan am Gerät? `nil` bei eigenen Zeitplänen (z. B. im Entwicklermodus).
    static func matching(_ list: [CirculationSchedule]) -> ScheduleTemplate? {
        let active = list.filter(\.enabled)
        guard active.count == 1, let one = active.first, Set(one.days) == Set(Weekday.week) else { return nil }
        return allCases.first { $0.window.start == one.startLocal && $0.window.end == one.endLocal && $0.cycle == one.cycle }
    }
}

/// Zustand für die Statuskarte.
nonisolated struct CareStatus: Sendable, Equatable {
    var level: HomeLevel
    var headline: String
    var detail: String?
}

/// Aktionen der Karte „Wasser“: **ein** Hauptknopf, alles Weitere im Menü „Mehr“ (Q2). M3 (Pumpe nach Klima) ändert nur das hier.
nonisolated struct WaterActions: Sendable, Equatable {
    var primary: CirculationSetMode
    var more: [CirculationSetMode]
}

nonisolated enum CareRules {
    /// E3: Der Hauptknopf zeigt den Zustand. Läuft die Pumpe (Zeitplan oder Dauerbetrieb): **Pause** (= `off`, ohne Dialog, jederzeit umkehrbar).
    /// Ist sie pausiert: **Weiter** (= zurück zum Zeitplan). „Dauerhaft einschalten“ bzw. „Zurück zum Zeitplan“ liegen im Menü „Mehr“.
    /// E4: Steht die Pumpe gerade in einer Zeitplanpause (`running == false`), ist „Pause“ sinnlos: Hauptknopf wird „Jetzt einschalten“.
    static func waterActions(for mode: CirculationMode, running: Bool = true) -> WaterActions {
        switch mode {
        case .auto where !running: WaterActions(primary: .on, more: [])
        case .auto: WaterActions(primary: .off, more: [.on])
        case .on: WaterActions(primary: .off, more: [.auto])
        case .off: WaterActions(primary: .auto, more: [.on])
        case .failsafe, .unknown: WaterActions(primary: .auto, more: [.on, .off])
        }
    }

    /// Ist der Hauptknopf „Pause“ (Pumpe läuft nach Zeitplan oder von Hand)? Sonst „Weiter“.
    static func primaryIsPause(_ mode: CirculationMode) -> Bool { mode == .auto || mode == .on }

    // MARK: Zyklen in Alltagssprache

    /// „5 Minuten“, „1 Minute“, „90 Sekunden“, „1 Minute 30 Sekunden“.
    static func durationText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) Sekunden" }
        if seconds % 60 == 0 { return seconds == 60 ? "1 Minute" : "\(seconds / 60) Minuten" }
        return "\(seconds / 60) \(seconds / 60 == 1 ? "Minute" : "Minuten") \(seconds % 60) Sekunden"
    }

    /// „Die Pumpe läuft jede Stunde 5 Minuten.“ / „… alle 90 Minuten 15 Minuten.“
    static func rhythmText(_ cycle: CirculationCycle) -> String {
        let period = cycle.onS + cycle.offS
        let every: String
        switch period {
        case 3600: every = "jede Stunde"
        case let p where p % 3600 == 0: every = "alle \(p / 3600) Stunden"
        default: every = "alle \(durationText(period))"
        }
        return "Die Pumpe läuft \(every) \(durationText(cycle.onS))."
    }

    /// `"06:00"` → `"6"`, `"06:30"` → `"6:30"`.
    static func hourText(_ hhmm: String) -> String {
        let p = hhmm.split(separator: ":")
        guard p.count == 2, let h = Int(p[0]) else { return hhmm }
        return p[1] == "00" ? "\(h)" : "\(h):\(p[1])"
    }

    /// Zeitpunkt für „nächster Lauf“: „in 12 Minuten“, „heute um 18:00 Uhr“, „morgen um 6:00 Uhr“, sonst mit Wochentag.
    static func whenText(_ target: Date, now: Date, timeZone: TimeZone) -> String {
        let seconds = target.timeIntervalSince(now).clampedInt
        if seconds < 60 { return "gleich" }
        if seconds < 90 * 60 { return "in \(max(1, (seconds + 30) / 60)) Minuten" }
        let cal = CirculationPlan.calendar(timeZone)
        let p = cal.dateComponents([.hour, .minute], from: target)
        let clock = String(format: "%d:%02d Uhr", p.hour ?? 0, p.minute ?? 0)
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: target)).day ?? 0
        switch days {
        case 0: return "heute um \(clock)"
        case 1: return "morgen um \(clock)"
        default:
            let names = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]
            return "am \(names[(cal.component(.weekday, from: target) - 1) % 7]) um \(clock)"
        }
    }

    /// Zusatzzeile für die Pumpenkarte: wie lange noch Wasser läuft bzw. wann es weitergeht (nur im Zeitplanmodus).
    static func scheduleHint(circulation: Circulation, schedules: [CirculationSchedule], now: Date, timeZone: TimeZone) -> String? {
        guard circulation.mode == .auto, circulation.reason == .schedule else { return nil }
        if circulation.on {
            for row in schedules {
                if case .running(let left) = CirculationPlan.phase(of: row, at: now, timeZone: timeZone), row.cycle != nil {
                    return "Noch etwa \(durationText(max(60, (left + 59) / 60 * 60)))."
                }
            }
            return nil
        }
        guard let next = CirculationPlan.nextRun(schedules, after: now, timeZone: timeZone) else { return nil }
        return "Nächster Lauf \(whenText(next, now: now, timeZone: timeZone))."
    }

    /// Wasserkreislauf in Alltagssprache.
    static func circulationStatus(_ circulation: Circulation) -> CareStatus {
        if circulation.mode == .failsafe || circulation.reason == .failsafe {
            return CareStatus(level: .action, headline: "Pause zur Sicherheit",
                              detail: "Das Gerät hat die Pumpe angehalten. Prüfe Wasser, Schläuche und Kabel.")
        }
        switch (circulation.on, circulation.mode) {
        case (true, .on):
            return CareStatus(level: .good, headline: "Das Wasser läuft",
                              detail: "Du hast die Pumpe eingeschaltet. Sie bleibt an, bis du „Zurück zum Zeitplan“ wählst oder pausierst.")
        case (true, _):
            return CareStatus(level: .good, headline: "Das Wasser läuft", detail: "Die Pumpe folgt dem Zeitplan.")
        case (false, .off):
            return CareStatus(level: .notice, headline: "Pausiert: die Pflanzen bekommen kein Wasser",
                              detail: "Tippe auf „Weiter“, dann läuft die Pumpe wieder nach Zeitplan.")
        case (false, .auto):
            return CareStatus(level: .good, headline: "Das Wasser macht gerade Pause",
                              detail: "Nach dem Zeitplan startet die Pumpe von selbst wieder.")
        default:
            return CareStatus(level: .unknown, headline: "Zustand unbekannt", detail: nil)
        }
    }

    // MARK: Texte für Rückmeldungen

    /// Fehlertext in Alltagssprache; unbekannte Fälle fallen auf `ControlRules.message` zurück.
    static func message(for error: DeviceError) -> String {
        switch error.code {
        case "dosing_too_soon":
            let wait = ControlRules.retryAfter(error).map { " Bitte warte noch etwa \(waitText($0))." } ?? " Bitte warte einen Moment."
            return "Gerade wurde erst Dünger gegeben." + wait
        case "dosing_limit_reached":
            return "Für diese Stunde ist genug Dünger gegeben. Versuche es später noch einmal."
        case "dosing_busy":
            return "Es wird schon Dünger gegeben. Warte, bis es fertig ist."
        case "circulation_off":
            return "Dünger geht nur, wenn das Wasser läuft. Schalte zuerst die Pumpe ein."
        case "dry_run_protection":
            return "Zu wenig Wasser im Tank. Fülle Wasser nach, dann geht es weiter."
        case "not_calibrated":
            return "Die Düngerpumpe ist noch nicht eingemessen. Das geht in den Einstellungen."
        default:
            switch error {
            case .timeout, .disconnected, .transport:
                return ControlRules.message(for: error) + " Prüfe die Verbindung und versuche es noch einmal."
            default:
                return ControlRules.message(for: error)
            }
        }
    }

    private static func waitText(_ seconds: Int) -> String {
        if seconds >= 120 { return "\((seconds + 59) / 60) Minuten" }
        if seconds >= 60 { return "eine Minute" }
        return "\(seconds) Sekunden"
    }
}
