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
        check(a.primary.map { !a.more.contains($0) } ?? true, "Wasser \(mode): Hauptknopf nicht doppelt im Menü")
        check(Set([a.primary].compactMap(\.self) + a.more).count == (mode == .unknown ? 3 : 2), "Wasser \(mode): alle nötigen Aktionen erreichbar")
    }
    check(CareRules.waterActions(for: .auto) == WaterActions(primary: .off, more: [.on]), "E3 Zeitplanbetrieb: Hauptknopf „Pause“, Dauerbetrieb im Menü")
    check(CareRules.waterActions(for: .on) == WaterActions(primary: .off, more: [.auto]), "E3 Dauerbetrieb: Hauptknopf „Pause“, Zeitplan im Menü")
    check(CareRules.waterActions(for: .off) == WaterActions(primary: .auto, more: [.on]), "E3 pausiert: Hauptknopf „Weiter“ (zurück zum Zeitplan)")
    check(CareRules.waterActions(for: .auto, running: false) == WaterActions(primary: .on, more: []), "E4 Zeitplanpause: Hauptknopf „Jetzt einschalten“, kein Menü")
    check(CareRules.waterActions(for: .failsafe) == WaterActions(primary: nil, more: [.on, .off]), "Notprogramm: kein Knopf „Zurück zum Zeitplan“, der nichts bewirkt")

    // C49: Tagesband (Plan nach Uhrzeit, keine Messung)
    let utc = TimeZone(identifier: "UTC")!
    let wed = Date(timeIntervalSince1970: 1_798_027_200)   // Mittwoch, 2026-12-23, 12 Uhr UTC
    func row(_ a: String, _ b: String, _ days: [Weekday] = Weekday.week, on: Int? = nil, off: Int = 0) -> CirculationSchedule {
        var r = ScheduleTemplate.always.schedules()[0]
        r.startLocal = a; r.endLocal = b; r.days = days; r.cycle = on.map { CirculationCycle(onS: $0, offS: off) }
        return r
    }
    func runs(_ rows: [CirculationSchedule]) -> [ClosedRange<Double>] { CirculationPlan.dayRuns(rows, on: wed, timeZone: utc) }
    check(CirculationPlan.dayFraction(wed, timeZone: utc) == 0.5, "Tagesband: Mittag liegt in der Mitte")
    check(runs([row("06:00", "18:00")]) == [0.25...0.75], "Tagesband: ein Fenster")
    check(runs([row("18:00", "06:00")]) == [0...0.25, 0.75...1], "Tagesband: über Mitternacht zwei Stücke")
    check(runs([row("18:00", "06:00", [.tue])]) == [0...0.25], "Tagesband: Rest vom Vortag")
    check(runs([row("06:00", "18:00", [.thu])]).isEmpty && runs([]).isEmpty, "Tagesband: heute kein Lauf")
    check(runs([row("06:00", "08:00", on: 900, off: 2700)]).count == 2, "Tagesband: zwei Läufe im Rhythmus 15/45")
    check(runs([row("06:00", "12:00"), row("09:00", "18:00")]) == [0.25...0.75], "Tagesband: Überlappung zusammengefasst")
    // Gegenprobe über alle Vorlagen: Das Band sagt zu jeder Minute dasselbe wie die Planung selbst.
    for t in ScheduleTemplate.allCases {
        let rows = t.schedules(), band = runs(rows), midnight = wed.addingTimeInterval(-43_200)
        let same = stride(from: 30.0, to: 86_400, by: 60).allSatisfy { s in
            band.contains { $0.contains(s / 86_400) } == CirculationPlan.wantsPump(rows, at: midnight.addingTimeInterval(s), timeZone: utc)
        }
        check(same, "Tagesband \(t.title): stimmt mit wantsPump überein")
    }
    // C49: „Läuft von selbst“ nur, wenn es stimmt
    func c(_ on: Bool, _ m: CirculationMode, _ r: CirculationReason) -> Circulation { Circulation(on: on, mode: m, reason: r, sinceUtc: wed) }
    check(CareRules.runsItself(circulation: c(true, .auto, .schedule), overall: .good, data: .current)
          && CareRules.runsItself(circulation: c(false, .auto, .schedule), overall: .settling, data: .current), "Läuft von selbst")
    check(![HomeLevel.notice, .action, .unknown].contains { CareRules.runsItself(circulation: c(true, .auto, .schedule), overall: $0, data: .current) },
          "nicht „von selbst“, wenn etwas zu tun ist")
    check(!CareRules.runsItself(circulation: c(false, .off, .manual), overall: .good, data: .current)
          && !CareRules.runsItself(circulation: c(true, .failsafe, .failsafe), overall: .good, data: .current)
          && !CareRules.runsItself(circulation: c(false, .auto, .dryRunProtection), overall: .good, data: .current), "nicht „von selbst“: Pause, Notprogramm, leerer Tank")
    // C60: ein Satz je Karte; nie leer, ohne frische Daten nie gut, Sperren mit vollem Grund
    let plan = ScheduleTemplate.normal.schedules()
    func water(_ c: Circulation, _ rows: [CirculationSchedule] = plan, unclear: Bool = false, calm: Bool = false, data: DataStatus = .current) -> CareLine {
        CareRules.waterLine(circulation: c, schedules: rows, levelUnclear: unclear, calm: calm, data: data, receivedAt: wed, now: wed, timeZone: utc)
    }
    let states = [c(true, .auto, .schedule), c(false, .auto, .schedule), c(false, .off, .manual), c(true, .on, .manual), c(true, .failsafe, .failsafe),
                  c(false, .failsafe, .failsafe), c(false, .auto, .dryRunProtection), c(false, .off, .dryRunProtection), c(true, .auto, .dosing), c(false, .unknown, .manual)]
    for circulation in states {
        let fresh = water(circulation)
        check(fresh.rest.hasPrefix(" · ") && fresh.rest.count > 3 && !fresh.word.isEmpty, "Wasser nie leer: \(circulation.mode) \(circulation.reason)")
        for data in DataStatus.allCases where data != .current {
            let old = water(circulation, data: data)
            check(old.level != .good && old.word == "Zuletzt: \(fresh.word)", "Wasser \(data): nie gut, als alter Stand erkennbar")
            check(![.action, .notice].contains(fresh.level) || (old.level == fresh.level && old.rest == fresh.rest), "Wasser \(data): Warnung behält Stufe und Grund")
            check([.action, .notice].contains(fresh.level) || old.rest == " · Stand von gerade eben", "Wasser \(data): Alter des Stands")
            check(CareRules.planLine(circulation: circulation, schedules: plan, data: data).level != .good, "Zeitplan \(data): nie gut")
        }
    }
    let always = ScheduleTemplate.always.schedules()
    check(water(c(true, .auto, .schedule), always, calm: true) == CareLine(.good, "Läuft", "du musst nichts tun"), "Wasser im Zeitplan")
    check(!water(c(true, .auto, .schedule), always).rest.contains("nichts tun"), "etwas anderes offen: kein „nichts tun“")
    check(water(c(false, .auto, .schedule), []) == CareLine(.notice, "Steht", "kein Zeitplan aktiv"), "ohne Zeitplan: gelb statt gut")
    check(!water(c(true, .auto, .dosing), []).rest.contains("Zeitplan"), "Düngen ohne Zeitplan: kein Zeitplan versprochen")
    check(water(c(true, .unknown, .manual)).level == .unknown, "unbekannter Modus: kein Urteil")
    check(water(Circulation(on: false, mode: .off, reason: .manual, sinceUtc: wed, remainingS: 3600)) == CareLine(.notice, "Pausiert", "noch etwa 1 Stunde"), "Wasser pausiert: Restzeit")
    let dryLine = water(c(false, .auto, .dryRunProtection)), unclearLine = water(c(false, .auto, .dryRunProtection), unclear: true)
    check(dryLine.word == "Wasser nachfüllen" && dryLine.rest.contains("trocken läuft") && dryLine.level == .action, "Tank leer: Handlung und Grund")
    check(unclearLine.word == "Wasserstand unklar" && unclearLine.rest.contains("Pumpe ist aus") && !unclearLine.rest.contains("nachfüllen"), "unklar ist nicht leer")
    for on in [true, false] {
        let f = water(c(on, .failsafe, .failsafe))
        check(f.level == .action && f.rest.contains(CareRules.failsafeDetail) && f.rest.contains(on ? "läuft gerade" : "macht gerade Pause"), "Notprogramm on=\(on)")
    }
    // Zeitplan: ruht er, sagt die Karte das
    func planned(_ c: Circulation, _ rows: [CirculationSchedule]? = plan) -> CareLine { CareRules.planLine(circulation: c, schedules: rows, data: .current) }
    check(planned(c(true, .auto, .schedule)) == CareLine(.good, "Normal", "alle 90 Minuten für 15 Minuten"), "Zeitplan Normal")
    check(planned(c(true, .auto, .dosing)).word == "Normal", "Düngen hebt den Zeitplan nicht auf")
    for rest in [c(false, .off, .manual), c(true, .on, .manual), c(true, .failsafe, .failsafe), c(false, .auto, .dryRunProtection)] {
        check(planned(rest) == CareLine(.unknown, "Ruht gerade", "danach wieder „Normal“"), "Zeitplan ruht: \(rest.mode) \(rest.reason)")
    }
    check(planned(c(false, .auto, .schedule), []).level == .notice && planned(c(false, .auto, .schedule), nil).level == .unknown, "kein Zeitplan ist gelb, nicht geladen ist grau")
    check(planned(c(true, .auto, .schedule), [row("06:30", "18:00")]) == CareLine(.good, "Eigener", "von 6:30 bis 18 Uhr"), "eigener Zeitplan")
    for t in ScheduleTemplate.allCases { check(planned(c(true, .auto, .schedule), t.schedules()).word == t.title, "Zeitplan \(t.title)") }
    // Tagesband: Beschriftung aus dem Plan, nicht aus dem letzten Lauf
    check(CareRules.bandMarks(plan) == [BandMark(at: 0.25, hour: "6"), BandMark(at: 0.875, hour: "21")], "Band Normal: 6 bis 21 Uhr")
    let wholeDay = [BandMark(at: 0, hour: "0"), BandMark(at: 1, hour: "24")]
    check([always, [], [row("22:00", "06:00")], [row("06:00", "08:00"), row("10:00", "12:00")]].allSatisfy { CareRules.bandMarks($0) == wholeDay }, "Band: sonst der ganze Tag")
    // Düngen
    func dosing(_ state: AutoDosingPhase, _ reason: AutoDosingBlockReason? = nil, _ change: (inout DeviceSettings) -> Void = { _ in }, data: DataStatus = .current, calm: Bool = true) -> CareLine {
        var s = base
        s.autoDosing = AutoDosingSettings(enabled: true, targetEcMsCm: 1.2, bandMsCm: 0.2, doseMl: 1, mixWaitS: 600, maxDosesPerHour: 2, maxMlPerDay: 10)
        change(&s)
        return AutoDosingRules.line(AutoDosingState(state: state, reason: reason, nextCheckUtc: nil, lastDoseUtc: nil, dosedTodayMl: 2), settings: s, calm: calm, data: data, now: wed, timeZone: utc)
    }
    check(dosing(.idle) == CareLine(.good, "Nährstoffe passen", "du musst nichts tun") && !dosing(.idle, calm: false).rest.contains("nichts tun"), "Düngen gut")
    check(dosing(.idle, nil, { $0.autoDosing?.enabled = false; $0.schedules.dosing = [] }) == CareLine(.unknown, "Aus", "du düngst selbst"), "Düngen aus: grau")
    // C63: Ein Dosierplan düngt auch ohne die Automatik. `wed` ist ein Mittwoch.
    func doseRow(_ time: String, _ days: [Weekday] = Weekday.week, on: Bool = true) -> DosingSchedule {
        DosingSchedule(id: "d-\(time)", enabled: on, days: days, timeLocal: time, volumeMl: 2)
    }
    let midnight = CirculationPlan.calendar(utc).startOfDay(for: wed)
    func next(_ rows: [DosingSchedule], from seconds: Double) -> Double? {
        CirculationPlan.nextDose(rows, after: midnight.addingTimeInterval(seconds), timeZone: utc)?.timeIntervalSince(midnight)
    }
    check(next([doseRow("08:00")], from: 7 * 3600) == 8 * 3600 && next([doseRow("08:00")], from: 8 * 3600) == 32 * 3600, "nächste Gabe: heute, danach morgen")
    check(next([doseRow("08:00"), doseRow("07:30")], from: 0) == 7.5 * 3600, "nächste Gabe: die früheste zählt")
    check(next([doseRow("08:00", [.mon])], from: 0) == (5 * 24 + 8) * 3600 && next([doseRow("08:00", [.wed])], from: 9 * 3600) == (7 * 24 + 8) * 3600, "nächste Gabe: nur an gewählten Tagen, auch in einer Woche")
    check(next([doseRow("08:00", on: false)], from: 0) == nil && next([], from: 0) == nil, "kein aktiver Eintrag: keine Gabe")
    let byPlan = dosing(.off, nil, { $0.autoDosing?.enabled = false; $0.schedules.dosing = [doseRow("08:00")] })
    check(byPlan.level == .good && byPlan.word == "Nach Zeitplan" && byPlan.rest.contains("wieder ") && (byPlan.word + byPlan.rest).count <= 46 && !byPlan.rest.contains("selbst"), "Dosierplan: \(byPlan)")
    check(dosing(.off, nil, { $0.autoDosing = nil; $0.schedules.dosing = [doseRow("08:00")] }).word == "Nach Zeitplan", "Dosierplan auch bei älterem Gerät")
    check(dosing(.off, nil, { $0.autoDosing?.enabled = false; $0.schedules.dosing = [doseRow("08:00")] }, data: .offline).level != .good, "Dosierplan ohne Verbindung: nie gut")
    check(dosing(.idle, nil, { $0.schedules.dosing = [doseRow("08:00")] }).word == "Nährstoffe passen", "Automatik an: ihr Zustand geht vor")
    check(dosing(.off, nil, { $0.autoDosing = AutoDosingSettings(enabled: true) }).level == .notice, "ohne Zielwerte: gelb")
    check(dosing(.idle, nil, { $0.autoDosing = nil; $0.schedules.dosing = [] }).word == "Nicht verfügbar" && AutoDosingRules.line(nil, settings: nil, calm: true, data: .current, now: wed, timeZone: utc).level == .unknown, "Düngen: altes Gerät, nicht geladen")
    check(dosing(.idle, data: .offline) == CareLine(.unknown, "Zuletzt: Nährstoffe passen"), "Düngen ohne Verbindung: nie gut")
    for reason in AutoDosingBlockReason.allCases {
        let l = dosing(.blocked, reason), full = AutoDosingRules.blocked(reason)
        check(l.level == full.level && !l.word.isEmpty, "Sperre \(reason): gleiche Stufe wie überall")
        check(reason == .pumpOff || l.rest == (full.detail.map { " · " + $0 } ?? ""), "Sperre \(reason): Handlung vollständig")
    }
    // Ein Tipp auf Pause oder Weiter darf nichts verschieben: alle Sätze dazwischen passen in eine Zeile (gerechnet: höchstens 46 Zeichen).
    // Läuft die Düngerpumpe, sagt die Karte das, egal wer die Dosis auslöste; alter Stand nie grün (C04).
    check(AutoDosingRules.line(nil, settings: nil, calm: true, dosing: true, data: .current, now: wed, timeZone: utc) == CareLine(.good, "Dünger wird gegeben"), "Düngen läuft")
    check(AutoDosingRules.line(nil, settings: nil, calm: true, dosing: true, data: .offline, now: wed, timeZone: utc).level != .good, "Düngen läuft, alter Stand")
    let tapped = CareRules.reservedWater + AutoDosingRules.reservedLines + ScheduleTemplate.allCases.flatMap { CareRules.reservedPlan($0.schedules()) }
    check(tapped.allSatisfy { ($0.word + $0.rest).count <= 46 }, "Sätze nach einem Tipp bleiben kurz: \(tapped.map { ($0.word + $0.rest).count })")
    for mode in [CirculationMode.auto, .on, .off, .unknown] {
        let a = CareRules.waterActions(for: mode, running: false, blocked: true)
        check(a.primary == nil && !a.more.contains(.on), "Trockenlaufschutz \(mode): „Was tun?“ statt gesperrtem Knopf, kein Einschalten")
    }
    var shifted = ScheduleTemplate.always.schedules(); shifted[0].startLocal = "07:00"
    check(ScheduleTemplate.matching(shifted) == nil, "eigene Zeit: keine Vorlage")
    var off = ScheduleTemplate.always.schedules(); off[0].enabled = false
    check(ScheduleTemplate.matching(off) == nil, "abgeschaltete Zeile: keine Vorlage")
    var partial = ScheduleTemplate.always.schedules(); partial[0].days = [.mon, .tue]
    check(ScheduleTemplate.matching(partial) == nil, "nur einige Wochentage: keine Vorlage")
    check(ScheduleTemplate.matching(ScheduleTemplate.always.schedules() + ScheduleTemplate.hot.schedules()) == nil, "zwei Zeilen: keine Vorlage")
    let patchData = try! APICoding.encoder().encode({ () -> SettingsPatch in
        var p = SettingsPatch(settingsRev: 7)
        try! p.replaceCirculationSchedules(ScheduleTemplate.hot.schedules())
        return p
    }())
    let patchText = String(decoding: patchData, as: UTF8.self)
    check(patchText.contains("\"settings_rev\":7") && patchText.contains("\"start_local\":\"06:00\"") && patchText.contains("\"circulation\""),
          "Patch enthält Revision und Zeitplan: \(patchText)")

    // 3. Statustexte
    func circ(on: Bool, _ mode: CirculationMode, _ reason: CirculationReason) -> Circulation {
        Circulation(on: on, mode: mode, reason: reason, sinceUtc: Date())
    }
    let onBreak = water(c(false, .auto, .schedule)), held = water(c(false, .off, .manual)), permanent = water(c(true, .on, .manual))
    check(onBreak.level == .good && onBreak.word == "Macht Pause", "Zeitplanpause: gut (\(onBreak.word)\(onBreak.rest))")
    check(held.level == .notice && held.word == "Pausiert" && held.rest.contains("endet von selbst"), "von Hand aus: Hinweis, auch ohne Restzeit")
    check(permanent.level != .unknown && permanent.rest.count > 3 && permanent != water(c(true, .auto, .schedule)), "von Hand an: eigener Satz (\(permanent.word)\(permanent.rest))")
    // C06: ehrliche Anzeigen
    let dryPause = water(c(false, .off, .dryRunProtection))
    check(dryPause.rest.contains("Pause eingestellt") && !dryPause.rest.contains("startet sie wieder"), "Tank leer in der Pause: kein Startversprechen")
    let paused = Circulation(on: false, mode: .off, reason: .manual, sinceUtc: Date(), remainingS: 3600)
    let received = Date()
    check(CareRules.pauseRemaining(paused, receivedAt: received, now: received.addingTimeInterval(600)) == 3000, "Restzeit zählt ab Empfang")
    check(CareRules.pauseRemaining(paused, receivedAt: nil, now: received) == nil, "ohne Empfangszeit keine Restzeit")
    check(CareRules.pauseRemaining(circ(on: false, .off, .manual), receivedAt: received, now: received) == nil, "ohne remaining_s keine Restzeit")
    check(CareRules.pauseText(3600) == "1 Stunde", "Restzeit 1 h")
    check(CareRules.pauseText(3901) == "1 Stunde 6 Minuten", "Restzeit wird aufgerundet")
    check(CareRules.pauseText(14400) == "4 Stunden", "Restzeit 4 h")
    let wanted = AutoDosingSettings(enabled: true)
    check(AutoDosingRules.setupNotice(wanted)?.title.contains("nicht eingerichtet") == true, "Automatik ohne Werte: noch nicht eingerichtet")
    check(!AutoDosingRules.purposeText(wanted).contains("düngt von selbst") && !AutoDosingRules.purposeText(nil).contains("düngt von selbst"), "Automatik ohne Werte verspricht nichts")
    let complete = AutoDosingSettings(enabled: true, targetEcMsCm: 1.2, bandMsCm: 0.2, doseMl: 1, mixWaitS: 600, maxDosesPerHour: 2, maxMlPerDay: 10)
    check(AutoDosingRules.setupNotice(complete) == nil && AutoDosingRules.purposeText(complete).contains("düngt von selbst"), "Automatik mit Werten: eingerichtet")
    check(CareRules.switchOnBlocked(circ(on: false, .auto, .dryRunProtection)) && !CareRules.switchOnBlocked(circ(on: false, .auto, .schedule)), "Einschalten beim Trockenlaufschutz gesperrt")
    let failsafeMessage = MessageRules.presentation(for: DeviceEvent(tUtc: Date(), type: "failsafe_entered", data: [:]))
    check(!(failsafeMessage.title + (failsafeMessage.detail ?? "")).contains("angehalten"), "Meldung Sicherheitsmodus: \(failsafeMessage.detail ?? "-")")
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
    let none = Threshold(min: nil, max: nil)
    check(SimpleHistoryRules.metrics == [.ecMsCm, .waterTempC] && SimpleHistoryRules.ranges == [.day, .week, .month], "zwei Diagramme, 1/7/30 Tage")
    check(SimpleHistoryRules.rangeTitle(.day) == "1 Tag" && SimpleHistoryRules.rangeTitle(.week) == "7 Tage" && SimpleHistoryRules.rangeTitle(.month) == "30 Tage", "Zeitraumtitel")
    check(SimpleHistoryRules.title(for: .ecMsCm) == "Nährstoffe" && SimpleHistoryRules.title(for: .waterTempC) == "Wassertemperatur", "Kurventitel ohne Fachbegriffe")
    check(SimpleHistoryRules.comfortRange(none) == nil && SimpleHistoryRules.comfortRange(nil) == nil, "ohne Grenzwerte kein Band")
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
    // C66: Die Suche hört beim ersten Treffer einer Zeile auf, muss aber über alle Zeilen den frühesten finden.
    var early = plain; early.startLocal = "08:00"; early.endLocal = "09:00"
    for rows in [[weekend, plain, early], [early, plain, weekend]] {
        check(CirculationPlan.nextRun(rows, after: at(0, 7, 0), timeZone: berlin) == at(0, 8, 0), "mehrere Zeilen: der früheste, egal in welcher Reihenfolge")
    }
    var night = plain; night.startLocal = "22:00"; night.endLocal = "02:00"; night.cycle = CirculationCycle(onS: 900, offS: 2700)
    check(CirculationPlan.nextRun([night], after: at(1, 0, 30), timeZone: berlin) == at(1, 1, 0), "nach Mitternacht: Lauf aus dem Fenster von gestern")
    // Lord-Howe-Insel, 3.10.2027: 2:00 bis 2:30 Uhr gibt es nicht, der Kalender weicht auf den Folgetag aus. Richtig ist 02:58:15 Ortszeit.
    let gapRow = CirculationSchedule(id: "g", enabled: true, days: Weekday.week, startLocal: "12:14", endLocal: "09:40", cycle: CirculationCycle(onS: 1965, offS: 0))
    check(CirculationPlan.nextRun([gapRow], after: Date(timeIntervalSince1970: 1_822_492_610), timeZone: TimeZone(identifier: "Australia/Lord_Howe")!)
          == Date(timeIntervalSince1970: 1_822_492_695), "Zeitumstellung: ausgewichene Uhrzeit beendet die Suche nicht")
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
    check(CareRules.scheduleHint(circulation: circ2(on: false), schedules: [normal], now: at(0, 6, 20), timeZone: berlin) == "weiter in 70 Minuten", "Hinweis in der Pause")
    check(CareRules.scheduleHint(circulation: circ2(on: true), schedules: [normal], now: at(0, 6, 10), timeZone: berlin) == "noch etwa 5 Minuten", "Hinweis beim Lauf: \(CareRules.scheduleHint(circulation: circ2(on: true), schedules: [normal], now: at(0, 6, 10), timeZone: berlin) ?? "-")")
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
    await model.applyTemplate(.hot)
    check(model.feedback?.kind == .failure && model.feedback?.text.contains("noch nicht geladen") == true, "Vorlage ohne Einstellungen")

    await app.loadInitialData()
    let revBefore = app.settings?.settingsRev ?? -1
    await model.applyTemplate(.hot)
    check(model.feedback == nil, "E4 Vorlage gespeichert: keine Erfolgskarte (\(model.feedback?.text ?? "-"))")
    check(ScheduleTemplate.matching(app.settings?.schedules.circulation ?? []) == .hot, "Zeitplan am Gerät = Heiße Tage")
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
