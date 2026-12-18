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
    // Ab hier läuft die Dosierung; im Modus „auto“ hinge das von der Uhrzeit ab (siehe makeEnvironment).
    await model.setCirculation(.on)

    // 3. Dosierung: Erfolg, danach Stopp
    model.volumeMl = 2.5
    await model.startDosing()
    check(model.feedback?.kind == .success && model.feedback?.text.contains("2,5 ml") == true, "Dosierung gestartet: \(model.feedback?.text ?? "-")")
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

}

await run()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
