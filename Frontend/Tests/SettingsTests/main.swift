import Foundation

// Test der Einstellungen: reine Regeln, Sichern/Konflikt gegen den Mock, Kalibrierung, lokaler Zwischenspeicher.
// Aufruf: run-settings-tests.sh

/// AppState braucht nur den Typ; die echte AppSection hängt an den Views und wird hier nicht mitkompiliert.
enum AppSection { case dashboard }

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { failures += 1; print("  FEHLER: \(message)") }
}

nonisolated final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now = Date()
    func read() -> Date { lock.lock(); defer { lock.unlock() }; return now }
    func advance(_ s: TimeInterval) { lock.lock(); now = now.addingTimeInterval(s); lock.unlock() }
}

@MainActor
func makeEnvironment(_ clock: TestClock, cache: SettingsCache? = nil) async -> (MockDeviceClient, AppState) {
    let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
    let app = AppState(client: mock, cache: cache)
    await app.loadInitialData()
    // Der Mock folgt im Modus „auto“ dem Zeitplan nach echter Tageszeit (06-22 Uhr); ohne diese Zeile hinge das Ergebnis
    // von der Uhrzeit des Testlaufs ab (abends: Pumpe aus → circulation_off). Tests, die den Modus prüfen, setzen ihn selbst.
    _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
    return (mock, app)
}

func json<T: Encodable>(_ value: T) -> JSONValue {
    (try? JSONValue(encoding: value)) ?? .null
}

@MainActor
func run() async {
    let clock = TestClock()
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("hydro-settings-test-\(UUID().uuidString)")
    let cacheURL = tempDir.appendingPathComponent("settings-cache.json")
    let (mock, app) = await makeEnvironment(clock, cache: SettingsCache(url: cacheURL))
    guard let device = app.settings else { check(false, "Einstellungen geladen"); return }

    // 1. Diff, Patch, Apply
    check(SettingsRules.changes(from: device, to: device).isEmpty, "gleicher Stand: keine Änderungen")
    var edit = device
    edit.deviceName = "  Hydro Küche  "
    edit.thresholds[.waterTempC] = Threshold(min: 16, max: 25)
    edit.thresholds[.levelPct] = Threshold(min: nil, max: nil)
    edit.dosing.maxSingleMl = 4
    edit.dosing.stepsPerMl = 999 // wird bewusst nicht Teil des Diffs
    edit.schedules.dosing.append(SettingsRules.newDosingSchedule(existing: edit.schedules.dosing, volumeMl: 1))
    let changes = SettingsRules.changes(from: device, to: edit)
    check(changes.contains(.deviceName("Hydro Küche")), "Name wird getrimmt: \(changes)")
    check(changes.contains(.threshold(.waterTempC, min: .unchanged, max: .set(25))), "Schwellwert nur max geändert")
    check(changes.contains(.threshold(.levelPct, min: .clear, max: .unchanged)), "Schwellwert gelöscht = clear")
    check(changes.contains(.maxSingleMl(4)), "max_single_ml")
    check(!changes.contains(where: { if case .threshold(.ph, _, _) = $0 { true } else { false } }), "unveränderte Messgröße fehlt im Diff")
    check(changes.count == 5, "genau 5 Änderungen, steps_per_ml nicht dabei (\(changes.count))")

    let patch = (try? SettingsRules.patch(changes, settingsRev: 7)).map(json) ?? .null
    check(patch["settings_rev"]?.int == 7, "Patch enthält settings_rev")
    check(patch["device_name"]?.string == "Hydro Küche", "Patch: Name")
    check(patch["thresholds"]?["water_temp_C"]?["max"]?.double == 25 && patch["thresholds"]?["water_temp_C"]?["min"] == nil, "Patch: nur geänderte Grenze")
    check(patch["thresholds"]?["level_pct"]?["min"]?.isNull == true, "Patch: null löscht Grenze")
    check(patch["dosing"]?["max_single_ml"]?.double == 4 && patch["dosing"]?["steps_per_ml"] == nil, "Patch: Dosierung ohne steps_per_ml")
    if case .array(let rows)? = patch["schedules"]?["dosing"] { check(rows.count == 2, "Patch: Dosier-Zeitplan komplett ersetzt") }
    else { check(false, "Patch: schedules.dosing ist Array") }
    check(patch["schedules"]?["circulation"] == nil, "Patch: unveränderte Liste fehlt")

    var newer = device
    newer.settingsRev = 8
    newer.thresholds[.airTempC] = Threshold(min: 10, max: 30)
    newer.deviceName = "Fremdname"
    let rebased = SettingsRules.apply(changes, to: newer)
    check(rebased.deviceName == "Hydro Küche" && rebased.dosing.maxSingleMl == 4, "apply: meine Änderungen auf neuem Stand")
    check(rebased.thresholds[.airTempC] == Threshold(min: 10, max: 30), "apply: fremde Änderung bleibt erhalten")
    check(rebased.settingsRev == 8, "apply: Revision vom Gerät")
    check(SettingsRules.changes(from: rebased, to: rebased).isEmpty, "apply: stabil")

    // 2. Eingabeprüfung
    check(SettingsRules.issues(in: device).isEmpty, "Gerätestand ist gültig")
    var bad = device
    bad.deviceName = "  "
    bad.thresholds[.waterTempC] = Threshold(min: 30, max: 20)
    bad.dosing.maxSingleMl = 11
    bad.dosing.maxPerHourMl = 31
    bad.schedules.dosing[0].volumeMl = 0.05
    let fields = Set(SettingsRules.issues(in: bad).map(\.field))
    check(fields == ["device_name", "thresholds.water_temp_C", "dosing.max_single_ml", "dosing.max_per_hour_ml", "schedules.dosing.volume"], "Hinweise: \(fields)")

    var cyc = device
    cyc.schedules.circulation[0].cycle = CirculationCycle(onS: 900, offS: 4500)
    check(SettingsRules.issues(in: cyc).isEmpty, "gültiger Pumpenzyklus ohne Hinweis")
    cyc.schedules.circulation[0].cycle = CirculationCycle(onS: 0, offS: 4500)
    check(SettingsRules.issues(in: cyc).map(\.field) == ["schedules.circulation.cycle"], "Zyklus mit 0 Sekunden: Hinweis")

    // 3. Zeitpläne
    check(SettingsRules.minutes(of: "06:30") == 390 && SettingsRules.minutes(of: "24:00") == nil && SettingsRules.minutes(of: "6:30") == nil, "HH:mm parsen")
    check(SettingsRules.timeString(minutes: 390) == "06:30", "HH:mm formatieren")
    check(SettingsRules.time(from: SettingsRules.date(fromTime: "22:05")) == "22:05", "Zeit ↔ Datum Rundlauf")
    check(SettingsRules.daysSummary(Weekday.week) == "Täglich" && SettingsRules.daysSummary([.fri, .mon]) == "Mo, Fr" && SettingsRules.daysSummary([]) == "Kein Tag", "Tageszusammenfassung")
    check(SettingsRules.nextID(prefix: "d", existing: ["d1", "d3"]) == "d2", "nächste freie ID")

    // 4. Kalibrierformel
    check(SettingsRules.stepsPerMl(steps: 2000, measuredMl: 1.43) == 1398.6, "steps_per_ml = 2000 / 1,43 → 1398,6")
    check(SettingsRules.stepsPerMl(steps: 2000, measuredMl: 0) == nil && SettingsRules.stepsPerMl(steps: 0, measuredMl: 1) == nil, "ungültige Messung → nil")
    check(SettingsRules.parseMl("1,43") == 1.43 && SettingsRules.parseMl("1.43") == 1.43 && SettingsRules.parseMl("-2") == nil && SettingsRules.parseMl("abc") == nil, "ml-Eingabe")
    check(SettingsRules.calibrationWarning(new: 1400, old: 1400) == nil && SettingsRules.calibrationWarning(new: 4000, old: 1400) != nil, "Warnung bei Faktor > 2")
    check(SettingsRules.defaultSteps(HardLimits(maxSingleMl: 10, maxPerHourMl: 30, maxCalibrationSteps: 1000)) == 1000, "Standard-Schritte ≤ Hardgrenze")
    check(abs((SettingsRules.expectedMl(steps: 2000, stepsPerMl: 1400) ?? 0) - 1.4286) < 0.001, "erwartete Menge")

    // 5. Sichern gegen den Mock
    let model = SettingsModel(app: app)
    check(model.base == device && !model.hasChanges && !model.canSave, "Start: Entwurf = Gerät, nichts zu sichern")
    model.draft?.deviceName = "Hydro Küche"
    model.draft?.thresholds[.waterTempC] = Threshold(min: 16, max: 25)
    check(model.hasChanges && model.canSave, "Änderung erkannt")
    await model.save()
    check(model.feedback?.kind == .success, "Sichern ok: \(model.feedback?.text ?? "-")")
    check(app.settings?.settingsRev == 8 && app.settings?.deviceName == "Hydro Küche", "AppState hat Revision 8")
    check(app.settings?.thresholds[.waterTempC] == Threshold(min: 16, max: 25), "Schwellwert am Gerät")
    check(!model.hasChanges && model.base?.settingsRev == 8, "Basisstand = bestätigter Stand")
    check(SettingsCache(url: cacheURL).load()?.settingsRev == 8, "Zwischenspeicher aktualisiert")

    // 6. rev_conflict: erneut anwenden
    await mock.setFault(.revConflict, enabled: true)
    model.draft?.deviceName = "Hydro Bad"
    await model.save()
    check(model.conflict != nil && model.feedback == nil, "Konflikt erkannt")
    check(SettingsRules.summary(.threshold(.ecMsCm, min: .unchanged, max: .unchanged), developer: false) == "Grenzen Nährstoffe", "Konflikt nennt den Namen der Seite")
    check(model.conflict?.device.settingsRev == 9, "Konflikt: Gerät hat Revision 9 (aus settings neben error)")
    check(app.settings?.settingsRev == 9, "AppState zeigt schon den Gerätestand")
    check(!model.canSave, "Sichern gesperrt, bis der Konflikt gelöst ist")
    model.reapplyMyChanges()
    check(model.conflict == nil && model.draft?.deviceName == "Hydro Bad" && model.base?.settingsRev == 9, "erneut anwenden: Entwurf auf Revision 9")
    await model.save()
    check(model.feedback?.kind == .success && app.settings?.settingsRev == 10 && app.settings?.deviceName == "Hydro Bad", "zweiter Versuch ok, Revision 10")

    // 7. rev_conflict: Gerätestand übernehmen
    await mock.setFault(.revConflict, enabled: true)
    model.draft?.deviceName = "Verworfen"
    await model.save()
    model.takeDeviceVersion()
    check(model.conflict == nil && model.draft?.deviceName == "Hydro Bad" && !model.hasChanges, "Gerätestand übernommen, Entwurf verworfen")
    check(model.base?.settingsRev == 11, "Basis = Revision 11")

    // 8. Verwerfen und Gerätenamen aus Info
    model.draft?.deviceName = "Noch ein Name"
    model.discard()
    check(!model.hasChanges && model.draft?.deviceName == "Hydro Bad", "discard stellt Gerätestand her")

    // 9. 422 vom Gerät wird mit Feld angezeigt
    var tooMuch = SettingsPatch(settingsRev: app.settings?.settingsRev ?? 0)
    tooMuch.set(["dosing", "max_per_hour_ml"], to: .number(99))
    do {
        _ = try await mock.updateSettings(tooMuch)
        check(false, "422 erwartet")
    } catch let error as DeviceError {
        let technical = SettingsRules.message(for: error, developer: true), plain = SettingsRules.message(for: error, developer: false)
        check(error.code == "validation_failed" && technical.contains("dosing.max_per_hour_ml"), "422 mit Feld: \(technical)")
        check(!plain.contains("dosing") && plain == error.germanMessage, "422 im Standardmodus ohne Feldnamen: \(plain)")
    } catch { check(false, "unerwarteter Fehler") }

    // 10. Kalibrierung
    let cal = CalibrationModel(app: app, maxAttempts: 2)
    check(cal.steps == 2000 && cal.maxSteps == 5000 && cal.phase == .ready, "Kalibrierung: Start 2000 Schritte")
    let run = Task { await cal.startRun() }
    try? await Task.sleep(for: .milliseconds(300))
    check({ if case .running = cal.phase { true } else { false } }(), "Lauf aktiv: \(cal.phase)")
    check(app.state?.actuators.dosing.state == .running, "State: Pumpe läuft")
    clock.advance(60)
    await run.value
    check(cal.phase == .measuring, "nach dem Lauf: Messung eingeben (\(cal.phase))")
    check(cal.proposal == nil, "ohne Eingabe kein Vorschlag")
    cal.measuredText = "14,3"
    check(cal.proposal == 139.9 && cal.warning == nil, "Vorschlag 139,9 ohne Warnung")
    cal.measuredText = "0,3"
    check(cal.warning != nil, "Warnung bei unplausiblem Wert")
    cal.measuredText = "14,3"
    await mock.setFault(.revConflict, enabled: true)
    await cal.save()
    check(cal.phase == .done(stepsPerMl: 139.9), "Kalibrierung gesichert trotz rev_conflict (\(cal.phase))")
    check(app.settings?.dosing.stepsPerMl == 139.9 && app.settings?.deviceName == "Hydro Bad", "steps_per_ml gesetzt, andere Felder erhalten")
    check(app.state?.actuators.dosing.calibrated == true, "State: kalibriert")

    // 10b. Dünger-Zustand (14b)
    let userDosing = app.settings?.dosing ?? DosingSettings(stepsPerMl: 0, maxSingleMl: 1, maxPerHourMl: 1, minIntervalS: 0, requireCirculation: false)
    check({ if case .user = SettingsRules.fertilizerState(userDosing) { true } else { false } }(), "nach Kalibrierung: eigener Dünger (\(String(describing: userDosing.calibrationSource)))")
    check(SettingsRules.canResetToFactory(userDosing) == ((userDosing.factoryStepsPerMl ?? 0) > 0), "Zurück auf Werk nur mit Werkswert")
    let reset = CalibrationModel(app: app, maxAttempts: 2)
    let resetResult = await reset.resetToFactory()
    check(resetResult == nil && app.settings?.dosing.calibrationSource == .factory && app.settings?.dosing.stepsPerMl == 140, "Zurück auf Werk: Quelle factory, 140 Schritte/ml (\(resetResult ?? "ok"))")
    check(SettingsRules.fertilizerState(app.settings!.dosing) == .factory(name: app.settings?.dosing.fertilizerName ?? "Herbs-Dünger"), "Standardanzeige = Werk")
    check(!SettingsRules.canResetToFactory(app.settings!.dosing), "schon Werk → kein Zurücksetzen")
    var old = app.settings!.dosing
    old.calibrationSource = nil
    check(SettingsRules.fertilizerState(old) == .none && !SettingsRules.canResetToFactory(old), "älteres Gerät (nil): weder Werk noch Eigener Dünger")
    old.calibrationSource = .user; old.factoryStepsPerMl = nil
    check(!SettingsRules.canResetToFactory(old), "ohne Werkswert: Zurück auf Werk ausgeblendet")
    old.calibrationSource = .unknown
    check(SettingsRules.fertilizerState(old) == .none, "unbekannte Quelle: nichts anzeigen")
    check(SettingsRules.runSeconds(steps: 2000) == 20 && SettingsRules.cleanedFertilizerName("  ") == nil && SettingsRules.cleanedFertilizerName(String(repeating: "a", count: 60))?.count == 40, "Laufzeit 20 s, Name leer → nil, auf 40 gekürzt")
    check(SettingsRules.measurementWarning(steps: 2000, measuredMl: 14) == nil && SettingsRules.measurementWarning(steps: 2000, measuredMl: 0.5) != nil && SettingsRules.measurementWarning(steps: 2000, measuredMl: 200) != nil, "Plausibilität der Menge (14 ml ok, 0,5 und 200 Warnung)")
    let wiz = CalibrationModel(app: app, maxAttempts: 2)
    check(wiz.stepNumber == 1, "Assistent beginnt bei Schritt 1")
    wiz.next(); wiz.next(); wiz.next()
    check(wiz.stepNumber == 3, "Schritt 3 = Testlauf bereit, nicht weiter")
    // C55: „Weiter“ und „Testlauf starten“ liegen an derselben Stelle, ein Doppeltipp startet die Pumpe nicht.
    await wiz.startRun()
    check(wiz.startLocked && wiz.phase == .ready, "Doppeltipp auf „Weiter“ startet die Pumpe nicht")
    wiz.back(); check(wiz.stepNumber == 2, "zurück zu Schritt 2")

    // 11. Kalibrierlauf abgelehnt (Pumpe belegt)
    clock.advance(3700)
    _ = try? await mock.control(ControlRequest(command: .dosingStart(volumeMl: 2)))
    let cal2 = CalibrationModel(app: app, maxAttempts: 2)
    await cal2.startRun()
    check(cal2.phase == .ready && cal2.control.feedback?.kind == .failure, "Lauf bei belegter Pumpe: \(cal2.control.feedback?.text ?? "-")")
    await cal2.stopRun()
    clock.advance(30)

    // 11b. Nach „Lauf abbrechen“ sperrt der Start kurz: Ein Doppeltipp startet die Pumpe nicht wieder (C55).
    clock.advance(3700)
    let lock = CalibrationModel(app: app, maxAttempts: 2)
    let lockRun = Task { await lock.startRun() }
    for _ in 0..<100 { if case .running = lock.phase { break }; try? await Task.sleep(for: .milliseconds(20)) }
    if case .running = lock.phase {} else { check(false, "Lauf für die Sperre gestartet: \(lock.phase)") }
    await lock.stopRun()
    check(lock.phase == .ready && lock.startLocked, "nach Abbruch gesperrt")
    await lock.startRun()
    check(lock.phase == .ready, "Doppeltipp startet nicht")
    try? await Task.sleep(for: .seconds(CalibrationModel.startLock + 0.3))
    check(!lock.startLocked, "Sperre endet von selbst")
    await lockRun.value
    clock.advance(3700)

    // 12. Lokaler Zwischenspeicher beim Start
    let offline = AppState(client: mock, cache: SettingsCache(url: cacheURL))
    check(offline.settings?.deviceName == "Hydro Bad" && offline.settingsFromCache, "Start aus Zwischenspeicher")
    await offline.reloadSettings()
    check(!offline.settingsFromCache && offline.settings?.settingsRev == app.settings?.settingsRev, "nach Laden vom Gerät bestätigt")
    check(SettingsCache(url: tempDir.appendingPathComponent("fehlt.json")).load() == nil, "fehlende Datei: nil")
    try? FileManager.default.removeItem(at: tempDir)
}

// 13. Seite „Grenzen“: Regler mit zwei Griffen
func thresholdRuleChecks() {
    typealias R = ThresholdRules
    let width = 300.0
    for metric in Metric.allCases {
        let r = R.range(for: metric), st = R.step(for: metric)
        check(r.lowerBound < r.upperBound && st > 0 && st < r.upperBound - r.lowerBound, "\(metric): Bereich und Schritt sinnvoll")
        check(R.scale(for: metric, stored: nil) == r, "\(metric): Skala ohne gespeicherte Grenze")
        for side in [R.Bound.lower, .upper] {
            check(!R.word(for: metric, bound: side).isEmpty, "\(metric): Alltagswort")
            // Jeder Griff bleibt an jeder Stelle auf der Skala und mindestens eine Raststufe vom anderen entfernt
            for other in [nil, r.lowerBound, r.lowerBound + 3 * st, r.upperBound] {
                for x in stride(from: -40.0, through: width + 40, by: 7) {
                    guard let v = R.limit(at: x, bound: side, other: other, metric: metric, scale: r, width: width) else { continue }
                    let gap = other.map { side == .lower ? $0 - v : v - $0 } ?? st
                    let cornered = other == (side == .lower ? r.lowerBound : r.upperBound)
                    check(r.contains(v) && gap >= (cornered ? 0 : st - 1e-9), "\(metric) \(side) bei \(x), Gegenseite \(other as Any): \(v)")
                }
            }
        }
    }
    let water = R.range(for: .waterTempC)
    // Ganz am Rand heißt keine Grenze, der erste Wert der Skala ist eine eigene Stelle
    check(R.limit(at: 0, bound: .lower, other: 26, metric: .waterTempC, scale: water, width: width) == nil, "linker Rand: keine Untergrenze")
    check(R.limit(at: width, bound: .upper, other: 16, metric: .waterTempC, scale: water, width: width) == nil, "rechter Rand: keine Obergrenze")
    check(R.limit(at: R.openStop, bound: .lower, other: 26, metric: .waterTempC, scale: water, width: width) == 10, "Anfang der Skala")
    check(R.position(of: nil, bound: .lower, scale: water, width: width) == 0 && R.position(of: nil, bound: .upper, scale: water, width: width) == width, "offene Griffe am Rand")
    for v in [10, 16.5, 26, 35.0] {
        let x = R.position(of: v, bound: .lower, scale: water, width: width)
        check(R.limit(at: x, bound: .lower, other: nil, metric: .waterTempC, scale: water, width: width) == v, "hin und zurück: \(v)")
    }
    // Gespeicherter Wert außerhalb: Die Skala wächst, der Wert bleibt, was er ist
    let wide = R.scale(for: .ph, stored: Threshold(min: 3.5, max: 9.5))
    check(wide == 3.5...9.5, "gespeicherte Grenzen erweitern die Skala")
    check(R.limit(at: 200, bound: .lower, other: 16.3, metric: .waterTempC, scale: water, width: width) == 15.5, "krumme Gegenseite: gerastet mit Abstand")
    // VoiceOver: Schritt für Schritt bis „keine Grenze“ und zurück
    check(R.stepped(16, up: true, bound: .lower, other: 26, metric: .waterTempC, scale: water) == 16.5, "eine Stufe hoch")
    check(R.stepped(10, up: false, bound: .lower, other: 26, metric: .waterTempC, scale: water) == nil, "unter den Anfang: keine Grenze")
    check(R.stepped(nil, up: true, bound: .lower, other: 26, metric: .waterTempC, scale: water) == 10, "von keiner Grenze zurück auf die Skala")
    check(R.stepped(nil, up: false, bound: .lower, other: 26, metric: .waterTempC, scale: water) == nil, "weiter nach außen geht es nicht")
    check(R.stepped(35, up: true, bound: .upper, other: 16, metric: .waterTempC, scale: water) == nil, "über das Ende: keine Grenze")
    check(R.stepped(nil, up: false, bound: .upper, other: 16, metric: .waterTempC, scale: water) == 35, "oben zurück auf die Skala")
    check(R.stepped(25.5, up: true, bound: .lower, other: 26, metric: .waterTempC, scale: water) == 25.5, "nie an die Gegenseite")
    // Griffwahl
    check(R.grabbed(at: 60, lower: 50, upper: 200, movingRight: true) == .lower && R.grabbed(at: 210, lower: 50, upper: 200, movingRight: false) == .upper, "nächster Griff")
    check(R.grabbed(at: 125, lower: 50, upper: 200, movingRight: true) == nil, "zwischen den Griffen: keiner")
    check(R.grabbed(at: 102, lower: 100, upper: 105, movingRight: false) == .lower && R.grabbed(at: 102, lower: 100, upper: 105, movingRight: true) == .upper, "übereinander: Zugrichtung")
    // Sätze
    check(R.caption(for: .waterTempC, threshold: Threshold(min: 16, max: 26)) == "Gut von 16 bis 26 °C", "Satz mit beiden Grenzen")
    check(R.caption(for: .ecMsCm, threshold: Threshold(min: 1, max: nil)) == "Gut ab 1,0 · nach oben keine Grenze", "Satz ohne Obergrenze, ohne Einheit")
    check(R.caption(for: .airHumidityPct, threshold: Threshold(min: nil, max: 85)) == "Gut bis 85 % · nach unten keine Grenze", "Satz ohne Untergrenze")
    check(R.caption(for: .airTempC, threshold: Threshold()) == "Keine Grenze, keine Warnung", "Satz ohne Grenzen")
    check(R.endWord(for: .ecMsCm, bound: .upper, value: 2) == "zu viel" && R.endWord(for: .airTempC, bound: .lower, value: nil) == "keine Grenze", "Wörter am Rand")
    check(R.spoken(16.5, metric: .waterTempC) == "16,5 °C" && R.spoken(nil, metric: .lux) == "keine Grenze", "gesprochen")
    check(R.snap(0.30000000000000004, metric: .ph) == 0.3, "Rauschen wird gerundet")
    check(R.snap(22.26, metric: .waterTempC) == 22.5, "auf 0,5 °C gerundet")
}
thresholdRuleChecks()

/// Menüaufbau der Einstellungen (N1): Standard und Entwicklermodus getrennt, Sensoren ohne Gerätewert fehlen.
func menuChecks() {
    let std = SettingsMenu.items(mode: .standard, hasSettings: true), dev = SettingsMenu.items(mode: .developer, hasSettings: true)
    check(std == [.herbs, .notifications, .limits, .help, .display], "Standard: fünf Zeilen (Entwurf A)")
    check(dev == [.herbs, .notifications, .data, .dosing, .schedules, .help, .display], "Entwickler: Technik statt „Grenzen“ (Entscheidung 70)")
    for mode in AppMode.allCases {
        check(SettingsMenu.items(mode: mode, hasSettings: false) == [.herbs, .help, .display], "ohne Geräteeinstellungen nur Kräuter, Hilfe und App (\(mode))")
    }
    // Jede Seite ist erreichbar: „Dein Herbs“ über die Karte, der Rest über die Liste
    check(Set(std + dev + [.device]) == Set(SettingsPage.allCases), "keine Seite ohne Weg")
    check(SettingsPage.allCases.allSatisfy { !$0.title.isEmpty && !$0.symbol.isEmpty }, "jede Seite hat Titel und Symbol")

    check(SettingsMenu.dataMetrics(sensors: nil) == SettingsMenu.metricOrder, "ohne Statusangabe alle sieben Messwerte")
    // v1.4 (M1, kein UI): Luftdruck und Wasserstand (Ultraschall) kommen erst mit M2 in die Liste.
    let shownMetrics = Set(Metric.allCases).subtracting([.airPressureHpa, .waterLevelPct])
    check(SettingsMenu.metricOrder.count == shownMetrics.count && Set(SettingsMenu.metricOrder) == shownMetrics, "Reihenfolge deckt alle bisher angezeigten Messwerte ab (neue erst in M2)")
    let status = MetricMap<SensorStatus>([.ph: .notInstalled, .lux: .notInstalled, .waterTempC: .ok, .ecMsCm: .error])
    let shown = SettingsMenu.dataMetrics(sensors: status)
    check(!shown.contains(.ph) && !shown.contains(.lux), "nicht verbaute Sensoren erscheinen nicht")
    check(shown.contains(.ecMsCm) && shown.contains(.waterTempC), "Sensoren mit Fehler oder ok bleiben (Grenzen trotzdem einstellbar)")
    check(shown.first == .waterTempC, "Reihenfolge wie im Dashboard")
    // Seite „Grenzen“: Licht und Säuregrad nur mit gespeicherter Grenze und eingebautem Sensor
    check(SettingsMenu.limitMetrics(sensors: nil, stored: []) == [.waterTempC, .ecMsCm, .airTempC, .airHumidityPct], "Grenzen: vier Regler")
    check(SettingsMenu.limitMetrics(sensors: nil, stored: [.ph, .lux, .levelPct]) == [.waterTempC, .ecMsCm, .airTempC, .airHumidityPct, .lux, .ph], "Grenzen: gespeicherte bleiben abschaltbar")
    check(!SettingsMenu.limitMetrics(sensors: status, stored: [.ph, .lux]).contains(.ph), "Grenzen: ohne Sensor kein Regler")

    var input = SettingsMenu.Summary(notificationsOn: true, calibrated: true, scheduleRows: 3)
    check(SettingsMenu.summary(.notifications, input) == "an", "Kurzfassung Benachrichtigen an")
    input.notificationsOn = false
    check(SettingsMenu.summary(.notifications, input) == "aus", "Kurzfassung Benachrichtigen aus")
    check(SettingsMenu.summary(.dosing, input) == "kalibriert", "Kurzfassung Dosierung")
    input.calibrated = false
    check(SettingsMenu.summary(.dosing, input) == "nicht kalibriert", "Kurzfassung Dosierung unkalibriert")
    check(SettingsMenu.summary(.schedules, input) == "3 Einträge", "Kurzfassung Zeitpläne")
    check(SettingsMenu.limitsSummary(Threshold(min: nil, max: nil)) == "keine Grenze", "Kurzfassung ohne Grenzen")
    check(SettingsMenu.limitsSummary(Threshold(min: 12, max: 28.5)).hasSuffix("bis 28,5") || SettingsMenu.limitsSummary(Threshold(min: 12, max: 28.5)).hasSuffix("bis 28.5"), "Kurzfassung beider Grenzen")
    check(SettingsMenu.limitsSummary(Threshold(min: 5.5, max: nil)).hasPrefix("ab 5"), "Kurzfassung nur Untergrenze")
    check(SettingsMenu.limitsSummary(Threshold(min: nil, max: 30)) == "bis 30", "Kurzfassung nur Obergrenze")
}

// MARK: C82 Meine Kräuter

func herbChecks() {
    func day(_ text: String) -> HerbDay { HerbDay(text)! }
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    check(HerbRules.ageText(planted: day("2026-12-29"), today: day("2026-12-29")) == "Heute eingesetzt", "Kräuter: heute")
    check(HerbRules.ageText(planted: day("2026-12-28"), today: day("2026-12-29")) == "1 Tag im Turm", "Kräuter: Einzahl")
    check(HerbRules.ageText(planted: day("2026-12-11"), today: day("2026-12-29")) == "18 Tage im Turm", "Kräuter: Mehrzahl")
    check(HerbRules.ageText(planted: day("2027-01-02"), today: day("2026-12-29")) == "Heute eingesetzt", "Kräuter: Zukunft zählt nicht negativ")
    check(day("2028-02-28").days(until: day("2028-03-01")) == 2, "Kräuter: Schaltjahr")
    // Der 28.03.2027 hat in Berlin nur 23 Stunden, der 31.10.2027 hat 25.
    let spring = HerbDay(at("2027-03-27T23:30:00Z"), timeZone: berlin), after = HerbDay(at("2027-03-28T22:30:00Z"), timeZone: berlin)
    check(spring.text == "2027-03-28" && after.text == "2027-03-29" && spring.days(until: after) == 1, "Kräuter: Beginn der Sommerzeit")
    let autumn = HerbDay(at("2027-10-30T22:30:00Z"), timeZone: berlin), late = HerbDay(at("2027-10-31T22:30:00Z"), timeZone: berlin)
    check(autumn == late && autumn.text == "2027-10-31", "Kräuter: Ende der Sommerzeit, 24 h später noch derselbe Tag")
    for zone in ["Europe/Berlin", "Pacific/Auckland", "America/Sao_Paulo", "Pacific/Honolulu"].compactMap({ TimeZone(identifier: $0) }) {
        check(HerbDay(day("2027-03-28").noon(timeZone: zone), timeZone: zone) == day("2027-03-28"), "Kräuter: Tag bleibt in \(zone.identifier)")
    }
    check(HerbDay("2026-02-30") == nil && HerbDay("gestern") == nil && HerbDay("2026-12") == nil, "Kräuter: kein echter Tag")

    let name = "herb-tests-\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let store = HerbStore(defaults: defaults)
    check(store.herbs.isEmpty, "Kräuter: anfangs leer")
    store.add(.basil, planted: day("2026-12-11")); store.add(.basil, planted: day("2026-12-11")); store.add(.dill, planted: day("2026-12-29"))
    check(store.herbs.count == 3 && Set(store.herbs.map(\.id)).count == 3, "Kräuter: dasselbe Kraut zweimal")
    check(HerbStore(defaults: defaults).herbs == store.herbs, "Kräuter: Neustart")
    var second = store.herbs[1]
    second.kind = Herb.thyme.rawValue; second.planted = day("2026-12-20")
    store.update(second)
    check(store.herbs.map(\.name) == ["Basilikum", "Thymian", "Dill"], "Kräuter: Ändern behält die Reihenfolge")
    store.remove(store.herbs[0].id)
    check(HerbStore(defaults: defaults).herbs.map(\.name) == ["Thymian", "Dill"], "Kräuter: Entfernen gespeichert")

    // Neuere App-Version: unbekanntes Kraut und unbekanntes Feld
    let id = UUID().uuidString
    defaults.set(Data(#"{"version":2,"herbs":[{"id":"\#(id)","kind":"chives","planted":"2026-12-01","note":"x"}]}"#.utf8), forKey: HerbRules.storageKey)
    let newer = HerbStore(defaults: defaults)
    check(newer.herbs.first?.herb == nil && newer.herbs.first?.name == "Anderes Kraut", "Kräuter: Unbekanntes bleibt sichtbar")
    newer.add(.oregano, planted: day("2026-12-29"))
    check(HerbStore(defaults: defaults).herbs.map(\.kind) == ["chives", "oregano"], "Kräuter: Unbekanntes übersteht das Speichern")
    let broken = Data("kaputt".utf8)
    defaults.set(broken, forKey: HerbRules.storageKey)
    check(HerbStore(defaults: defaults).herbs.isEmpty && defaults.data(forKey: HerbRules.unreadableKey) == broken, "Kräuter: Unlesbares wird aufgehoben")

    check(SettingsMenu.summary(.herbs, SettingsMenu.Summary()) == "" && SettingsMenu.summary(.herbs, SettingsMenu.Summary(herbs: 4)) == "4", "Kurzfassung Kräuter")
    check(Herb.allCases.count == 6, "Kräuter: sechs aus Entscheidung 22")
}
herbChecks()

// MARK: C07

@MainActor
func c07Checks() async {
    let (_, app) = await makeEnvironment(TestClock())
    guard let device = app.settings else { check(false, "C07: Einstellungen geladen"); return }

    // Zeitplan: Start = Ende (Entscheidung 37)
    var same = device
    same.schedules.circulation[0].endLocal = same.schedules.circulation[0].startLocal
    check(SettingsRules.issues(in: same).map(\.field) == ["schedules.circulation.time"], "Start = Ende: Sichern gesperrt")

    // Zeitumstellung: „Nächster Lauf“ ist eine Uhrzeit, keine Sekundenzahl ab Tagesbeginn
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    var cal = Calendar(identifier: .gregorian); cal.timeZone = berlin
    let row = CirculationSchedule(id: "c1", enabled: true, days: Weekday.week, startLocal: "06:00", endLocal: "22:00")
    for (month, day) in [(3, 28), (10, 31)] {
        let midnight = cal.date(from: DateComponents(year: 2027, month: month, day: day))!
        let next = CirculationPlan.nextRun([row], after: midnight, timeZone: berlin)
        let parts = next.map { cal.dateComponents([.day, .hour, .minute], from: $0) }
        check(parts?.day == day && parts?.hour == 6 && parts?.minute == 0, "\(day).\(month).2027: nächster Lauf 06:00 (\(parts?.hour ?? -1) Uhr)")
        check(next.map { CirculationPlan.wantsPump([row], at: $0, timeZone: berlin) } == true, "\(day).\(month).2027: nextRun und phase einig")
    }

    // Unbekannte Felder in Zeitplanzeilen überleben das Ändern
    if case .object(var root) = json(device), case .object(var schedules)? = root["schedules"] {
        for list in ["circulation", "dosing"] {
            guard case .array(var rows)? = schedules[list], case .object(var first) = rows[0] else { check(false, "C07: \(list)"); continue }
            first["x"] = .number(5)
            if list == "circulation" { first["cycle"] = .object(["on_s": .number(900), "off_s": .number(4500), "y": .string("neu")]) }
            rows[0] = .object(first)
            schedules[list] = .array(rows)
        }
        root["schedules"] = .object(schedules)
        let data = try! APICoding.encoder().encode(JSONValue.object(root))
        let loaded = try! APICoding.decoder().decode(DeviceSettings.self, from: data)
        var edited = loaded
        edited.schedules.circulation[0].days = [.mon]
        edited.schedules.dosing[0].days = [.tue]
        let patch = json(try! SettingsRules.patch(SettingsRules.changes(from: loaded, to: edited), settingsRev: 1))
        func first(_ list: String) -> JSONValue? {
            if case .array(let rows)? = patch["schedules"]?[list] { rows.first } else { nil }
        }
        check(first("circulation")?["x"]?.int == 5, "unbekanntes Feld der Pumpen-Zeile bleibt")
        check(first("circulation")?["cycle"]?["y"]?.string == "neu", "unbekanntes Feld im Zyklus bleibt")
        check(first("dosing")?["x"]?.int == 5, "unbekanntes Feld der Dosier-Zeile bleibt")
        check(first("circulation")?["days"] != nil && first("circulation")?["cycle"]?["on_s"]?.int == 900, "bekannte Felder weiter vorhanden")
    } else { check(false, "C07: Einstellungen als JSON") }

    // Eingaben während des Sicherns bleiben
    let slow = MockDeviceClient(latency: .milliseconds(80), timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
    let slowApp = AppState(client: slow, cache: nil)
    await slowApp.loadInitialData()
    let model = SettingsModel(app: slowApp)
    model.draft?.deviceName = "Erster Name"
    let saving = Task { await model.save() }
    while !model.isSaving { await Task.yield() }
    model.draft?.thresholds[.waterTempC] = Threshold(min: 17, max: 24)
    await saving.value
    check(slowApp.settings?.deviceName == "Erster Name", "erste Änderung gesichert")
    check(model.draft?.thresholds[.waterTempC] == Threshold(min: 17, max: 24) && model.changes.count >= 1, "Änderung während des Sicherns bleibt ungesichert stehen")

    // Zahlenfeld: Komma und Punkt, kein Tausenderpunkt
    check(SettingsRules.parseLimit("2.4") == .value(2.4) && SettingsRules.parseLimit("2,4") == .value(2.4), "„2.4“ und „2,4“ ergeben 2,4")
    check(SettingsRules.parseLimit("1.234") == .value(1.234) && SettingsRules.parseLimit("1.234,5") == .invalid, "kein Tausendertrennzeichen")
    check(SettingsRules.parseLimit(" ") == .empty && SettingsRules.parseLimit("-3") == .value(-3) && SettingsRules.parseLimit("abc") == .invalid, "leer, negativ, Unsinn")
    check(SettingsRules.parseLimit(SettingsRules.limitText(10000)) == .value(10000), "Anzeige ↔ Eingabe bei 10000")
    check(SettingsRules.limitHint(.value(24), metric: .ecMsCm) != nil && SettingsRules.limitHint(.value(2.4), metric: .ecMsCm) == nil && SettingsRules.limitHint(.invalid, metric: .ph) != nil, "Hinweis bei ungewöhnlich und unlesbar")
    model.discard()
    model.draft?.deviceName = "X"
    model.setInvalidInput("ecMsCm.Max", true)
    check(!model.canSave, "unlesbare Eingabe sperrt Sichern")
    model.discard()
    check(model.invalidInputs.isEmpty, "Verwerfen hebt die Sperre auf")

    // Hinweise zum Pumpenplan
    var off = row; off.enabled = false
    var noDays = row; noDays.days = []
    check(SettingsRules.circulationWarning([row]) == nil && SettingsRules.circulationWarning([off, noDays]) != nil && SettingsRules.circulationWarning([]) != nil, "Warnung „läuft nie“")
    check(SettingsRules.cycleSummary(CirculationCycle(onS: 900, offS: 4500)) == "15 min an, 75 min aus" && SettingsRules.cycleSummary(nil) == nil, "Zyklus in der Zeile")

    // Gerätewechsel verwirft den Entwurf (seit C02, hier festgehalten)
    model.draft?.deviceName = "Altes Gerät"
    slowApp.replaceClient(MockDeviceClient(latency: .zero, liveInterval: .seconds(60)), cache: nil)
    model.syncFromApp()
    check(model.draft == nil && !model.hasChanges, "neues Gerät: Entwurf verworfen")

    // Zurück auf Werk setzt den Düngernamen zurück (Entscheidung 54, seit C05 im Mock)
    var named = SettingsPatch(settingsRev: app.settings!.settingsRev)
    named.setStepsPerMl(150)
    named.setFertilizerName("Mein Dünger")
    app.adoptSettings(try! await app.client.updateSettings(named))
    check(app.settings?.dosing.fertilizerName == "Mein Dünger", "eigener Dünger gesetzt")
    _ = await CalibrationModel(app: app, maxAttempts: 2).resetToFactory()
    check(app.settings?.dosing.fertilizerName == "Herbs-Dünger", "Zurück auf Werk: Werksname (\(app.settings?.dosing.fertilizerName ?? "-"))")
}
menuChecks()

// 14. C04: Kalibrierlauf mit gestörter Verbindung
@MainActor
func calibrationSafetyChecks() async {
    typealias S = ScriptedDeviceClient
    func setUp() async -> (TestClock, MockDeviceClient, S, AppState, CalibrationModel) {
        let clock = TestClock()
        let mock = MockDeviceClient(clock: { clock.read() }, latency: .zero, timeoutDelay: .milliseconds(10), liveInterval: .seconds(60))
        _ = try? await mock.control(ControlRequest(command: .circulationSet(.on)))
        let device = S(base: mock)
        let app = AppState(client: device)
        await app.loadInitialData()
        return (clock, mock, device, app, CalibrationModel(app: app, maxAttempts: 2))
    }
    func running(_ m: CalibrationModel) -> Bool { if case .running = m.phase { true } else { false } }
    func until(_ s: Double = 6, _ condition: () -> Bool) async { for _ in 0..<Int(s * 50) where !condition() { try? await Task.sleep(for: .milliseconds(20)) } }

    // a) Abbruch gescheitert: Die Anzeige bleibt „läuft“, der zweite Abbruch wirkt.
    do {
        let (_, _, d, _, m) = await setUp()
        let run = Task { await m.startRun() }
        await until { running(m) && !m.control.isSending }
        d.script[.control] = [.fail(.timeout), .fail(.timeout)]
        await m.stopRun()
        check(running(m), "Abbruch gescheitert: bleibt „läuft“ (\(m.phase))")
        check(m.control.feedback?.kind == .failure, "und sagt es")
        await m.stopRun()
        check(m.phase == .ready, "zweiter Abbruch wirkt (\(m.phase))")
        await run.value
        check(m.phase == .ready, "Abbruch führt nie zu „Menge ablesen“")
    }
    // b) Lauf endet vorzeitig (Stopp von einem zweiten Gerät): keine Messung.
    do {
        let (clock, mock, _, _, m) = await setUp()
        let run = Task { await m.startRun() }
        await until { running(m) && !m.control.isSending }
        clock.advance(12)
        _ = try? await mock.control(ControlRequest(command: .dosingStop))
        await run.value
        check(m.phase == .ready, "vorzeitig beendet: keine Messung (\(m.phase))")
    }
    // c) Antwort auf den Start zweimal verloren: Der Lauf ist sichtbar und lässt sich abbrechen.
    do {
        let (_, _, d, app, m) = await setUp()
        d.script[.control] = [.lostAnswer, .lostAnswer]
        let run = Task { await m.startRun() }
        await until(3) { d.count(.control) == 2 && !m.control.isSending }
        check(running(m), "Antwort verloren: Anzeige „läuft“ (\(m.phase))")
        await m.stopRun()
        check(app.state?.actuators.dosing.state == .idle && m.phase == .ready, "Abbrechen hält die Pumpe an")
        await run.value
    }
    // c2) Der Start kam nie an: kein Messen, keine Endlosschleife, Grund steht da.
    do {
        let (_, _, d, _, m) = await setUp()
        d.script[.control] = [.fail(.timeout), .fail(.timeout)]
        let events = d.count(.events)
        await m.startRun()
        check(m.phase == .ready && m.runProblem?.contains("Unklar") == true, "nie gestartet: \(m.runProblem ?? "-")")
        check(d.count(.events) == events, "ohne Auftragsnummer keine Ereignisabfragen")
    }
    // d) Zustand bleibt aus: „nicht mehr läuft“ darf nicht geraten werden.
    do {
        let (clock, _, d, _, m) = await setUp()
        let run = Task { await m.startRun() }
        await until { running(m) && !m.control.isSending }
        d.always[.state] = .fail(.timeout)
        d.always[.events] = .fail(.timeout)
        try? await Task.sleep(for: .seconds(2.5))
        check(running(m), "ohne Verbindung bleibt „läuft“ (\(m.phase))")
        d.always = [:]
        clock.advance(60)
        await run.value
        check(m.phase == .measuring, "Verbindung zurück, Lauf vollständig: Messung (\(m.phase))")
    }
    // e) Gerätewechsel: Der Wert der alten Pumpe geht nicht an das neue Gerät.
    do {
        let (clock, _, _, app, m) = await setUp()
        let run = Task { await m.startRun() }
        await until { running(m) && !m.control.isSending }
        clock.advance(60)
        await run.value
        m.measuredText = "14,3"; m.fertilizerName = "Test"
        let other = S(base: MockDeviceClient(latency: .zero, liveInterval: .seconds(60)))
        app.replaceClient(other, cache: nil)
        await until { app.settings != nil }
        await m.save()
        check(other.count(.updateSettings) == 0, "Kalibrierwert geht nicht an ein anderes Gerät")
        check({ if case .done = m.phase { false } else { true } }(), "und gilt nicht als gesichert (\(m.phase))")
        app.stop()
    }
    // f) Wechsel während des Sicherns mit Konflikt: keine Wiederholung am neuen Gerät, alter Stand nicht übernommen.
    do {
        let (_, _, d, app, m) = await setUp()
        var patch = SettingsPatch(settingsRev: app.settings!.settingsRev)
        patch.setStepsPerMl(150)
        app.adoptSettings(try! await d.updateSettings(patch))
        d.script[.updateSettings] = [.hold]
        let reset = Task { await m.resetToFactory() }
        await until { d.isHolding(.updateSettings) }
        let other = S(base: MockDeviceClient(latency: .zero, liveInterval: .seconds(60)))
        app.replaceClient(other, cache: nil)
        d.release(.updateSettings, .fail(.api(409, "rev_conflict")))
        let result = await reset.value
        check(other.count(.updateSettings) == 0 && result != nil, "Zurück auf Werk: nichts ans neue Gerät")
        app.stop()
    }
}

await run()
await calibrationSafetyChecks()
await c07Checks()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
