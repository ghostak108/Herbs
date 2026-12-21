import Foundation

// Test der einfachen Pflege-Ansicht (CareRules), der Meldungen (MessageRules) und der Zusätze in ControlModel
// (Zeitplan-Vorlage, Schalter „Automatisch düngen“) gegen den Mock. Aufruf: run-care-tests.sh

/// AppState braucht nur den Typ; die echte AppSection hängt an den Views und wird hier nicht mitkompiliert.
enum AppSection { case dashboard }

var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }

let dir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Frontend/Fixtures")
func load<T: Decodable>(_ type: T.Type, _ file: String) -> T {
    let data = try! Data(contentsOf: dir.appendingPathComponent(file))
    return try! APICoding.decoder().decode(T.self, from: data)
}

nonisolated final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now: Date
    init(_ start: Date = Date()) { now = start }
    func read() -> Date { lock.lock(); defer { lock.unlock() }; return now }
    func advance(_ s: TimeInterval) { lock.lock(); now = now.addingTimeInterval(s); lock.unlock() }
}

let base = load(DeviceSettings.self, "rest/settings.json")

@MainActor
func run() async {
    // 2. Zeitplan-Vorlagen
    for t in ScheduleTemplate.allCases {
        let list = t.schedules()
        check(list.count == 1 && list[0].enabled && Set(list[0].days) == Set(Weekday.week), "\(t.title): eine Zeile, alle Wochentage")
        check(ScheduleTemplate.matching(list) == t, "\(t.title): wird wiedererkannt")
        check(list[0].startLocal.count == 5 && list[0].endLocal.count == 5, "\(t.title): Format HH:mm")
    }
    check(ScheduleTemplate.matching([]) == nil, "kein Zeitplan: keine Vorlage")
    // Q2: Rhythmus-Namen und Wasser-Aktionen (ein Hauptknopf)
    check(ScheduleTemplate.normal.listTitle == "Normal (empfohlen)" && ScheduleTemplate.gentle.listTitle == "Sparsam", "Rhythmus-Namen: nur die empfohlene Vorlage trägt den Zusatz")
    check(Set(ScheduleTemplate.withBreaks + ScheduleTemplate.withoutBreaks) == Set(ScheduleTemplate.allCases), "alle Vorlagen stehen im Auswahl-Blatt")
    for mode in [CirculationMode.auto, .on, .off, .failsafe, .unknown] {
        let a = CareRules.waterActions(for: mode)
        check(!a.more.contains(a.primary), "Wasser \(mode): Hauptknopf nicht doppelt im Menü")
        check(Set([a.primary] + a.more).count == 3 - (mode == .auto || mode == .on || mode == .off ? 1 : 0), "Wasser \(mode): alle nötigen Aktionen erreichbar")
    }
    check(CareRules.waterActions(for: .auto) == WaterActions(primary: .off, more: [.on]), "E3 Zeitplanbetrieb: Hauptknopf „Pause“, Dauerbetrieb im Menü")
    check(CareRules.waterActions(for: .on) == WaterActions(primary: .off, more: [.auto]), "E3 Dauerbetrieb: Hauptknopf „Pause“, Zeitplan im Menü")
    check(CareRules.waterActions(for: .off) == WaterActions(primary: .auto, more: [.on]), "E3 pausiert: Hauptknopf „Weiter“ (zurück zum Zeitplan)")
    check(CareRules.waterActions(for: .auto, running: false) == WaterActions(primary: .on, more: []), "E4 Zeitplanpause: Hauptknopf „Jetzt einschalten“, kein Menü")
    check(CareRules.waterActions(for: .failsafe).primary == .auto, "Sicherheitsmodus: Hauptknopf bleibt Zeitplan")
    check(CareRules.primaryIsPause(.auto) && CareRules.primaryIsPause(.on) && !CareRules.primaryIsPause(.off) && !CareRules.primaryIsPause(.failsafe), "E3 Pause nur bei laufender Pumpe")
    var shifted = ScheduleTemplate.always.schedules(); shifted[0].startLocal = "07:00"
    check(ScheduleTemplate.matching(shifted) == nil, "eigene Zeit: keine Vorlage")
    var off = ScheduleTemplate.always.schedules(); off[0].enabled = false
    check(ScheduleTemplate.matching(off) == nil, "abgeschaltete Zeile: keine Vorlage")
    var partial = ScheduleTemplate.always.schedules(); partial[0].days = [.mon, .tue]
    check(ScheduleTemplate.matching(partial) == nil, "nur einige Wochentage: keine Vorlage")
    check(ScheduleTemplate.matching(ScheduleTemplate.always.schedules() + ScheduleTemplate.night.schedules()) == nil, "zwei Zeilen: keine Vorlage")
    let patchData = try! APICoding.encoder().encode({ () -> SettingsPatch in
        var p = SettingsPatch(settingsRev: 7)
        try! p.replaceCirculationSchedules(ScheduleTemplate.night.schedules())
        return p
    }())
    let patchText = String(decoding: patchData, as: UTF8.self)
    check(patchText.contains("\"settings_rev\":7") && patchText.contains("\"start_local\":\"22:00\"") && patchText.contains("\"circulation\""),
          "Patch enthält Revision und Zeitplan: \(patchText)")

    // 3. Statustexte
    func circ(on: Bool, _ mode: CirculationMode, _ reason: CirculationReason) -> Circulation {
        Circulation(on: on, mode: mode, reason: reason, sinceUtc: Date())
    }
    check(CareRules.circulationStatus(circ(on: true, .auto, .schedule)).level == .good, "läuft nach Zeitplan: gut")
    check(CareRules.circulationStatus(circ(on: false, .auto, .schedule)).headline.contains("Pause"), "Zeitplanpause")
    check(CareRules.circulationStatus(circ(on: false, .off, .manual)).headline == "Pausiert: die Pflanzen bekommen kein Wasser", "E3 Pausenpille")
    check(CareRules.circulationStatus(circ(on: false, .off, .manual)).level == .notice, "von Hand aus: Hinweis")
    check(CareRules.circulationStatus(circ(on: true, .on, .manual)).detail?.contains("Zurück zum Zeitplan") == true, "von Hand an: Hinweis auf Zeitplan")
    check(CareRules.circulationStatus(circ(on: false, .failsafe, .failsafe)).level == .action, "Sicherheitsmodus: handeln")
    check(CareRules.circulationStatus(circ(on: false, .unknown, .manual)).level == .unknown, "unbekannt bleibt unbekannt")
    // 4. Fehlertexte in Alltagssprache
    check(CareRules.message(for: DeviceError.api(409, "dosing_busy")).contains("Es wird schon Dünger gegeben"), "dosing_busy")
    check(CareRules.message(for: DeviceError.api(409, "circulation_off")).contains("Schalte zuerst die Pumpe ein"), "circulation_off")
    check(CareRules.message(for: DeviceError.api(409, "dry_run_protection")).contains("Zu wenig Wasser"), "dry_run_protection")
    check(CareRules.message(for: DeviceError.api(429, "dosing_too_soon")).contains("einen Moment"), "dosing_too_soon ohne Wartezeit")
    check(CareRules.message(for: .timeout).contains("Prüfe die Verbindung"), "Zeitüberschreitung: Hinweis")
    check(CareRules.message(for: DeviceError.api(500, "brand_new_code")).contains("brand_new_code"), "unbekannter Code bleibt sichtbar (Rückfall)")
    let tooSoon = load(APIErrorBody.self, "errors/dosing_limit_reached.json")
    check(CareRules.message(for: .api(status: 409, body: tooSoon)).contains("genug Dünger"), "dosing_limit_reached aus Fixture")

    // 5. Meldungen
    func event(_ type: String, _ data: [String: JSONValue] = [:]) -> DeviceEvent {
        DeviceEvent(tUtc: Date(timeIntervalSince1970: 1_800_000_000), type: type, data: data)
    }
    let codes = ["ec_mS_cm_low", "ec_mS_cm_high", "water_temp_C_high", "water_temp_C_low", "level_empty", "level_pct_low",
                 "air_temp_C_high", "air_humidity_pct_low", "sensor_error:ec_mS_cm", "sd_error", "time_not_set",
                 "failsafe_active", "dosing_limit_reached", "irgendein_neuer_code"]
    let forbidden = ["EC", "TDS", "mS/cm", "Revision", "_", "settings_rev", "job_id"]
    var all: [MessagePresentation] = []
    for code in codes {
        for sev in ["warning", "critical"] {
            let m = MessageRules.presentation(for: event("alarm_raised", ["code": .string(code), "severity": .string(sev), "value": .number(1), "limit": .number(2)]))
            all.append(m)
            check(!m.title.isEmpty && m.level != .good, "Alarm \(code)/\(sev): Titel und Stufe")
        }
        let cleared = MessageRules.presentation(for: event("alarm_cleared", ["code": .string(code)]))
        all.append(cleared)
        check(cleared.level == .good, "Alarm beendet \(code): gut")
    }
    check(MessageRules.presentation(for: event("alarm_raised", ["code": .string("level_empty"), "severity": .string("critical")])).level == .action, "Tank leer: handeln")
    check(MessageRules.presentation(for: event("alarm_raised", ["code": .string("ec_mS_cm_low"), "severity": .string("warning")])).title == "Nährstoffe: zu wenig Dünger", "Nährstoffe zu niedrig: Klartext")
    check(MessageRules.presentation(for: event("alarm_raised", ["code": .string("water_temp_C_high"), "severity": .string("warning")])).detail?.contains("schattiger") == true, "Wassertemperatur: Handlungshinweis")
    let others: [DeviceEvent] = [
        event("dosing_started", ["source": .string("app"), "volume_ml": .number(2)]),
        event("dosing_finished", ["source": .string("schedule"), "dosed_ml": .number(2), "aborted": .bool(false)]),
        event("dosing_finished", ["source": .string("app"), "dosed_ml": .number(0.5), "aborted": .bool(true)]),
        event("circulation_changed", ["on": .bool(true), "mode": .string("on"), "reason": .string("manual")]),
        event("circulation_changed", ["on": .bool(false), "mode": .string("auto"), "reason": .string("schedule")]),
        event("settings_changed", ["settings_rev": .number(12)]),
        event("failsafe_entered"), event("failsafe_left"), event("etwas_neues", ["x": .number(1)]), event("dosing_finished"),
    ]
    all += others.map(MessageRules.presentation(for:))
    for m in all {
        let text = ([m.title] + (m.detail.map { [$0] } ?? [])).joined(separator: " ")
        check(!forbidden.contains { text.contains($0) }, "keine Fachbegriffe/Rohcodes: \(text)")
    }
    check(MessageRules.presentation(for: others[2]).title == "Düngergabe abgebrochen", "abgebrochen")
    check(MessageRules.presentation(for: others[5]).detail == nil, "Einstellungen geändert: ohne Revisionsnummer")
    check(MessageRules.presentation(for: others[8]).title == "Meldung vom Gerät", "unbekannter Typ neutral")
    let dosFin = load(EventsFixture.self, "rest/events.json").events.first.map(MessageRules.presentation(for:))
    check(dosFin?.title == "Dünger gegeben" && dosFin?.detail == "Nach Zeitplan.", "Fixture-Ereignis dosing_finished: \(dosFin?.title ?? "-")")

    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    check(MessageRules.dayTitle(now, now: now, calendar: cal) == "Heute", "Tagesüberschrift heute")
    check(MessageRules.dayTitle(now.addingTimeInterval(-86_400), now: now, calendar: cal) == "Gestern", "Tagesüberschrift gestern")
    check(MessageRules.dayTitle(now.addingTimeInterval(-3 * 86_400), now: now, calendar: cal).contains("2027") || MessageRules.dayTitle(now.addingTimeInterval(-3 * 86_400), now: now, calendar: cal).contains("2026"),
          "älterer Tag mit Datum")

    // 5b. Einfacher Verlauf
    let ec = Threshold(min: 0.8, max: 1.6), onlyMax = Threshold(min: nil, max: 25), none = Threshold(min: nil, max: nil)
    check(SimpleHistoryRules.metrics == [.ecMsCm, .waterTempC] && SimpleHistoryRules.ranges == [.week, .month], "zwei Kurven, 7/30 Tage")
    check(SimpleHistoryRules.rangeTitle(.week) == "7 Tage" && SimpleHistoryRules.rangeTitle(.month) == "30 Tage", "Zeitraumtitel")
    check(SimpleHistoryRules.title(for: .ecMsCm) == "Nährstoffe" && SimpleHistoryRules.title(for: .waterTempC) == "Wassertemperatur", "Kurventitel ohne Fachbegriffe")
    check(SimpleHistoryRules.verdict(value: 1.2, threshold: ec) == .inRange, "Wert im Band")
    check(SimpleHistoryRules.verdict(value: 0.5, threshold: ec) == .below && SimpleHistoryRules.verdict(value: 2, threshold: ec) == .above, "Wert unter/über Band")
    check(SimpleHistoryRules.verdict(value: 0.8, threshold: ec) == .inRange && SimpleHistoryRules.verdict(value: 1.6, threshold: ec) == .inRange, "Grenzen gehören zum Band")
    check(SimpleHistoryRules.verdict(value: 30, threshold: onlyMax) == .above && SimpleHistoryRules.verdict(value: -5, threshold: onlyMax) == .inRange, "offenes Band")
    check(SimpleHistoryRules.verdict(value: 1, threshold: none) == .noRange && SimpleHistoryRules.verdict(value: 1, threshold: nil) == .noRange, "ohne Grenzwerte kein Urteil")
    check(SimpleHistoryRules.comfortRange(none) == nil && SimpleHistoryRules.comfortRange(nil) == nil, "ohne Grenzwerte kein Band")
    for metric in SimpleHistoryRules.metrics {
        for v in [SimpleHistoryRules.Verdict.inRange, .below, .above, .noRange] {
            let text = SimpleHistoryRules.sentence(for: metric, verdict: v)
            check(!text.isEmpty && !forbidden.contains { text.contains($0) }, "Satz \(metric) \(v): \(text)")
        }
    }
    check(SimpleHistoryRules.sentence(for: .ecMsCm, verdict: .below) == "Zuletzt zu wenig Dünger im Wasser.", "Nährstoffe zu niedrig: Klartext")
    let dom = SimpleHistoryRules.yDomain(dataMin: 1.0, dataMax: 1.2, comfort: (0.8, 1.6))
    check(dom != nil && dom!.lowerBound < 0.8 && dom!.upperBound > 1.6, "y-Bereich enthält Band: \(String(describing: dom))")
    let dom2 = SimpleHistoryRules.yDomain(dataMin: 10, dataMax: 30, comfort: nil)
    check(dom2 != nil && dom2!.lowerBound < 10 && dom2!.upperBound > 30, "y-Bereich enthält Daten")
    check(SimpleHistoryRules.yDomain(dataMin: nil, dataMax: nil, comfort: nil) == nil, "ohne Daten kein y-Bereich")
    let dom3 = SimpleHistoryRules.yDomain(dataMin: 5, dataMax: 5, comfort: nil)
    check(dom3 != nil && dom3!.lowerBound < dom3!.upperBound, "konstante Kurve: Bereich nicht leer")

    // 5c. Zyklen (API v1.1): Fenster, Zyklus, Mitternacht, ODER, ältere Geräte ohne cycle
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    var berlinCal = Calendar(identifier: .gregorian); berlinCal.timeZone = berlin
    // 2026-12-14 ist ein Montag; day: 0 = Montag, 1 = Dienstag, …
    func at(_ day: Int, _ h: Int, _ m: Int, _ sec: Int = 0) -> Date {
        berlinCal.date(from: DateComponents(year: 2026, month: 12, day: 14 + day, hour: h, minute: m, second: sec))!
    }
    func phase(_ row: CirculationSchedule, _ d: Date) -> CirculationPlan.Phase { CirculationPlan.phase(of: row, at: d, timeZone: berlin) }
    let normal = ScheduleTemplate.normal.schedules()[0]            // 06-21, 900 s an, 4500 s aus
    check(normal.cycle == CirculationCycle(onS: 900, offS: 4500), "Vorlage Normal: 15 min an, 75 min aus")
    check(phase(normal, at(0, 5, 59, 59)) == .outside, "Zyklus: vor Fensterbeginn aus dem Fenster")
    check(phase(normal, at(0, 6, 0)) == .running(secondsLeft: 900), "Zyklus: Fensterbeginn = an")
    check(phase(normal, at(0, 6, 14, 59)) == .running(secondsLeft: 1), "Zyklus: letzte Sekunde an")
    check(phase(normal, at(0, 6, 15)) == .paused, "Zyklus: nach on_s Pause")
    check(phase(normal, at(0, 7, 29, 59)) == .paused, "Zyklus: letzte Sekunde Pause")
    check(phase(normal, at(0, 7, 30)) == .running(secondsLeft: 900), "Zyklus: zweiter Lauf")
    check(phase(normal, at(0, 19, 30)) == .running(secondsLeft: 900), "Zyklus: letzter Lauf im Fenster")
    check(phase(normal, at(0, 20, 59, 59)) == .paused, "Zyklus: kurz vor Fensterende in Pause")
    check(phase(normal, at(0, 21, 0)) == .outside, "Zyklus: Fensterende = aus")
    var cut = normal; cut.startLocal = "06:00"; cut.endLocal = "06:30"; cut.cycle = CirculationCycle(onS: 3600, offS: 60)
    check(phase(cut, at(0, 6, 0)) == .running(secondsLeft: 1800), "Fensterende kappt den laufenden Zyklus (min(on_s, Rest))")
    check(phase(cut, at(0, 6, 30)) == .outside, "… und danach ist Schluss")
    var overnight = CirculationSchedule(id: "n", enabled: true, days: [.mon], startLocal: "22:00", endLocal: "06:00",
                                        cycle: CirculationCycle(onS: 600, offS: 600))
    check(phase(overnight, at(0, 22, 0)) == .running(secondsLeft: 600), "Mitternachtsfenster: Abend gehört zum Starttag")
    check(phase(overnight, at(0, 22, 10)) == .paused, "Mitternachtsfenster: Pause")
    check(phase(overnight, at(1, 1, 0)) == .running(secondsLeft: 600), "Mitternachtsfenster: Morgenteil gehört zum Vortag (Dienstag 01:00)")
    check(phase(overnight, at(1, 22, 0)) == .outside, "Mitternachtsfenster: Dienstagabend nicht in days")
    check(phase(overnight, at(0, 21, 59)) == .outside, "Mitternachtsfenster: Montag vor Beginn")
    overnight.enabled = false
    check(phase(overnight, at(0, 22, 0)) == .outside, "abgeschaltete Zeile")
    var plain = ScheduleTemplate.gentle.schedules()[0]; plain.cycle = nil
    check(plain.cycle == nil && phase(plain, at(0, 12, 0)) == .running(secondsLeft: 36_000), "ohne cycle: Dauerbetrieb im Fenster (wie v1)")
    check(phase(plain, at(0, 22, 0)) == .outside, "ohne cycle: Fensterende")
    let zeroCycle = CirculationSchedule(id: "z", enabled: true, days: Weekday.week, startLocal: "06:00", endLocal: "07:00", cycle: CirculationCycle(onS: 0, offS: 0))
    check(phase(zeroCycle, at(0, 6, 30)) == .running(secondsLeft: 1800), "ungültiger Zyklus (0/0) wird wie Dauerbetrieb gelesen, keine Division durch 0")
    let both = [ScheduleTemplate.seedlings.schedules()[0], CirculationSchedule(id: "c2", enabled: true, days: Weekday.week, startLocal: "06:05", endLocal: "06:10")]
    check(CirculationPlan.wantsPump(both, at: at(0, 6, 7), timeZone: berlin), "ODER: Zeile 2 läuft, Zeile 1 pausiert")
    check(!CirculationPlan.wantsPump(both, at: at(0, 6, 12), timeZone: berlin), "ODER: beide aus")
    check(!CirculationPlan.wantsPump([], at: at(0, 12, 0), timeZone: berlin), "kein Zeitplan: Pumpe aus")

    // nächster Lauf
    check(CirculationPlan.nextRun([normal], after: at(0, 6, 20), timeZone: berlin) == at(0, 7, 30), "nächster Lauf nach der ersten Pause")
    check(CirculationPlan.nextRun([normal], after: at(0, 19, 50), timeZone: berlin) == at(1, 6, 0), "nächster Lauf nach dem letzten: morgen früh")
    check(CirculationPlan.nextRun([normal], after: at(0, 6, 0), timeZone: berlin) == at(0, 7, 30), "„nach“ heißt strikt später")
    check(CirculationPlan.nextRun([plain], after: at(0, 23, 0), timeZone: berlin) == at(1, 6, 0), "Dauerlauf: nächster Fensterbeginn")
    var weekend = plain; weekend.days = [.sat]
    check(CirculationPlan.nextRun([weekend], after: at(0, 12, 0), timeZone: berlin) == at(5, 6, 0), "nur Samstag: nächster Samstag (14.12. + 5 Tage)")
    check(CirculationPlan.nextRun([], after: at(0, 12, 0), timeZone: berlin) == nil, "ohne Zeilen: nil")
    var offRow = plain; offRow.enabled = false
    check(CirculationPlan.nextRun([offRow], after: at(0, 12, 0), timeZone: berlin) == nil, "nur abgeschaltete Zeile: nil")
    check(CirculationPlan.nextRun([overnight], after: at(0, 12, 0), timeZone: berlin) == nil, "abgeschaltetes Nachtfenster: nil")

    // Vorlagen: erkannt, unterscheidbar, Klartext
    for t in ScheduleTemplate.allCases { check(ScheduleTemplate.matching(t.schedules()) == t, "\(t.title): wird mit Zyklus wiedererkannt") }
    check(ScheduleTemplate.withBreaks + ScheduleTemplate.withoutBreaks == ScheduleTemplate.allCases, "alle Vorlagen in genau einer Gruppe")
    check(Set(ScheduleTemplate.allCases.map(\.title)).count == ScheduleTemplate.allCases.count, "Vorlagentitel eindeutig")
    check(ScheduleTemplate.withBreaks.allSatisfy { $0.cycle != nil } && ScheduleTemplate.withoutBreaks.allSatisfy { $0.cycle == nil }, "Gruppen = mit/ohne cycle")
    var gentleNoCycle = ScheduleTemplate.gentle.schedules(); gentleNoCycle[0].cycle = nil
    check(ScheduleTemplate.matching(gentleNoCycle) == nil, "gleiches Fenster ohne cycle ist keine Vorlage und nicht „Sparsam“")
    var odd = ScheduleTemplate.hot.schedules(); odd[0].cycle = CirculationCycle(onS: 600, offS: 2700)
    check(ScheduleTemplate.matching(odd) == nil, "eigener Zyklus: keine Vorlage")
    check(ScheduleTemplate.recommended == .normal, "empfohlene Vorlage")
    check(CareRules.rhythmText(ScheduleTemplate.gentle.cycle!) == "Die Pumpe läuft jede Stunde 5 Minuten.", "Satz Sparsam: \(CareRules.rhythmText(ScheduleTemplate.gentle.cycle!))")
    check(CareRules.rhythmText(ScheduleTemplate.normal.cycle!) == "Die Pumpe läuft alle 90 Minuten 15 Minuten.", "Satz Normal")
    check(CareRules.rhythmText(ScheduleTemplate.hot.cycle!) == "Die Pumpe läuft jede Stunde 15 Minuten.", "Satz Heiße Tage")
    check(CareRules.rhythmText(ScheduleTemplate.seedlings.cycle!) == "Die Pumpe läuft alle 20 Minuten 5 Minuten.", "Satz Jungpflanzen")
    check(CareRules.rhythmText(CirculationCycle(onS: 90, offS: 30)) == "Die Pumpe läuft alle 2 Minuten 1 Minute 30 Sekunden.", "krumme Sekunden: \(CareRules.rhythmText(CirculationCycle(onS: 90, offS: 30)))")
    check(CareRules.rhythmText(CirculationCycle(onS: 3600, offS: 3600)) == "Die Pumpe läuft alle 2 Stunden 60 Minuten.", "Stundenrhythmus")
    check(ScheduleTemplate.normal.detail == "Die Pumpe läuft alle 90 Minuten 15 Minuten. Jeden Tag von 6 bis 21 Uhr.", "Detail Normal: \(ScheduleTemplate.normal.detail)")
    for t in ScheduleTemplate.allCases {
        check(!t.detail.isEmpty && !forbidden.contains { t.detail.contains($0) || t.title.contains($0) }, "\(t.title): Text ohne Fachbegriffe")
    }
    // „nächster Lauf“ in Alltagssprache
    func when(_ target: Date, from: Date) -> String { CareRules.whenText(target, now: from, timeZone: berlin) }
    check(when(at(0, 7, 30), from: at(0, 6, 20)) == "in 70 Minuten", "in 70 Minuten: \(when(at(0, 7, 30), from: at(0, 6, 20)))")
    check(when(at(0, 6, 10), from: at(0, 6, 9, 40)) == "gleich", "unter einer Minute: gleich")
    check(when(at(0, 18, 0), from: at(0, 12, 0)) == "heute um 18:00 Uhr", "heute um 18:00 Uhr")
    check(when(at(1, 6, 0), from: at(0, 21, 30)) == "morgen um 6:00 Uhr", "morgen um 6:00 Uhr")
    check(when(at(5, 6, 0), from: at(0, 12, 0)) == "am Samstag um 6:00 Uhr", "am Samstag")
    func circ2(on: Bool, mode: CirculationMode = .auto, reason: CirculationReason = .schedule) -> Circulation {
        Circulation(on: on, mode: mode, reason: reason, sinceUtc: Date())
    }
    check(CareRules.scheduleHint(circulation: circ2(on: false), schedules: [normal], now: at(0, 6, 20), timeZone: berlin) == "Nächster Lauf in 70 Minuten.", "Hinweis in der Pause")
    check(CareRules.scheduleHint(circulation: circ2(on: true), schedules: [normal], now: at(0, 6, 10), timeZone: berlin) == "Noch etwa 5 Minuten.", "Hinweis beim Lauf: \(CareRules.scheduleHint(circulation: circ2(on: true), schedules: [normal], now: at(0, 6, 10), timeZone: berlin) ?? "-")")
    check(CareRules.scheduleHint(circulation: circ2(on: true), schedules: [plain], now: at(0, 12, 0), timeZone: berlin) == nil, "Dauerlauf: kein Zusatz")
    check(CareRules.scheduleHint(circulation: circ2(on: false, mode: .off, reason: .manual), schedules: [normal], now: at(0, 6, 20), timeZone: berlin) == nil, "von Hand aus: kein Zusatz")
    check(CareRules.scheduleHint(circulation: circ2(on: false), schedules: [], now: at(0, 6, 20), timeZone: berlin) == nil, "ohne Zeitplan: kein Zusatz")

    // Mock folgt dem Zyklus nach seiner Uhr (API v1.1); ungültige Zyklen → 422
    let cycleClock = TestClock(at(0, 6, 0, 10))
    let cycleMock = MockDeviceClient(clock: { cycleClock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
    let cycleSettings = try! await cycleMock.settings()
    var cyclePatch = SettingsPatch(settingsRev: cycleSettings.settingsRev)
    try! cyclePatch.replaceCirculationSchedules(ScheduleTemplate.seedlings.schedules())   // 06-22, 5 min an, 15 min aus
    _ = try! await cycleMock.updateSettings(cyclePatch)
    func pumpOn() async -> Bool { (try! await cycleMock.state()).actuators.circulation.on }
    let p1 = await pumpOn(); check(p1, "Mock 06:00:10: Zyklus an")
    cycleClock.advance(4 * 60 + 40)    // 06:04:50
    let p2 = await pumpOn(); check(p2, "Mock 06:04:50: noch an")
    cycleClock.advance(20)             // 06:05:10
    let p3 = await pumpOn(); check(!p3, "Mock 06:05:10: Pause")
    cycleClock.advance(15 * 60)        // 06:20:10
    let p4 = await pumpOn(); check(p4, "Mock 06:20:10: nächster Lauf")
    var badPatch = SettingsPatch(settingsRev: (try! await cycleMock.settings()).settingsRev)
    var badRow = ScheduleTemplate.seedlings.schedules(); badRow[0].cycle = CirculationCycle(onS: 0, offS: 900)
    try! badPatch.replaceCirculationSchedules(badRow)
    do { _ = try await cycleMock.updateSettings(badPatch); check(false, "on_s = 0 muss mit 422 abgelehnt werden") }
    catch let e as DeviceError { check(e.code == "validation_failed", "on_s = 0: validation_failed (war \(e.code ?? "-"))") }
    catch { check(false, "unerwarteter Fehler \(error)") }

    // 6. ControlModel: Zeitplan-Vorlage und Schalter „Automatisch düngen“ gegen den Mock
    let clock = TestClock()
    let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
    let app = AppState(client: mock)
    let model = ControlModel(app: app, maxAttempts: 2)

    await model.setAutoDosing(enabled: true)
    check(model.feedback?.kind == .failure && model.feedback?.text.contains("noch nicht geladen") == true, "Schalter ohne Einstellungen: freundliche Meldung")
    await model.applyTemplate(.night)
    check(model.feedback?.kind == .failure && model.feedback?.text.contains("noch nicht geladen") == true, "Vorlage ohne Einstellungen")

    await app.loadInitialData()
    let revBefore = app.settings?.settingsRev ?? -1
    await model.applyTemplate(.night)
    check(model.feedback == nil, "E4 Vorlage Nacht gespeichert: keine Erfolgskarte (\(model.feedback?.text ?? "-"))")
    check(ScheduleTemplate.matching(app.settings?.schedules.circulation ?? []) == .night, "Zeitplan am Gerät = Nacht")
    check((app.settings?.settingsRev ?? 0) == revBefore + 1, "Revision erhöht")
    check(app.settings?.schedules.dosing == base.schedules.dosing, "Dosierzeitpläne unberührt")

    await mock.setFault(.revConflict, enabled: true)
    await model.applyTemplate(.always)
    check(model.feedback == nil && ScheduleTemplate.matching(app.settings?.schedules.circulation ?? []) == .always,
          "Vorlage nach rev_conflict: einmal wiederholt (\(model.feedback?.text ?? "-"))")

    // 7. Schalter „Automatisch düngen“ am Demo-Mock der App (Karte sichtbar, zunächst aus)
    let demoClock = TestClock()
    let demo = MockDeviceClient(clock: { demoClock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60), autoDosingDemo: true)
    let demoApp = AppState(client: demo)
    let demoModel = ControlModel(app: demoApp, maxAttempts: 2)
    await demoApp.loadInitialData()
    check(demoApp.settings?.autoDosing?.enabled == false, "Demo: Auto-Düngung vorhanden, aber aus")
    check(demoApp.state?.autoDosing?.state == AutoDosingPhase.off, "Demo: Zustand off")
    let targetBefore = demoApp.settings?.autoDosing?.targetEcMsCm
    let demoRev = demoApp.settings?.settingsRev ?? -1
    await demoModel.setAutoDosing(enabled: true)
    check(demoModel.feedback == nil && demoApp.settings?.autoDosing?.enabled == true, "E4 einschalten: keine Erfolgskarte, Schalter zeigt es (\(demoModel.feedback?.text ?? "-"))")
    check(demoApp.settings?.autoDosing?.enabled == true, "Schalter am Gerät an")
    check(demoApp.settings?.autoDosing?.targetEcMsCm == targetBefore && targetBefore != nil, "Ziel bleibt unberührt (Merge-Patch)")
    check((demoApp.settings?.settingsRev ?? 0) == demoRev + 1, "Revision erhöht")
    demoClock.advance(5)
    await demoApp.loadInitialData()
    check(demoApp.state?.autoDosing?.state != AutoDosingPhase.off, "an: Zustand nicht mehr off (\(String(describing: demoApp.state?.autoDosing?.state)))")
    await demo.setFault(.forcedBlock(.tankEmpty), enabled: true)
    demoClock.advance(5)
    await demoApp.loadInitialData()
    check(demoApp.state?.autoDosing?.state == AutoDosingPhase.blocked && demoApp.state?.autoDosing?.reason == .tankEmpty, "erzwungene Sperre sichtbar")
    await demo.setFault(.revConflict, enabled: true)
    await demoModel.setAutoDosing(enabled: false)
    check(demoModel.feedback == nil && demoApp.settings?.autoDosing?.enabled == false, "ausschalten nach rev_conflict: einmal wiederholt (\(demoModel.feedback?.text ?? "-"))")
    demoClock.advance(5)
    await demoApp.loadInitialData()
    check(demoApp.state?.autoDosing?.state == AutoDosingPhase.off, "aus: Zustand off, auch bei erzwungener Sperre")
}

struct EventsFixture: Decodable { var events: [DeviceEvent] }

await run()
print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
