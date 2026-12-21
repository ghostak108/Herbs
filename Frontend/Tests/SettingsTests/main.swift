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
        check(error.code == "validation_failed" && SettingsRules.message(for: error).contains("dosing.max_per_hour_ml"), "422 mit Feld: \(SettingsRules.message(for: error))")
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
    wiz.back(); check(wiz.stepNumber == 2, "zurück zu Schritt 2")

    // 11. Kalibrierlauf abgelehnt (Pumpe belegt)
    clock.advance(3700)
    _ = try? await mock.control(ControlRequest(command: .dosingStart(volumeMl: 2)))
    let cal2 = CalibrationModel(app: app, maxAttempts: 2)
    await cal2.startRun()
    check(cal2.phase == .ready && cal2.control.feedback?.kind == .failure, "Lauf bei belegter Pumpe: \(cal2.control.feedback?.text ?? "-")")
    await cal2.stopRun()
    clock.advance(30)

    // 12. Lokaler Zwischenspeicher beim Start
    let offline = AppState(client: mock, cache: SettingsCache(url: cacheURL))
    check(offline.settings?.deviceName == "Hydro Bad" && offline.settingsFromCache, "Start aus Zwischenspeicher")
    await offline.reloadSettings()
    check(!offline.settingsFromCache && offline.settings?.settingsRev == app.settings?.settingsRev, "nach Laden vom Gerät bestätigt")
    check(SettingsCache(url: tempDir.appendingPathComponent("fehlt.json")).load() == nil, "fehlende Datei: nil")
    try? FileManager.default.removeItem(at: tempDir)
}

// 13. Grenzwerte im Standardmodus (Slider-Regeln)
func thresholdRuleChecks() {
    for metric in Metric.allCases {
        let r = ThresholdRules.range(for: metric), st = ThresholdRules.step(for: metric)
        check(r.lowerBound < r.upperBound && st > 0 && st < r.upperBound - r.lowerBound, "\(metric): Bereich und Schritt sinnvoll")
        for side in [ThresholdRules.Bound.lower, .upper] {
            check(!ThresholdRules.word(for: metric, bound: side).isEmpty, "\(metric): Alltagswort")
            let v = ThresholdRules.startValue(for: metric, bound: side, other: nil)
            check(r.contains(v), "\(metric): Startwert im Bereich")
        }
    }
    // Gegenseite begrenzt den Slider; ein vorhandener Wert außerhalb erweitert ihn
    let lowerRange = ThresholdRules.sliderRange(for: .waterTempC, bound: .lower, current: 16, other: 26)
    check(lowerRange.upperBound == 26 && lowerRange.lowerBound == 10, "Untergrenze endet an der Obergrenze")
    let upperRange = ThresholdRules.sliderRange(for: .waterTempC, bound: .upper, current: 26, other: 16)
    check(upperRange.lowerBound == 16 && upperRange.upperBound == 35, "Obergrenze beginnt an der Untergrenze")
    let wide = ThresholdRules.sliderRange(for: .ph, bound: .upper, current: 9.5, other: nil)
    check(wide.upperBound == 9.5, "vorhandener Wert außerhalb erweitert den Bereich")
    // Startwert passt zur Gegenseite, nie Min über Max
    let s = ThresholdRules.startValue(for: .waterTempC, bound: .upper, other: 30)
    check(s >= 30, "Obergrenze nicht unter der Untergrenze")
    let s2 = ThresholdRules.startValue(for: .waterTempC, bound: .lower, other: 12)
    check(s2 <= 12, "Untergrenze nicht über der Obergrenze")
    check(ThresholdRules.snap(0.30000000000000004, metric: .ph) == 0.3, "Rauschen wird gerundet")
    check(ThresholdRules.snap(22.26, metric: .waterTempC) == 22.5, "auf 0,5 °C gerundet")
}
thresholdRuleChecks()

/// Menüaufbau der Einstellungen (N1): Standard und Entwicklermodus getrennt, Sensoren ohne Gerätewert fehlen.
func menuChecks() {
    let std = SettingsMenu.items(mode: .standard, hasSettings: true, hasFertilizer: true)
    check(std == [.connection, .device, .fertilizer, .notifications, .display], "Standard: kurze Liste in fester Reihenfolge")
    let dev = SettingsMenu.items(mode: .developer, hasSettings: true, hasFertilizer: true)
    check(dev == [.connection, .device, .fertilizer, .notifications, .data, .dosing, .schedules, .display], "Entwickler: Technik vor Ansicht")
    check(!std.contains(.data) && !std.contains(.dosing) && !std.contains(.schedules), "Standard zeigt keine Technikseiten")
    check(!SettingsMenu.items(mode: .standard, hasSettings: true, hasFertilizer: false).contains(.fertilizer), "ohne Düngerquelle keine Zeile Dünger")
    check(!SettingsMenu.items(mode: .developer, hasSettings: true, hasFertilizer: false).contains(.fertilizer), "auch im Entwicklermodus ohne Düngerquelle keine Zeile")
    for mode in AppMode.allCases {
        check(SettingsMenu.items(mode: mode, hasSettings: false, hasFertilizer: true) == [.connection, .display], "ohne Geräteeinstellungen nur Verbindung und Ansicht (\(mode))")
        let list = SettingsMenu.items(mode: mode, hasSettings: true, hasFertilizer: true)
        check(Set(list).count == list.count, "keine Seite doppelt (\(mode))")
    }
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

    var input = SettingsMenu.Summary(connection: "Verbunden", deviceName: "Herbs", fertilizerName: "Herbs-Dünger", notificationsOn: true,
                                     metricCount: 5, calibrated: true, scheduleRows: 3, developer: false)
    check(SettingsMenu.summary(.connection, input) == "Verbunden", "Kurzfassung Verbindung")
    check(SettingsMenu.summary(.device, input) == "Herbs", "Kurzfassung Name")
    check(SettingsMenu.summary(.fertilizer, input) == "Herbs-Dünger", "Kurzfassung Dünger")
    check(SettingsMenu.summary(.notifications, input) == "an", "Kurzfassung Benachrichtigen an")
    input.notificationsOn = false
    check(SettingsMenu.summary(.notifications, input) == "aus", "Kurzfassung Benachrichtigen aus")
    check(SettingsMenu.summary(.data, input) == "5 Messwerte", "Kurzfassung Messwerte")
    input.metricCount = 1
    check(SettingsMenu.summary(.data, input) == "1 Messwert", "Einzahl bei einem Messwert")
    check(SettingsMenu.summary(.dosing, input) == "kalibriert", "Kurzfassung Dosierung")
    input.calibrated = false
    check(SettingsMenu.summary(.dosing, input) == "nicht kalibriert", "Kurzfassung Dosierung unkalibriert")
    check(SettingsMenu.summary(.schedules, input) == "3 Einträge", "Kurzfassung Zeitpläne")
    check(SettingsMenu.summary(.display, input) == "Standard", "Kurzfassung Ansicht Standard")
    input.developer = true
    check(SettingsMenu.summary(.display, input) == "Entwicklermodus", "Kurzfassung Ansicht Entwickler")
    check(SettingsMenu.limitsSummary(Threshold(min: nil, max: nil)) == "keine Grenze", "Kurzfassung ohne Grenzen")
    check(SettingsMenu.limitsSummary(Threshold(min: 12, max: 28.5)).hasSuffix("bis 28,5") || SettingsMenu.limitsSummary(Threshold(min: 12, max: 28.5)).hasSuffix("bis 28.5"), "Kurzfassung beider Grenzen")
    check(SettingsMenu.limitsSummary(Threshold(min: 5.5, max: nil)).hasPrefix("ab 5"), "Kurzfassung nur Untergrenze")
    check(SettingsMenu.limitsSummary(Threshold(min: nil, max: 30)) == "bis 30", "Kurzfassung nur Obergrenze")
}
menuChecks()

await run()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
