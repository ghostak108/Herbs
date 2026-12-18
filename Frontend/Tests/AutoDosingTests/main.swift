import Foundation

// Test der automatischen Düngung (API v1.2): AutoDosingPlan (reine Regel), Regelkreis im Mock, AutoDosingRules (Klartext).
// Aufruf: run-autodosing-tests.sh. Alle Zahlen sind Platzhalter des Mocks (`MockAutoDosingPlaceholders`), keine Messwerte.

var failures = 0
var checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String) { checks += 1; if !c() { failures += 1; print("  FEHLER: \(m)") } }
/// Wie `check`, aber ohne Autoclosure: erlaubt `await` im Ausdruck.
func acheck(_ c: Bool, _ m: String) { check(c, m) }

let dir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Frontend/Fixtures")
func load<T: Decodable>(_ type: T.Type, _ file: String) -> T {
    try! APICoding.decoder().decode(T.self, from: Data(contentsOf: dir.appendingPathComponent(file)))
}

nonisolated final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now: Date
    init(_ start: Date) { now = start }
    func read() -> Date { lock.lock(); defer { lock.unlock() }; return now }
    func advance(_ s: TimeInterval) { lock.lock(); now = now.addingTimeInterval(s); lock.unlock() }
}

let berlin = TimeZone(identifier: "Europe/Berlin")!
var cal = Calendar(identifier: .gregorian)
cal.timeZone = berlin
func at(_ h: Int, _ m: Int, _ s: Int = 0) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: h, minute: m, second: s))!
}

let baseSettings = load(DeviceSettings.self, "rest/settings.json")
let placeholders = MockAutoDosingPlaceholders.settings

@MainActor
func run() async {
    // 1. Regel (reine Funktion)
    func input(_ edit: (inout AutoDosingInput) -> Void = { _ in }) -> AutoDosingInput {
        var i = AutoDosingInput(
            now: at(10, 0), settings: placeholders, phGuard: MockAutoDosingPlaceholders.phGuard,
            dosing: baseSettings.dosing, hardLimits: baseSettings.hardLimits,
            ec: 1.5, ecStatus: .ok, ph: 6.0, phStatus: .ok, tankEmpty: false, pumpOn: true, calibrated: true,
            criticalAlarm: false, jobRunning: false, lastDoseEnd: nil, lastAutoDoseEnd: nil,
            dosesLastHour: 0, dosedLastHourMl: 0, dosedTodayMl: 0)
        edit(&i)
        return i
    }
    func plan(_ edit: (inout AutoDosingInput) -> Void = { _ in }) -> AutoDosingDecision { AutoDosingPlan.evaluate(input(edit)) }

    check(plan().state == .dosing && plan().doseMl == 1.0, "EC unter Ziel minus Band: eine Portion")
    check(plan { $0.ec = 1.7 }.state == .idle, "genau am unteren Bandrand: nichts zu tun")
    check(plan { $0.ec = 2.4 }.state == .idle, "über dem Ziel: nichts zu tun")
    check(plan { $0.settings.doseMl = 8 }.doseMl == 5.0, "Portion durch dosing.max_single_ml begrenzt")
    check(plan { $0.settings.doseMl = 8; $0.hardLimits.maxSingleMl = 3 }.doseMl == 3.0, "Portion durch hard_limits begrenzt")
    check(plan { $0.settings.enabled = false }.state == .off, "Schalter aus: off")
    check(plan { $0.settings.mixWaitS = nil }.state == .off, "Parameter unvollständig: off, keine Dosis")
    check(plan { $0.settings.enabled = false; $0.tankEmpty = true }.state == .off, "aus schlägt Sperre (kein Lärm bei ausgeschaltet)")

    func reason(_ edit: (inout AutoDosingInput) -> Void) -> AutoDosingBlockReason? {
        let d = plan(edit)
        return d.state == .blocked && d.doseMl == nil ? d.reason : nil
    }
    check(reason { $0.ecStatus = .error } == .sensorError, "EC-Sensor Fehler")
    check(reason { $0.ecStatus = .missing; $0.ec = nil } == .sensorError, "EC-Sensor fehlt")
    check(reason { $0.phStatus = .error } == .sensorError, "pH-Sensor Fehler bei gesetzter pH-Grenze")
    check(plan { $0.phStatus = .error; $0.phGuard = nil }.state == .dosing, "pH-Fehler ohne pH-Grenze: keine Sperre")
    check(plan { $0.phStatus = .notInstalled; $0.ph = nil }.state == .dosing, "pH nicht verbaut: pH-Grenze wirkt nicht")
    check(reason { $0.ecStatus = .stale } == .staleValue, "EC veraltet")
    check(reason { $0.phStatus = .stale } == .staleValue, "pH veraltet")
    check(reason { $0.ec = nil } == .outOfRange, "EC fehlt trotz Status ok")
    check(reason { $0.ec = -0.1 } == .outOfRange, "EC negativ")
    check(reason { $0.ec = .nan } == .outOfRange, "EC nicht endlich")
    check(reason { $0.ph = 4.9 } == .phOutOfRange && reason { $0.ph = 7.1 } == .phOutOfRange, "pH unter/über Grenze")
    check(plan { $0.ph = 5.0 }.state == .dosing && plan { $0.ph = 7.0 }.state == .dosing, "pH genau auf der Grenze erlaubt")
    check(reason { $0.criticalAlarm = true } == .alarmActive, "kritischer Alarm")
    check(reason { $0.tankEmpty = true } == .tankEmpty, "Tank leer")
    check(reason { $0.pumpOn = false } == .pumpOff, "Umwälzpumpe steht")
    check(plan { $0.pumpOn = false; $0.dosing.requireCirculation = false }.state == .dosing, "Pumpe egal, wenn require_circulation aus")
    check(reason { $0.calibrated = false } == .notCalibrated, "nicht eingemessen")
    check(reason { $0.ecStatus = .error; $0.tankEmpty = true; $0.pumpOn = false } == .sensorError, "Reihenfolge: Sensor vor Tank vor Pumpe")
    check(reason { $0.tankEmpty = true; $0.pumpOn = false } == .tankEmpty, "Reihenfolge: Tank vor Pumpe")
    check(reason { $0.ec = 2.0; $0.tankEmpty = true } == .tankEmpty, "Sperre gilt auch im Zielbereich")

    let running = plan { $0.jobRunning = true }
    check(running.state == .dosing && running.doseMl == nil, "laufende Dosis: Zustand dosing, keine zweite")
    let waiting = plan { $0.lastAutoDoseEnd = at(9, 59) }
    check(waiting.state == .waitingMix && waiting.nextCheck == at(10, 1) && waiting.doseMl == nil, "Mischzeit: waiting_mix bis zum Ende")
    check(plan { $0.lastAutoDoseEnd = at(9, 58) }.state == .dosing, "Mischzeit vorbei: nächste Portion")
    check(plan { $0.lastAutoDoseEnd = at(9, 59); $0.ec = 2.0 }.state == .waitingMix, "Mischzeit läuft auch im Zielbereich weiter")

    check(reason { $0.dosesLastHour = 6 } == .rateLimit, "max_doses_per_hour")
    check(reason { $0.dosedLastHourMl = 14.5 } == .rateLimit, "Stundenmenge (dosing.max_per_hour_ml)")
    check(plan { $0.dosedLastHourMl = 14.0 }.state == .dosing, "Stundenmenge knapp erlaubt")
    check(reason { $0.dosing.maxPerHourMl = 40; $0.dosedLastHourMl = 29.5 } == .rateLimit, "Stundenmenge: hard_limits gewinnen")
    check(reason { $0.lastDoseEnd = at(9, 59, 30) } == .rateLimit, "Mindestabstand (min_interval_s)")
    check(reason { $0.dosedTodayMl = 19.5 } == .dailyLimit, "Tagesmenge")
    check(plan { $0.dosedTodayMl = 19.0 }.state == .dosing, "Tagesmenge knapp erlaubt")
    check(plan { $0.ec = 2.0; $0.dosesLastHour = 6; $0.dosedTodayMl = 99 }.state == .idle, "Grenzen sperren nicht, wenn nichts zu tun ist")

    // 2. Regelkreis im Mock
    func makeMock(offset: Double = 0.3, settings: AutoDosingSettings? = nil, guardRange: PhGuard? = MockAutoDosingPlaceholders.phGuard,
                  ph: Bool = true, before: (MockDeviceClient) async -> Void = { _ in }) async -> (MockDeviceClient, TestClock, Double) {
        let clock = TestClock(at(10, 0))
        let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
        _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
        let ec = (try? await mock.state().measurements.ecMsCm) ?? 0
        var s = settings ?? placeholders
        s.targetEcMsCm = ((ec + offset) * 100).rounded() / 100
        s.bandMsCm = 0.05
        await mock.setPhInstalled(ph)
        await before(mock)
        await mock.setAutoDosing(s, phGuard: guardRange)
        return (mock, clock, s.targetEcMsCm ?? 0)
    }
    func advance(_ mock: MockDeviceClient, _ clock: TestClock, seconds: Int, step: Int = 10) async {
        for _ in 0..<(seconds / step) { clock.advance(Double(step)); _ = try? await mock.state() }
    }
    func eventTypes(_ mock: MockDeviceClient) async -> [String] {
        let list = (try? await mock.events(from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 4_000_000_000), limit: 500)) ?? []
        return list.filter { $0.tUtc >= at(10, 0) }.map(\.type)
    }

    // 2a. ältere Geräte: nichts Neues
    let legacyClock = TestClock(at(10, 0))
    let legacy = MockDeviceClient(clock: { legacyClock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
    let legacyState = try! await legacy.state()
    check(legacyState.autoDosing == nil && legacyState.sensorStatus[.ph] == .notInstalled && legacyState.measurements.ph == nil, "Standard-Mock: wie ein Gerät ohne v1.2")
    let legacySettings = try! await legacy.settings()
    check(legacySettings.autoDosing == nil && legacySettings.phGuard == nil, "Standard-Einstellungen ohne auto_dosing")
    check(baseSettings.autoDosing == nil && load(DeviceState.self, "rest/state.json").autoDosing == nil, "alte Fixtures ohne neue Felder")

    // 2b. Regelkreis konvergiert
    let (mock, clock, target) = await makeMock()
    let first = try! await mock.state()
    check(first.measurements.ph != nil && first.sensorStatus[.ph] == .ok, "pH mit Wert, wenn Sensor verbaut")
    check(first.autoDosing?.state == .dosing, "erste Messung unter Ziel: Dosis läuft sofort (\(String(describing: first.autoDosing?.state)))")
    check(first.actuators.dosing.state == .running, "automatische Dosis erscheint als actuators.dosing.running")
    await advance(mock, clock, seconds: 4 * 3600)
    let settled = try! await mock.state()
    let ecNow = settled.measurements.ecMsCm ?? 0
    check(settled.autoDosing?.state == .idle, "nach der Regelung: idle (\(String(describing: settled.autoDosing?.state)))")
    check(ecNow >= target - 0.05 - 0.02 && ecNow <= target + 0.25, "EC im Bereich um das Ziel: \(ecNow) (Ziel \(target))")
    let types = await eventTypes(mock)
    let started = types.filter { $0 == "auto_dose_started" }.count
    check(started >= 3 && started == types.filter { $0 == "auto_dose_finished" }.count, "Ereignisse paarweise: \(started) Dosen")
    check(!types.contains("dosing_started") && !types.contains("dosing_finished"), "automatische Dosen erzeugen keine dosing_*-Ereignisse")
    check(settled.autoDosing?.lastDoseUtc != nil && (settled.autoDosing?.dosedTodayMl ?? 0) == Double(started) + legacyState.actuators.dosing.dosedTodayMl, "last_dose_utc und dosed_today_ml (zählt auch die Dosis der Vorgeschichte)")
    check((settled.autoDosing?.dosedTodayMl ?? 0) <= (placeholders.maxMlPerDay ?? 0), "Tagesmenge nie überschritten")
    // Takt: nie zwei Dosen enger als Mischzeit
    let log = (try! await mock.events(from: Date(timeIntervalSince1970: 0), to: Date(timeIntervalSince1970: 4_000_000_000), limit: 500))
        .filter { $0.type == "auto_dose_started" }.map(\.tUtc).sorted()
    check(zip(log, log.dropFirst()).allSatisfy { $1.timeIntervalSince($0) >= 120 }, "Abstand der Dosen mindestens mix_wait_s")
    // Mischzeit sichtbar
    let (m2, c2, _) = await makeMock()
    await advance(m2, c2, seconds: 20)
    let wait = try! await m2.state()
    check(wait.autoDosing?.state == .waitingMix && wait.autoDosing?.nextCheckUtc != nil, "nach der Dosis: waiting_mix mit next_check_utc")

    // 2c. Schalter aus = keine Dosis
    let (m3, c3, _) = await makeMock()
    var off = placeholders
    off.enabled = false
    var patch = SettingsPatch(settingsRev: try! await m3.settings().settingsRev)
    patch.set(["auto_dosing", "enabled"], to: .bool(false))
    _ = try! await m3.updateSettings(patch)
    let before = await eventTypes(m3).filter { $0 == "auto_dose_started" }.count
    await advance(m3, c3, seconds: 3600)
    let after = await eventTypes(m3).filter { $0 == "auto_dose_started" }.count
    check(before == after, "enabled=false per Merge Patch: keine weitere Dosis (\(before) → \(after))")
    acheck(try! await m3.state().autoDosing?.state == .off, "Zustand off bei enabled=false")
    acheck(try! await m3.settings().autoDosing?.targetEcMsCm != nil, "Merge Patch ändert nur enabled, Rest bleibt")

    // 2d. jede Sperre stoppt die Düngung (und meldet genau einmal)
    func blockedCase(_ name: String, expected: AutoDosingBlockReason, prepare: @escaping (MockDeviceClient) async -> Void,
                     settings: AutoDosingSettings? = nil, phGuard: PhGuard? = MockAutoDosingPlaceholders.phGuard) async {
        let (m, c, _) = await makeMock(offset: 0.5, settings: settings, guardRange: phGuard, before: prepare)
        await advance(m, c, seconds: 30)
        let s = try! await m.state()
        check(s.autoDosing?.state == .blocked && s.autoDosing?.reason == expected, "\(name): blocked/\(expected.rawValue) (ist \(String(describing: s.autoDosing?.state))/\(String(describing: s.autoDosing?.reason)))")
        let t = await eventTypes(m)
        check(!t.contains("auto_dose_started"), "\(name): keine Dosis")
        check(t.filter { $0 == "auto_dosing_blocked" }.count == 1, "\(name): Ereignis genau einmal")
        await m.clearFaults()
        _ = try? await m.control(ControlRequest(command: .circulationSet(.on)))
        await advance(m, c, seconds: 30)
        acheck(try! await m.state().autoDosing?.state != .blocked || expected == .dailyLimit, "\(name): Sperre löst sich mit der Ursache")
    }
    await blockedCase("Tank leer", expected: .tankEmpty) { await $0.setFault(.tankEmpty, enabled: true) }
    await blockedCase("EC-Sensorfehler", expected: .sensorError) { await $0.setFault(.sensorError(.ecMsCm), enabled: true) }
    await blockedCase("pH-Sensorfehler", expected: .sensorError) { await $0.setFault(.sensorError(.ph), enabled: true) }
    await blockedCase("EC veraltet", expected: .staleValue) { await $0.setFault(.staleSensor(.ecMsCm), enabled: true) }
    await blockedCase("pH außerhalb", expected: .phOutOfRange) { await $0.setFault(.phOutOfRange, enabled: true) }
    await blockedCase("kritischer Alarm", expected: .alarmActive) { await $0.setFault(.criticalAlarm, enabled: true) }
    await blockedCase("Stundenlimit", expected: .rateLimit) { await $0.setFault(.dosingLimitReached, enabled: true) }
    await blockedCase("Pumpe aus", expected: .pumpOff) { _ = try? await $0.control(ControlRequest(command: .circulationSet(.off))) }
    var daily = placeholders
    daily.maxMlPerDay = legacyState.actuators.dosing.dosedTodayMl + 1
    // Tagesmenge: bereits gegeben (Vorgeschichte) plus 1 ml; danach ist Schluss. Eigener Ablauf, weil die erste Dosis noch erlaubt ist.
    let (m4, c4, _) = await makeMock(offset: 0.5, settings: daily)
    await advance(m4, c4, seconds: 600)
    let d4 = try! await m4.state()
    check(d4.autoDosing?.state == .blocked && d4.autoDosing?.reason == .dailyLimit, "Tagesmenge: nach 1 ml gesperrt")
    acheck(await eventTypes(m4).filter { $0 == "auto_dose_started" }.count == 1, "Tagesmenge: genau eine Dosis")

    // 2e. Validierung (422)
    func rejected(_ path: [String], _ value: JSONValue) async -> Bool {
        let (m, _, _) = await makeMock()
        var p = SettingsPatch(settingsRev: try! await m.settings().settingsRev)
        p.set(path, to: value)
        do { _ = try await m.updateSettings(p); return false } catch let DeviceError.api(status, body) { return status == 422 && body.error.code == "validation_failed" } catch { return false }
    }
    acheck(await rejected(["auto_dosing", "dose_ml"], .number(0)), "dose_ml 0 → 422")
    acheck(await rejected(["auto_dosing", "mix_wait_s"], .number(-5)), "mix_wait_s negativ → 422")
    acheck(await rejected(["auto_dosing", "dose_ml"], .number(50)), "dose_ml über hard_limits → 422")
    acheck(await rejected(["ph_guard", "min"], .number(9)), "ph_guard min > max → 422")

    // 3. Klartext
    let now = at(10, 0)
    func state(_ s: AutoDosingPhase, _ r: AutoDosingBlockReason? = nil, next: Date? = nil, last: Date? = nil, today: Double = 0) -> AutoDosingState {
        AutoDosingState(state: s, reason: r, nextCheckUtc: next, lastDoseUtc: last, dosedTodayMl: today)
    }
    func text(_ s: AutoDosingState?) -> AutoDosingText? { AutoDosingRules.summary(s, now: now, timeZone: berlin) }
    check(text(nil) == nil, "ältere Geräte: keine Karte")
    check(text(state(.off))?.title == "Automatisches Düngen ist aus", "Text aus")
    check(text(state(.idle))?.level == .good && text(state(.idle))?.title == "Nährstoffe passen", "Text idle")
    check(text(state(.waitingMix, next: at(10, 2)))?.detail == "Die nächste Messung ist in 2 Minuten.", "Text waiting_mix: \(text(state(.waitingMix, next: at(10, 2)))?.detail ?? "-")")
    check(text(state(.dosing))?.title == "Dünger wird gegeben", "Text dosing")
    check(text(state(.unknown))?.level == .unknown, "unbekannter Zustand: neutral")
    for r in AutoDosingBlockReason.allCases {
        let t = text(state(.blocked, r))
        check(t?.title.hasPrefix("Düngen pausiert, weil ") == true && t?.symbol == "pause.circle.fill", "Sperrtext \(r.rawValue)")
    }
    check(text(state(.blocked, nil))?.title == "Düngen pausiert, weil das Gerät eine Pause eingelegt hat", "Sperre ohne Grund: allgemeine Pause")
    check(text(state(.blocked, .tankEmpty))?.detail == "Fülle Wasser nach." && text(state(.blocked, .tankEmpty))?.level == .action, "Tank leer: Handlung")
    check(text(state(.blocked, .dailyLimit))?.level == .notice && text(state(.blocked, .dailyLimit))?.detail == "Morgen geht es weiter.", "Tagesmenge: nur Hinweis")
    check(AutoDosingRules.lastDoseText(state(.idle, last: at(9, 59, 40)), now: now, timeZone: berlin) == "Zuletzt gedüngt: gerade eben", "zuletzt: gerade eben")
    check(AutoDosingRules.lastDoseText(state(.idle, last: at(9, 48)), now: now, timeZone: berlin) == "Zuletzt gedüngt: vor 12 Minuten", "zuletzt: vor 12 Minuten")
    check(AutoDosingRules.lastDoseText(state(.idle, last: at(6, 5)), now: now, timeZone: berlin) == "Zuletzt gedüngt: heute um 6:05 Uhr", "zuletzt: heute um")
    check(AutoDosingRules.lastDoseText(state(.idle), now: now, timeZone: berlin) == nil && AutoDosingRules.lastDoseText(nil, now: now, timeZone: berlin) == nil, "zuletzt: nichts heute")
    // 13d: Start zeigt die Sperr-Karte nur bei „blocked“
    check(AutoDosingRules.blockedNotice(state(.blocked, .phOutOfRange))?.title == "Düngen pausiert, weil der Säuregrad nicht passt", "Start: Sperrkarte mit Grund")
    check(AutoDosingRules.blockedNotice(state(.idle)) == nil && AutoDosingRules.blockedNotice(state(.off)) == nil && AutoDosingRules.blockedNotice(state(.dosing)) == nil && AutoDosingRules.blockedNotice(nil) == nil, "Start: keine Karte ohne Sperre")
    for reason in AutoDosingBlockReason.allCases {
        let n = AutoDosingRules.blockedNotice(state(.blocked, reason))
        check(n != nil && n!.title.hasPrefix("Düngen pausiert, weil ") && n!.symbol == "pause.circle.fill", "Start: Sperrgrund \(reason.rawValue) hat Klartext")
    }
    check(AutoDosingRules.todayText(state(.idle, today: 7)) == "Heute 7 ml" && AutoDosingRules.todayText(state(.idle, today: 3.5)) == "Heute 3,5 ml" && AutoDosingRules.todayText(nil) == nil, "Heute x ml")
}

await run()
print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures == 0 ? 0 : 1)
