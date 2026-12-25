import Foundation

// Klartext-Regeln für den einfachen „Pflege“-Tab: reine Logik ohne UI (nur Foundation + Modelle), damit sie
// ohne Simulator prüfbar bleibt. Wie bei `ControlRules` sind das **Eingabehilfen**: die verbindlichen
// Prüfungen (Menge, Stundenlimit, Abstand, Trockenlauf) macht das Gerät.

/// Vorlage für den Zeitplan der Tauchpumpe: ein Tagesfenster, optional mit Intervall (`cycle`, API v1.1).
/// **Die Zyklenwerte sind Startversuche** aus Herstellerangaben und Forenerfahrung (`APP-AUSBAU.md` Phase 12), nicht
/// gemessen; endgültige Werte erst nach dem Wassertest mit der echten Pumpe.
nonisolated enum ScheduleTemplate: String, CaseIterable, Identifiable, Sendable {
    case normal, gentle, hot, seedlings, always

    var id: Self { self }

    /// Vorlagen mit Pausen zuerst, dann die ohne.
    static let withBreaks: [ScheduleTemplate] = [.normal, .gentle, .hot, .seedlings]
    static let withoutBreaks: [ScheduleTemplate] = [.always]

    /// Die Vorlage, die die App zuerst nennt („Empfohlen“). Startwert, nicht gemessen.
    static let recommended: ScheduleTemplate = .normal

    var title: String {
        switch self {
        case .normal: "Normal"
        case .gentle: "Sparsam"
        case .hot: "Heiße Tage"
        case .seedlings: "Jungpflanzen"
        case .always: "Rund um die Uhr"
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
        }
    }

    /// Lokale Zeit der Gerätezeitzone, `HH:mm`. „Rund um die Uhr“ endet um 23:59 (der Vertrag kennt keine
    /// Angabe „24 Stunden“; die eine Minute Pause um Mitternacht ist unschädlich).
    var window: (start: String, end: String) {
        switch self {
        case .normal: ("06:00", "21:00")
        case .gentle, .hot, .seedlings: ("06:00", "22:00")
        case .always: ("00:00", "23:59")
        }
    }

    /// `nil` = Dauerbetrieb im Fenster.
    var cycle: CirculationCycle? {
        switch self {
        case .normal: CirculationCycle(onS: 900, offS: 4500)   // alle 90 Minuten 15 Minuten
        case .gentle: CirculationCycle(onS: 300, offS: 3300)   // stündlich 5 Minuten
        case .hot: CirculationCycle(onS: 900, offS: 2700)      // stündlich 15 Minuten
        case .seedlings: CirculationCycle(onS: 300, offS: 900) // alle 20 Minuten 5 Minuten
        case .always: nil
        }
    }

    var detail: String {
        if let cycle {
            return "\(CareRules.rhythmText(cycle)) Jeden Tag von \(CareRules.hourText(window.start)) bis \(CareRules.hourText(window.end)) Uhr."
        }
        switch self {
        case .always: return "Die Pumpe läuft jeden Tag fast ohne Pause."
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

/// Was eine Pflege-Karte sagt (C60): Ampel, farbiges Wort und der Rest des Satzes („Läuft“ + „ · noch etwa 10 Minuten“).
nonisolated struct CareLine: Sendable, Equatable {
    var level: HomeLevel
    var word: String
    var rest: String

    init(_ level: HomeLevel, _ word: String, _ detail: String? = nil) {
        self.level = level
        self.word = word
        rest = detail.map { " · " + $0 } ?? ""
    }
}

/// Beschriftung unter dem Tagesband: Anteil des Tages (0 = 0 Uhr, 1 = 24 Uhr) und Uhrzeit ohne „Uhr“.
nonisolated struct BandMark: Sendable, Equatable {
    var at: Double
    var hour: String
}

/// Aktionen der Karte „Wasser“: **ein** Hauptknopf, alles Weitere im Menü „Mehr“ (Q2). M3 (Pumpe nach Klima) ändert nur das hier.
/// `primary == nil`: Kein Pumpenbefehl hilft gerade (Notprogramm, leerer Tank); die Ansicht zeigt dann „Was tun?“.
nonisolated struct WaterActions: Sendable, Equatable {
    var primary: CirculationSetMode?
    var more: [CirculationSetMode]
}

nonisolated enum CareRules {
    /// E3: Der Hauptknopf zeigt den Zustand. Läuft die Pumpe (Zeitplan oder Dauerbetrieb): **Pause** (= `off`, ohne Dialog, jederzeit umkehrbar).
    /// Ist sie pausiert: **Weiter** (= zurück zum Zeitplan). „Dauerhaft einschalten“ bzw. „Zurück zum Zeitplan“ liegen im Menü „Mehr“.
    /// E4: Steht die Pumpe gerade in einer Zeitplanpause (`running == false`), ist „Pause“ sinnlos: Hauptknopf wird „Jetzt einschalten“.
    /// C55: Sperrt der Trockenlaufschutz (`blocked`), gibt es keinen Hauptknopf; möglich bleibt nur, was die Pumpe nicht einschaltet.
    static func waterActions(for mode: CirculationMode, running: Bool = true, blocked: Bool = false) -> WaterActions {
        switch mode {
        case .auto where blocked: WaterActions(primary: nil, more: [])
        case .on where blocked: WaterActions(primary: nil, more: [.auto, .off])
        case .off where blocked: WaterActions(primary: nil, more: [.auto])
        case _ where blocked: WaterActions(primary: nil, more: [.off])
        case .auto where !running: WaterActions(primary: .on, more: [])
        case .auto: WaterActions(primary: .off, more: [.on])
        case .on: WaterActions(primary: .off, more: [.auto])
        case .off: WaterActions(primary: .auto, more: [.on])
        case .failsafe: WaterActions(primary: nil, more: [.on, .off])
        case .unknown: WaterActions(primary: .auto, more: [.on, .off])
        }
    }

    /// Ist der Hauptknopf „Pause“ (Pumpe läuft nach Zeitplan oder von Hand)? Sonst „Weiter“.
    static func primaryIsPause(_ mode: CirculationMode) -> Bool { mode == .auto || mode == .on }

    // MARK: Pause (API v1.5: endet im Gerät von selbst)

    /// Zusätzliche Pausenlängen im Menü „Mehr“; der Knopf „Pause“ nutzt den Gerätestandard (1 h).
    static let longerPauseHours = [2, 4]

    /// Restzeit der Pause in Sekunden: `remaining_s` minus das Alter des Zustands. `nil`, wenn keine befristete Pause läuft.
    static func pauseRemaining(_ circulation: Circulation, receivedAt: Date?, now: Date) -> Int? {
        guard circulation.mode == .off, let remaining = circulation.remainingS, let receivedAt else { return nil }
        return max(0, remaining - max(0, now.timeIntervalSince(receivedAt).clampedInt))
    }

    /// „1 Stunde 5 Minuten“ (auf ganze Minuten aufgerundet)
    static func pauseText(_ seconds: Int) -> String {
        let minutes = max(1, (seconds + 59) / 60)
        let h = minutes / 60, m = minutes % 60
        var parts: [String] = []
        if h > 0 { parts.append(h == 1 ? "1 Stunde" : "\(h) Stunden") }
        if m > 0 { parts.append(m == 1 ? "1 Minute" : "\(m) Minuten") }
        return parts.joined(separator: " ")
    }

    // MARK: Zyklen in Alltagssprache

    /// „5 Minuten“, „1 Minute“, „90 Sekunden“, „1 Minute 30 Sekunden“.
    static func durationText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) Sekunden" }
        if seconds % 60 == 0 { return seconds == 60 ? "1 Minute" : "\(seconds / 60) Minuten" }
        return "\(seconds / 60) \(seconds / 60 == 1 ? "Minute" : "Minuten") \(seconds % 60) Sekunden"
    }

    /// „Die Pumpe läuft jede Stunde 5 Minuten.“ / „… alle 90 Minuten 15 Minuten.“
    static func rhythmText(_ cycle: CirculationCycle) -> String {
        "Die Pumpe läuft \(everyText(cycle)) \(durationText(cycle.onS))."
    }

    /// „jede Stunde“, „alle 90 Minuten“
    private static func everyText(_ cycle: CirculationCycle) -> String {
        let period = cycle.onS + cycle.offS
        return switch period {
        case 3600: "jede Stunde"
        case let p where p % 3600 == 0: "alle \(p / 3600) Stunden"
        default: "alle \(durationText(period))"
        }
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

    /// Rest des Satzes in der Karte „Wasser“: wie lange es noch läuft bzw. wann es weitergeht (nur im Zeitplanmodus).
    static func scheduleHint(circulation: Circulation, schedules: [CirculationSchedule], now: Date, timeZone: TimeZone) -> String? {
        guard circulation.mode == .auto, circulation.reason == .schedule else { return nil }
        if circulation.on {
            for row in schedules {
                if case .running(let left) = CirculationPlan.phase(of: row, at: now, timeZone: timeZone), row.cycle != nil {
                    return "noch etwa \(durationText(max(60, (left + 59) / 60 * 60)))"
                }
            }
            return nil
        }
        guard let next = CirculationPlan.nextRun(schedules, after: now, timeZone: timeZone) else { return nil }
        return "weiter \(whenText(next, now: now, timeZone: timeZone))"
    }

    // MARK: Drei Karten, ein Satz je Karte (C60)

    /// Karte „Wasser“. Bei „gut“ und in der Pause kurz (eine Zeile, die Knöpfe bleiben stehen), Sperren mit vollem Grund.
    static func waterLine(circulation: Circulation, schedules: [CirculationSchedule], levelUnclear: Bool, calm: Bool, data: DataStatus,
                          receivedAt: Date?, now: Date, timeZone: TimeZone) -> CareLine {
        let line = currentWaterLine(circulation: circulation, schedules: schedules, levelUnclear: levelUnclear, calm: calm,
                                    receivedAt: receivedAt, now: now, timeZone: timeZone)
        return asOf(line, data: data, detail: HomeRules.staleText(since: receivedAt, now: now))
    }

    private static func currentWaterLine(circulation: Circulation, schedules: [CirculationSchedule], levelUnclear: Bool, calm: Bool,
                                         receivedAt: Date?, now: Date, timeZone: TimeZone) -> CareLine {
        if circulation.reason == .dryRunProtection {
            let detail = circulationStatus(circulation, levelUnclear: levelUnclear).detail
            return levelUnclear ? CareLine(.action, "Wasserstand unklar", "Die Pumpe ist aus. " + (detail ?? "")) : CareLine(.action, "Wasser nachfüllen", detail)
        }
        if circulation.mode == .failsafe || circulation.reason == .failsafe {
            return CareLine(.action, "Notprogramm", (circulation.on ? "Das Wasser läuft gerade. " : "Das Wasser macht gerade Pause. ") + failsafeDetail)
        }
        let planned = schedules.contains(where: \.enabled)
        let hint = scheduleHint(circulation: circulation, schedules: schedules, now: now, timeZone: timeZone)
        switch (circulation.on, circulation.mode) {
        case (true, .on): return permanentLine
        case (false, .off):
            return CareLine(.notice, "Pausiert", pauseRemaining(circulation, receivedAt: receivedAt, now: now).map { "noch etwa " + pauseText($0) } ?? "endet von selbst")
        case (true, .auto) where circulation.reason == .dosing: return CareLine(.good, "Läuft", "der Dünger wird verteilt")
        case (true, .auto): return CareLine(.good, "Läuft", hint ?? (!planned ? "ohne Zeitplan" : calm ? "du musst nichts tun" : "nach Zeitplan"))
        // Ohne Plan startet die Pumpe nicht von selbst: Das ist nicht „gut“ (Noah, C60).
        case (false, .auto): return planned ? CareLine(.good, "Macht Pause", hint ?? "startet von selbst wieder") : CareLine(.notice, "Steht", "kein Zeitplan aktiv")
        default: return CareLine(.unknown, "Unbekannt", "das Gerät meldet keinen klaren Zustand")
        }
    }

    /// Karte „Zeitplan“. Ruht der Plan, sagt sie das, statt grün weiter „Normal“ zu melden. `schedules == nil`: noch nicht geladen.
    static func planLine(circulation: Circulation, schedules: [CirculationSchedule]?, data: DataStatus) -> CareLine {
        guard let schedules else { return CareLine(.unknown, "Noch nicht geladen") }
        guard schedules.contains(where: \.enabled) else { return asOf(CareLine(.notice, "Kein Zeitplan", "wähle einen Rhythmus"), data: data) }
        return asOf(planRests(circulation) ? restingLine(schedules) : activeLine(schedules), data: data)
    }

    /// Entscheidet gerade etwas anderes als der Zeitplan (Pause, von Hand an, Notprogramm, leerer Tank)?
    static func planRests(_ circulation: Circulation) -> Bool {
        circulation.mode != .auto || circulation.reason == .dryRunProtection || circulation.reason == .failsafe
    }

    private static func planName(_ schedules: [CirculationSchedule]) -> String { ScheduleTemplate.matching(schedules)?.title ?? "Eigener" }

    private static func restingLine(_ schedules: [CirculationSchedule]) -> CareLine {
        CareLine(.unknown, "Ruht gerade", ScheduleTemplate.matching(schedules) == nil ? "danach wieder dein Plan" : "danach wieder „\(planName(schedules))“")
    }

    private static func activeLine(_ schedules: [CirculationSchedule]) -> CareLine {
        let active = schedules.filter(\.enabled)
        let detail: String
        if active.count > 1 {
            detail = "\(active.count) Einträge"
        } else if let cycle = active.first?.cycle {
            detail = "\(everyText(cycle)) für \(durationText(cycle.onS))"
        } else if ScheduleTemplate.matching(schedules) == .always {
            detail = "fast ohne Pause"
        } else {
            detail = active.first.map { "von \(hourText($0.startLocal)) bis \(hourText($0.endLocal)) Uhr" } ?? ""
        }
        return CareLine(.good, planName(schedules), detail)
    }

    /// Ohne frische Daten: nur der letzte Stand, nie grün. Warnungen behalten Stufe und Grund, alles andere bekommt `detail` („Stand vor 5 Min“).
    static func asOf(_ line: CareLine, data: DataStatus, detail: String? = nil) -> CareLine {
        guard data != .current else { return line }
        var old = CareLine(HomeRules.shown(line.level, data: data), "Zuletzt: \(line.word)", detail)
        if line.level == .action || line.level == .notice { old.rest = line.rest }
        return old
    }

    private static let permanentLine = CareLine(.good, "Dauerhaft an", "nicht nach Zeitplan")

    /// Sätze, zwischen denen ein Tipp wechselt: Die Karten halten für sie Platz frei, damit nichts verrutscht (wichtig bei großer Schrift).
    static let reservedWater = [permanentLine, CareLine(.good, "Pausiert", "noch etwa 3 Stunden 59 Minuten"), CareLine(.good, "Macht Pause", "weiter morgen um 6:00 Uhr")]
    static func reservedPlan(_ schedules: [CirculationSchedule]) -> [CareLine] {
        schedules.contains(where: \.enabled) ? [activeLine(schedules), restingLine(schedules)] : []
    }

    /// Beginn und Ende des Plans unter dem Tagesband. Aus dem Zeitplan, nicht aus den Läufen: „Normal“ gilt bis 21 Uhr, der letzte Lauf
    /// endet früher. Bei mehreren Einträgen oder über Mitternacht steht der ganze Tag da.
    static func bandMarks(_ schedules: [CirculationSchedule]) -> [BandMark] {
        let whole = [BandMark(at: 0, hour: "0"), BandMark(at: 1, hour: "24")]
        let active = schedules.filter(\.enabled)
        guard active.count == 1, let row = active.first else { return whole }
        let start = CirculationPlan.secondsOfDay(row.startLocal), end = CirculationPlan.secondsOfDay(row.endLocal)
        guard start < end else { return whole }
        let last = end >= 86_340     // 23:59 heißt im Vertrag „bis Mitternacht“
        return [BandMark(at: Double(start) / 86_400, hour: hourText(row.startLocal)), BandMark(at: last ? 1 : Double(end) / 86_400, hour: last ? "24" : hourText(row.endLocal))]
    }

    /// Darf die Pflege „Läuft von selbst“ sagen? Nur mit frischen Werten, im Zeitplan und wenn auch sonst nichts zu tun ist.
    static func runsItself(circulation: Circulation, overall: HomeLevel, data: DataStatus) -> Bool {
        data == .current && circulation.mode == .auto && circulation.reason != .dryRunProtection && (overall == .good || overall == .settling)
    }

    /// Füllstand ohne verwertbaren, aktuellen Wert: Dann darf kein Text „nachfüllen“ behaupten.
    static func levelUnclear(_ state: DeviceState) -> Bool {
        state.sensorStatus[.levelPct].map { $0 != .ok } ?? false || state.measurements.levelPct == nil
    }

    /// Der Trockenlaufschutz lehnt „Einschalten“ ab (`409 dry_run_protection`), also sperrt die App den Knopf vorher.
    static func switchOnBlocked(_ circulation: Circulation) -> Bool { circulation.reason == .dryRunProtection }

    /// Wasserkreislauf in Alltagssprache. Der Grund geht vor dem Modus: Er nennt die Regel, die gerade entscheidet.
    static func circulationStatus(_ circulation: Circulation, levelUnclear: Bool = false) -> CareStatus {
        if circulation.reason == .dryRunProtection {
            return levelUnclear
                ? CareStatus(level: .action, headline: "Wasserstand unklar: Die Pumpe ist aus",
                             detail: "Prüfe den Schwimmer im Tank und schau nach, ob genug Wasser drin ist.")
                : CareStatus(level: .action, headline: "Wasser nachfüllen",
                             detail: circulation.mode == .off
                                 ? "Die Pumpe ist aus, damit sie nicht trocken läuft. Außerdem ist eine Pause eingestellt."
                                 : "Die Pumpe ist aus, damit sie nicht trocken läuft. Mit genug Wasser startet sie wieder.")
        }
        if circulation.mode == .failsafe || circulation.reason == .failsafe {
            // Notrhythmus (Entscheidung 34): Die Pumpe läuft weiter, nur ohne Uhrzeit.
            return CareStatus(level: .action,
                              headline: circulation.on ? "Notprogramm: Das Wasser läuft" : "Notprogramm: Die Pumpe macht Pause",
                              detail: failsafeDetail)
        }
        switch (circulation.on, circulation.mode) {
        case (true, .on):
            return CareStatus(level: .good, headline: "Das Wasser läuft",
                              detail: "Dauerhaft an, bis du „Zurück zum Zeitplan“ wählst.")
        case (true, _):
            return CareStatus(level: .good, headline: "Das Wasser läuft", detail: "Die Pumpe folgt dem Zeitplan.")
        case (false, .off):
            return CareStatus(level: .notice, headline: "Das Wasser ist pausiert",
                              detail: "Die Pflanzen bekommen kein Wasser. Die Pause endet von selbst.")
        case (false, .auto):
            return CareStatus(level: .good, headline: "Das Wasser macht gerade Pause",
                              detail: "Nach dem Zeitplan startet die Pumpe von selbst wieder.")
        default:
            return CareStatus(level: .unknown, headline: "Zustand unbekannt", detail: nil)
        }
    }

    static let failsafeDetail = "Die Uhrzeit fehlt. Die Pumpe läuft 15 Minuten, dann 75 Minuten Pause."

    // MARK: Texte für Rückmeldungen

    /// Fehlertext in Alltagssprache; unbekannte Fälle fallen auf `ControlRules.message` zurück.
    static func message(for error: DeviceError) -> String {
        switch error.code {
        case "dosing_too_soon":
            let wait = ControlRules.retryAfter(error).map { " Bitte warte noch etwa \(waitText($0))." } ?? " Bitte warte einen Moment."
            return "Gerade wurde erst Dünger gegeben." + wait
        case "dosing_limit_reached":
            // `window` (v1.5) sagt, welche Grenze greift; ohne Angabe wird keine behauptet.
            var window: String?
            if case .api(_, let body) = error { window = body.error.details?["window"]?.string }
            return switch window {
            case "day": "Für heute ist genug Dünger gegeben. Morgen geht es weiter."
            case "hour": "Für diese Stunde ist genug Dünger gegeben. Versuche es später noch einmal."
            default: "Es ist genug Dünger gegeben. Versuche es später noch einmal."
            }
        case "dosing_busy":
            return "Es wird schon Dünger gegeben. Warte, bis es fertig ist."
        case "circulation_off":
            return "Dünger geht nur, wenn das Wasser läuft. Schalte zuerst die Pumpe ein."
        case "dry_run_protection":
            return "Zu wenig Wasser im Tank oder der Wasserstand ist unklar. Fülle nach und prüfe den Schwimmer."
        case "not_calibrated":
            return "Die Düngerpumpe ist noch nicht eingemessen. Das geht in den Einstellungen im Entwicklermodus unter „Dosierung“."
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
