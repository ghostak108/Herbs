import Foundation

// Test der Steuerung gegen den Mock. Der Mock hält die Firmware-Prüfungen ein; hier wird geprüft, dass
// ControlModel sie nur durchreicht (Texte, Idempotenz), nicht ersetzt.
// Aufruf: run-control-tests.sh

/// AppState braucht nur den Typ; die echte AppSection hängt an den Views und wird hier nicht mitkompiliert.
enum AppSection { case dashboard }

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { failures += 1; print("  FEHLER: \(message)") }
}

/// Mock mit steuerbarer Uhr, damit Stundenfenster und Mindestabstand ohne Warten prüfbar sind.
nonisolated final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now = Date()
    func read() -> Date { lock.lock(); defer { lock.unlock() }; return now }
    func advance(_ s: TimeInterval) { lock.lock(); now = now.addingTimeInterval(s); lock.unlock() }
}

@MainActor
func makeEnvironment(_ clock: TestClock, timeoutDelay: Duration = .milliseconds(10)) async -> (MockDeviceClient, AppState, ControlModel) {
    let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: timeoutDelay, liveInterval: .seconds(60))
    let app = AppState(client: mock)
    await app.loadInitialData()
    // Der Mock folgt im Modus „auto“ dem Zeitplan nach echter Tageszeit (06-22 Uhr); ohne diese Zeile hinge das Ergebnis
    // von der Uhrzeit des Testlaufs ab (abends: Pumpe aus → circulation_off). Tests, die den Modus prüfen, setzen ihn selbst.
    _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
    let model = ControlModel(app: app, maxAttempts: 2)
    return (mock, app, model)
}

@MainActor
func run() async {
    // 1. ControlRules
    check(ControlRules.clamp(0.30000000000000004, max: 5) == 0.3, "clamp rundet auf 0,1")
    check(ControlRules.clamp(0.0, max: 5) == 0.1, "clamp: Untergrenze 0,1")
    check(ControlRules.clamp(9, max: 5) == 5, "clamp: Obergrenze")
    check(ControlRules.number(2.5) == "2,5", "deutsche Zahl: \(ControlRules.number(2.5))")
    check(ControlRules.maxVolumeMl(nil) == nil, "ohne Einstellungen keine Obergrenze")

    let clock = TestClock()
    let (mock, app, model) = await makeEnvironment(clock)
    check(ControlRules.maxVolumeMl(app.settings) == 5, "Obergrenze = min(max_single 5, hard 10)")

    // 2. Tauchpumpe
    await model.setCirculation(.off)
    check(model.feedback?.kind == .success, "Pumpe aus: Erfolg")
    check(app.state?.actuators.circulation.on == false && app.state?.actuators.circulation.mode == .off, "State zeigt Pumpe aus/manuell")
    await model.setCirculation(.on)
    check(app.state?.actuators.circulation.on == true && app.state?.actuators.circulation.mode == .on, "State zeigt Pumpe an")
    await model.setCirculation(.auto)
    check(app.state?.actuators.circulation.mode == .auto, "zurück auf Zeitplan")
    // Haptik (C42): nur eigene, bestätigte Befehle ohne Erfolgskarte zählen.
    check(model.quietSuccesses == 0, "mit Erfolgskarte zählt der stille Erfolg nicht")
    await model.setCirculation(.off, plainLanguage: true)
    check(model.quietSuccesses == 1 && model.feedback == nil, "einfache Ansicht: stiller Erfolg, keine Karte")
    _ = try? await mock.control(ControlRequest(command: .circulationSet(.auto)))
    await app.refreshState()
    check(app.state?.actuators.circulation.mode == .auto && model.quietSuccesses == 1, "Wechsel am Gerät löst nichts aus")
    // Ab hier läuft die Dosierung; im Modus „auto“ hinge das von der Uhrzeit ab (siehe makeEnvironment).
    await model.setCirculation(.on)

    // 3. Dosierung: Erfolg, danach Stopp
    model.volumeMl = 2.5
    await model.startDosing()
    check(model.feedback == nil && model.quietSuccesses == 2, "Dosierung gestartet: keine Karte über „Läuft“")
    check(app.state?.actuators.dosing.state == .running, "State: Dosierung läuft")
    await model.startDosing()
    check(model.feedback?.kind == .failure && model.feedback?.text == DeviceError.api(409, "dosing_busy").germanMessage, "zweite Dosierung: dosing_busy (\(model.feedback?.text ?? "-"))")
    clock.advance(5)
    await model.stopDosing()
    check(model.feedback?.kind == .success && model.feedback?.text.contains("gefördert") == true, "Stopp mit Job: \(model.feedback?.text ?? "-")")
    check(app.state?.actuators.dosing.state == .idle, "State: wieder bereit")
    await model.stopDosing()
    check(model.feedback?.kind == .success && model.feedback?.text.contains("Keine Dosierung aktiv") == true, "Stopp ohne Job: 200, keine Fehlermeldung (\(model.feedback?.text ?? "-"))")

    // 4. Mindestabstand
    model.volumeMl = 1
    await model.startDosing()
    check(model.feedback?.kind == .failure && model.feedback?.text.contains("Noch") == true && model.feedback?.text.contains("s warten") == true, "dosing_too_soon mit Wartezeit: \(model.feedback?.text ?? "-")")

    // 5. Stundenlimit (Fehlerfall des Mocks)
    clock.advance(3700)
    await mock.setFault(.dosingLimitReached, enabled: true)
    model.volumeMl = 1
    await model.startDosing()
    check(model.feedback?.kind == .failure && model.feedback?.text.contains("Stundenlimit") == true, "dosing_limit_reached: \(model.feedback?.text ?? "-")")
    await mock.setFault(.dosingLimitReached, enabled: false)

    // 6. Trockenlauf
    await mock.setFault(.tankEmpty, enabled: true)
    await model.setCirculation(.on)
    check(model.feedback?.kind == .failure && model.feedback?.text == DeviceError.api(409, "dry_run_protection").germanMessage, "Pumpe an bei leerem Tank: dry_run_protection (\(model.feedback?.text ?? "-"))")
    clock.advance(3700)
    model.volumeMl = 1
    await model.startDosing()
    check(model.feedback?.kind == .failure, "Dosierung bei leerem Tank wird vom Gerät abgelehnt (\(model.feedback?.text ?? "-"))")
    await mock.setFault(.tankEmpty, enabled: false)

    // 7. Menge außerhalb (UI umgangen): Gerät lehnt ab, Text nennt den Bereich
    clock.advance(3700)
    model.volumeMl = 9
    await model.startDosing()
    check(model.feedback?.text == "Menge muss zwischen 0,1 und 5 ml liegen.", "volume_out_of_range: \(model.feedback?.text ?? "-")")
    model.volumeMl = 0.05
    await model.startDosing()
    check(model.feedback?.kind == .failure, "0,05 ml wird abgelehnt")

    // 8. Timeout: zwei Versuche, danach Fehlermeldung; nichts ausgeführt
    await mock.setFault(.timeout, enabled: true)
    await model.setCirculation(.off)
    check(model.feedback?.kind == .failure && model.feedback?.text == DeviceError.timeout.germanMessage, "Timeout: \(model.feedback?.text ?? "-")")
    check(!model.isSending, "isSending nach Fehler wieder false")
    await mock.setFault(.timeout, enabled: false)

    // 9. Idempotenz: dieselbe request_id führt nicht zweimal aus
    clock.advance(3700)
    // Pumpe fest auf „an“: Im Modus „auto“ hängt sie am Zeitplan und damit an der echten Tageszeit
    // (abends nach Planende lehnt die Dosierung sonst mit circulation_off ab, Befund 2026-12-14).
    _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
    let request = ControlRequest(command: .dosingStart(volumeMl: 1))
    let first = try? await mock.control(request)
    let second = try? await mock.control(request)
    check(first != nil && first == second, "gleiche request_id: gleiche Antwort ohne zweite Ausführung")
    check(second?.jobId == first?.jobId, "gleiche job_id")

    // 10. Sperren ohne frischen Stand (C63) und Sätze der Karten
    check(DataStatus.allCases.filter(\.allowsDosing) == [.current], "dosieren nur mit frischem Stand")
    check(DataStatus.allCases.filter(\.allowsSwitching) == [.current, .updating], "Pumpe: kurzes Nachladen sperrt nicht")
    func circ(_ on: Bool, _ mode: CirculationMode, _ reason: CirculationReason) -> Circulation {
        var c = app.state!.actuators.circulation
        c.on = on; c.mode = mode; c.reason = reason; c.remainingS = mode == .off ? 3600 : nil
        return c
    }
    let now = Date()
    func line(_ c: Circulation, _ data: DataStatus = .current) -> CareLine { ControlStatusRules.circulationLine(c, data: data, receivedAt: now, now: now) }
    check(line(circ(true, .auto, .schedule)) == CareLine(.good, "An", "nach Zeitplan"), "Tauchpumpe an nach Plan")
    check(line(circ(false, .off, .manual)) == CareLine(.notice, "Pausiert", "noch etwa 1 Stunde"), "Pause mit Restzeit: \(line(circ(false, .off, .manual)))")
    check(line(circ(false, .auto, .dryRunProtection)).level == .action, "Trockenlaufschutz ist rot")
    check(line(circ(true, .failsafe, .failsafe)).word == "Notprogramm", "Notprogramm beim Namen")
    for data in DataStatus.allCases where data != .current {
        check(line(circ(true, .on, .manual), data).level != .good, "alter Stand nie grün: \(data)")
        var d = app.state!.actuators.dosing
        d.state = .running
        check(ControlStatusRules.dosingLine(d, data: data).level != .good, "Düngerpumpe, alter Stand nie grün: \(data)")
    }
    let source = try! String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/ControlTests/main.swift", with: "HydroApp/HydroApp/Views/Control/ControlView.swift"), encoding: .utf8)
    check(source.contains(".disabled(!running && (model.isSending ||"), "„Stoppen“ ist nie gesperrt")

    // 11. Tagesgrenze heißt nicht Stundenlimit
    let day = DeviceError.api(409, "dosing_limit_reached", details: ["window": .string("day"), "limit_ml": .number(20), "used_ml": .number(20)])
    check(ControlRules.message(for: day) == "Tageslimit für die Dosierung erreicht. (20 von 20 ml heute)", "Tageslimit: \(ControlRules.message(for: day))")

}

// 12. C04: Stopp, verlorene Antwort, Gerätewechsel (Attrappe vor dem Mock)
@MainActor
func safetyChecks() async {
    typealias S = ScriptedDeviceClient
    func setUp() async -> (TestClock, S, AppState, ControlModel) {
        let clock = TestClock()
        let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
        _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
        let device = S(base: mock)
        let app = AppState(client: device)
        await app.loadInitialData()
        let model = ControlModel(app: app, maxAttempts: 2)
        model.volumeMl = 2.5
        return (clock, device, app, model)
    }
    func until(_ condition: () -> Bool) async { for _ in 0..<150 where !condition() { try? await Task.sleep(for: .milliseconds(20)) } }
    func stops(_ d: S) -> Int { d.executed.filter { $0.command == .dosingStop }.count }
    func starts(_ d: S) -> [ControlRequest] { d.executed.filter { if case .dosingStart = $0.command { true } else { false } } }

    // a) Startbefehl hängt: Der Stopp geht trotzdem sofort raus, genau einmal, und der Start wird nicht wiederholt.
    do {
        let (_, d, app, model) = await setUp()
        d.script[.control] = [.hold]
        let start = Task { await model.startDosing() }
        await until { d.isHolding(.control) }
        await model.stopDosing()
        check(stops(d) == 1, "Stopp trotz hängendem Start: \(stops(d)) gesendet")
        d.release(.control, .fail(.timeout))
        await start.value
        check(starts(d).isEmpty && stops(d) == 1, "nach dem Stopp keine Wiederholung des Starts (\(starts(d).count))")
        check(app.state?.actuators.dosing.state != .running, "Pumpe steht")
        check(model.feedback?.kind == .success, "Rückmeldung bleibt die des Stopps: \(model.feedback?.text ?? "-")")
    }
    // b) Der hängende Start erreicht das Gerät erst nach dem Stopp: Die Pumpe darf nicht weiterlaufen.
    do {
        let (_, d, app, model) = await setUp()
        d.script[.control] = [.hold]
        let start = Task { await model.startDosing() }
        await until { d.isHolding(.control) }
        await model.stopDosing()
        d.release(.control, .answer)
        await start.value
        await app.refreshState()
        check(starts(d).count == 1 && app.state?.actuators.dosing.state != .running, "verspäteter Start läuft nicht weiter")
    }
    // c) Stopp während eines anderen hängenden Befehls (Pumpe): Der läuft danach normal zu Ende.
    do {
        let (_, d, app, model) = await setUp()
        await model.startDosing()
        d.script[.control] = [.hold]
        let pump = Task { await model.setCirculation(.on) }
        await until { d.isHolding(.control) }
        await model.stopDosing()
        check(stops(d) == 1 && app.state?.actuators.dosing.state == .idle, "Stopp während eines Pumpenbefehls")
        d.release(.control)
        await pump.value
        check(d.executed.last?.command == .circulationSet(.on) && !model.isSending, "Pumpenbefehl läuft zu Ende")
    }
    // d) Stopp ohne Antwort: ehrlich „nicht bestätigt“.
    do {
        let (_, d, _, model) = await setUp()
        await model.startDosing()
        d.script[.control] = [.fail(.timeout), .fail(.timeout)]
        await model.stopDosing()
        check(model.feedback?.kind == .failure && model.feedback?.text.contains("nicht bestätigt") == true, "Stopp ohne Antwort: \(model.feedback?.text ?? "-")")
        await model.stopDosing()
        check(model.feedback?.kind == .success && stops(d) == 1, "zweiter Stopp kommt an")
    }
    // e) Antwort auf den Start einmal verloren (Zeit abgelaufen, Verbindung abgerissen): eine Dosis, kein Fehler.
    for lost in [S.Step.lostAnswer, .brokenAnswer] {
        let (_, d, app, model) = await setUp()
        d.script[.control] = [lost]
        await model.startDosing()
        check(Set(starts(d).map(\.requestId)).count == 1 && starts(d).count == 2, "\(lost): Nachfrage mit derselben request_id (\(starts(d).count))")
        check(model.feedback == nil && app.state?.actuators.dosing.state == .running, "\(lost): läuft, keine Fehlerkarte (\(model.feedback?.text ?? "-"))")
    }
    // f) Beide Antworten verloren, das Gerät meldet „läuft“: Dann ist es nicht mehr unklar.
    do {
        let (_, d, app, model) = await setUp()
        d.script[.control] = [.lostAnswer, .lostAnswer]
        await model.startDosing()
        check(app.state?.actuators.dosing.state == .running && model.feedback == nil, "läuft laut Zustand: keine Fehlerkarte (\(model.feedback?.text ?? "-"))")
    }
    // g) Alles verloren und kein Zustand: unklar. Der nächste Tipp gibt keine zweite Dosis, der übernächste ist eine neue.
    do {
        let (clock, d, app, model) = await setUp()
        d.script[.control] = [.brokenAnswer, .brokenAnswer]
        d.script[.state] = [.fail(.disconnected)]
        await model.startDosing()
        check(model.feedback?.kind == .failure && model.feedback?.text.contains("Unklar") == true, "unklar: \(model.feedback?.text ?? "-")")
        clock.advance(120)
        await app.refreshState()
        await model.startDosing()
        check(Set(starts(d).map(\.requestId)).count == 1, "nächster Tipp: dieselbe request_id")
        check(app.state?.actuators.dosing.state == .idle && app.state?.actuators.dosing.dosedLastHourMl == 2.5, "nur eine Dosis (\(app.state?.actuators.dosing.dosedLastHourMl ?? -1) ml)")
        check(model.feedback?.kind == .success && model.feedback?.text.contains("nur einmal") == true, "sagt, dass nichts doppelt kam: \(model.feedback?.text ?? "-")")
        await model.startDosing()
        check(Set(starts(d).map(\.requestId)).count == 2 && app.state?.actuators.dosing.state == .running, "danach gibt ein Tipp wieder eine neue Dosis")
    }
    // h) Andere Menge oder bestätigter Stopp: neue request_id.
    do {
        let (clock, d, _, model) = await setUp()
        d.script[.control] = [.lostAnswer, .lostAnswer]
        d.script[.state] = [.fail(.timeout)]
        await model.startDosing()
        await model.stopDosing()
        clock.advance(120)
        await model.startDosing()
        check(Set(starts(d).map(\.requestId)).count == 2, "nach bestätigtem Stopp eine neue Dosis")
    }
    // i) Gerätewechsel während des Wartens: nichts geht an das neue Gerät.
    for stopping in [false, true] {
        let (_, d, app, model) = await setUp()
        d.script[.control] = [.hold]
        let task = Task { if stopping { await model.stopDosing() } else { await model.startDosing() } }
        await until { d.isHolding(.control) }
        let other = S(base: MockDeviceClient(latency: .zero, liveInterval: .seconds(60)))
        app.replaceClient(other, cache: nil)
        d.release(.control, .fail(.timeout))
        await task.value
        check(other.count(.control) == 0, "neues Gerät bekommt keinen \(stopping ? "Stopp" : "Dosierbefehl")")
        check(model.feedback == nil, "keine Meldung vom alten Gerät (\(model.feedback?.text ?? "-"))")
        app.stop()
    }
}

// 13. C67: Karte „Düngeautomatik“
@MainActor
func autoDosingChecks() async {
    let clock = TestClock()
    let (mock, app, model) = await makeEnvironment(clock)
    let zone = TimeZone(identifier: "Europe/Berlin")!
    let now = ISO8601DateFormatter().date(from: "2026-07-01T10:00:00Z")!
    var ready = MockAutoDosingPlaceholders.settings
    ready.enabled = true
    func device(_ auto: AutoDosingSettings?) -> DeviceSettings { var s = app.settings!; s.autoDosing = auto; return s }
    func auto(_ phase: AutoDosingPhase, _ reason: AutoDosingBlockReason? = nil, next: Date? = nil, last: Date? = nil) -> AutoDosingState {
        AutoDosingState(state: phase, reason: reason, nextCheckUtc: next, lastDoseUtc: last, dosedTodayMl: 1.5)
    }
    func line(_ state: AutoDosingState?, _ settings: DeviceSettings?, _ data: DataStatus = .current) -> CareLine? {
        ControlStatusRules.autoLine(state, settings: settings, data: data, receivedAt: now, now: now, timeZone: zone)
    }
    let on = device(ready)

    // Jeder Zustand und jeder Grund: eigener, kurzer Satz
    for phase in AutoDosingPhase.allCases {
        let l = line(auto(phase, phase == .blocked ? .tankEmpty : nil), on)
        check(l?.word.isEmpty == false && l?.rest.isEmpty == false, "Satz für Zustand \(phase)")
    }
    let phases = AutoDosingPhase.allCases.compactMap { line(auto($0), on).map { $0.word + $0.rest } }
    check(Set(phases).count == AutoDosingPhase.allCases.count, "Zustände unterscheidbar: \(phases)")
    let reasons = AutoDosingBlockReason.allCases.compactMap { line(auto(.blocked, $0), on) }
    check(Set(reasons.map(\.rest)).count == AutoDosingBlockReason.allCases.count, "jeder Sperrgrund hat seinen Satz")
    for (reason, l) in zip(AutoDosingBlockReason.allCases, reasons) {
        check(l.word == "Gesperrt" && l.level != .good, "Sperre heißt Sperre: \(reason)")
        check((l.word + l.rest).count <= 46, "höchstens 46 Zeichen: \(l.word + l.rest)")
        check(l.level == AutoDosingRules.blocked(reason).level, "gleiche Ampel wie in der Pflege: \(reason)")
        for data in DataStatus.allCases where data != .current {
            let old = line(auto(.blocked, reason), on, data)
            check(old?.word == "Zuletzt: Gesperrt" && old?.rest == l.rest, "alter Stand behält den Grund: \(reason), \(data)")
        }
    }
    check(line(auto(.blocked, nil), on) == line(auto(.blocked, .unknown), on), "Sperre ohne Grund: allgemeine Pause")
    check(line(auto(.waitingMix, next: now.addingTimeInterval(1200)), on)?.rest == " · Messung in 20 Minuten", "Mischzeit nennt die nächste Messung")
    check(line(auto(.waitingMix, next: now.addingTimeInterval(7200)), on)?.rest == " · Messung heute um 14:00 Uhr", "Mischzeit in Gerätezeit")
    for data in DataStatus.allCases where data != .current {
        for phase in AutoDosingPhase.allCases { check(line(auto(phase), on, data)?.level != .good, "alter Stand nie grün: \(phase), \(data)") }
    }

    // Schalter und Gerät sagen Verschiedenes
    var off = ready; off.enabled = false
    var bare = ready; bare.targetEcMsCm = nil
    check(line(auto(.idle), device(off))?.word == "Aus", "ausgeschaltet, Gerät meldet noch den alten Zustand")
    check(line(auto(.dosing), device(off)) == line(auto(.dosing), on), "ausgeschaltet, aber die Gabe läuft noch: nicht „Aus“")
    check(line(auto(.off), device(bare))?.word == "Nicht eingerichtet", "eingeschaltet ohne Zielwerte")
    check(line(nil, on)?.word == "Eingeschaltet" && line(nil, on)?.level == .unknown, "eingeschaltet, Gerät meldet nichts")
    check(line(auto(.idle), nil)?.level == .good, "Einstellungen fehlen noch: Zustand vom Gerät")

    // Ältere Geräte: keine Karte
    check(line(nil, device(nil)) == nil && line(nil, nil) == nil, "ohne Automatik kein Satz, also keine Karte")
    check(app.settings?.autoDosing == nil && line(app.state?.autoDosing, app.settings) == nil, "Mock als älteres Gerät: keine Karte")

    // Kleine Zeile
    func note(_ s: AutoDosingState?, _ data: DataStatus = .current) -> String { ControlStatusRules.autoNote(s, data: data, timeZone: zone) }
    check(note(auto(.idle)) == "Heute 1,5 ml, alle Gaben zusammen. Noch keine automatische Gabe.", "ohne Gabe: \(note(auto(.idle)))")
    check(note(auto(.idle, last: now)) == "Heute 1,5 ml, alle Gaben zusammen. Letzte automatische Gabe um 12:00 Uhr.", "mit Gabe: \(note(auto(.idle, last: now)))")
    check(!note(auto(.idle), .offline).contains("Heute"), "alter Stand behauptet nichts über heute")
    check(!note(nil).contains("0"), "ohne Meldung keine erfundene Menge")

    // Schalter: Sperre und Weg zum Gerät
    for data in DataStatus.allCases {
        check(ControlStatusRules.autoSwitchLocked(on, data: data, isSending: false) == !data.allowsSwitching, "Schalter bei \(data)")
    }
    check(ControlStatusRules.autoSwitchLocked(on, data: .current, isSending: true), "gesperrt, solange ein Befehl läuft")
    check(ControlStatusRules.autoSwitchLocked(nil, data: .current, isSending: false), "gesperrt ohne Einstellungen")
    let source = try! String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/ControlTests/main.swift", with: "HydroApp/HydroApp/Views/Control/ControlView.swift"), encoding: .utf8)
    check(source.contains(".disabled(ControlStatusRules.autoSwitchLocked("), "die Ansicht nutzt die Sperre")

    await mock.setAutoDosing(off, phGuard: nil)
    await app.reloadSettings()
    await model.setAutoDosing(enabled: true)
    check(app.settings?.autoDosing == ready, "eingeschaltet, Zielwerte unverändert")
    let saved = try? await mock.settings()
    check(saved?.autoDosing?.enabled == true, "das Gerät hat es übernommen")
    await model.setAutoDosing(enabled: false)
    check(app.settings?.autoDosing == off && model.feedback == nil, "ausgeschaltet, ohne Erfolgskarte")
    await mock.setFault(.timeout, enabled: true)
    await model.setAutoDosing(enabled: true)
    check(app.settings?.autoDosing?.enabled == false && model.feedback?.kind == .failure, "Fehler: Schalter bleibt aus, Meldung da")
}

await run()
await safetyChecks()
await autoDosingChecks()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
