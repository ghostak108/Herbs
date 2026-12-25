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
    check(source.contains("(!running && (maxVolume == nil || !app.dataStatus.allowsDosing))"), "„Stoppen“ hängt nicht am Stand der Daten")

    // 11. Tagesgrenze heißt nicht Stundenlimit
    let day = DeviceError.api(409, "dosing_limit_reached", details: ["window": .string("day"), "limit_ml": .number(20), "used_ml": .number(20)])
    check(ControlRules.message(for: day) == "Tageslimit für die Dosierung erreicht. (20 von 20 ml heute)", "Tageslimit: \(ControlRules.message(for: day))")

}

await run()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
