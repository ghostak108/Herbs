import Foundation

// Decode-Test: liest alle Fixtures mit den App-Modellen und prüft den MockDeviceClient.
// Aufruf: run-decode-tests.sh (übergibt den Fixtures-Ordner als Argument).

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() {
        failures += 1
        print("  FEHLER: \(message)")
    }
}

guard CommandLine.arguments.count > 1 else {
    print("Aufruf: decode-tests <Fixtures-Ordner>")
    exit(2)
}
let fixtureRoot = URL(fileURLWithPath: CommandLine.arguments[1])

// MARK: 1. Fixtures dekodieren (und per Round-Trip Encode → Decode prüfen)

typealias Check = (Data) throws -> Void

func model<T: Codable & Equatable>(_ type: T.Type, _ extra: ((T) -> Void)? = nil) -> Check {
    return { data in
        let value = try APICoding.decoder().decode(T.self, from: data)
        let again = try APICoding.decoder().decode(T.self, from: try APICoding.encoder().encode(value))
        check(value == again, "\(T.self): Round-Trip nicht gleich")
        extra?(value)
    }
}

let fixtures: [String: Check] = [
    "rest/info.json": model(DeviceInfo.self) { check($0.apiVersion == 1 && $0.pairingRequired, "info Inhalt") },
    "rest/pair_request.json": model(PairRequest.self) { check($0.clientName == "Noahs iPhone", "pair_request") },
    "rest/pair_response.json": model(PairResponse.self) { check($0.token.count == 64, "Token 64 Zeichen") },
    "rest/state.json": model(DeviceState.self) { s in
        check(s.measurements.ph == nil, "ph ist nil")
        check(s.autoDosing == nil, "ältere Geräte: kein auto_dosing")
        check(s.sensorStatus[.ph] == .notInstalled, "ph not_installed")
        check(s.measurements.waterTempC == 26.4 && s.measurements.lux == 12000, "Messwerte")
        check(s.actuators.circulation.mode == .auto && s.actuators.circulation.reason == .schedule, "Pumpe")
        check(s.actuators.dosing.jobId == nil && s.actuators.dosing.calibrated, "Dosierung")
        check(s.alarms.count == 1 && s.alarms[0].code == "water_temp_C_high" && s.alarms[0].limit == 26.0, "Alarm")
        check(s.device.wifiRssiDbm == -61 && s.device.sdFreeMb == 14210 && s.device.heapFreeKb == 142, "device")
        check(s.timeUtc == Date(timeIntervalSince1970: 1797243_330), "Zeitstempel 2026-12-14T10:15:30Z")
    },
    "rest/state_degraded.json": model(DeviceState.self) { s in
        check(s.measurements.airTempC == nil && s.measurements.ecMsCm == nil, "null-Werte")
        check(s.sensorStatus[.airTempC] == .error && s.sensorStatus[.ecMsCm] == .missing && s.sensorStatus[.lux] == .stale, "Status")
        check(s.timeSource == .none && !s.timeValid, "Zeit ungültig")
        check(s.actuators.circulation.mode == .failsafe && s.actuators.dosing.state == .blocked, "Failsafe/blocked")
        check(!s.actuators.circulation.on && s.actuators.circulation.reason == .dryRunProtection, "leerer Tank geht vor Failsafe")
        check(s.actuators.dosing.jobId == nil, "job_id nur bei running")
        check(s.alarms.last?.code == "something_unknown" && s.alarms.last?.severity == .unknown, "unbekannter Alarm")
    },
    "rest/history.json": model(HistoryResponse.self) { h in
        check(h.resS == 300 && h.points.count == 2 && h.fields == ["water_temp_C", "ec_mS_cm"], "history Kopf")
        check(h.points[0][.waterTempC]?.avg == 21.0 && h.points[0][.ecMsCm]?.max == 1.64, "Bucket 0")
        check(h.points[1][.ecMsCm] == nil && h.points[1][.waterTempC] != nil, "Lücke als nil")
    },
    "rest/events.json": model(EventsResponse.self) { e in
        check(e.events.count == 1 && e.events[0].type == "dosing_finished", "Ereignis")
        check(e.events[0].eventId == "e-000118", "v1.5: Ereigniskennung")
        check(e.events[0].data["dosed_ml"]?.double == 2.0 && e.events[0].data["aborted"]?.bool == false, "Ereignisdaten")
    },
    "rest/settings.json": model(DeviceSettings.self) { s in
        check(s.settingsRev == 7 && s.timezone == "Europe/Berlin", "settings Kopf")
        check(s.thresholds[.waterTempC]?.max == 26 && s.thresholds[.ph]?.min == nil, "Schwellwerte")
        check(s.thresholds[.levelPct]?.min == 20 && s.thresholds[.levelPct]?.max == nil, "Füllstand-Schwelle")
        check(s.dosing.stepsPerMl == 140 && s.hardLimits.maxCalibrationSteps == 5000, "Dosierung/hard_limits")
        check(s.dosing.calibrationSource == .factory && s.dosing.fertilizerName == "Herbs-Dünger" && s.dosing.factoryStepsPerMl == 140, "v1.3: Werkskalibrierung")
        check(s.schedules.circulation[0].days.count == 7 && s.schedules.dosing[0].days == [.mon, .wed, .fri], "Zeitpläne")
        check(s.schedules.circulation[0].cycle == nil, "ältere Geräte ohne cycle = Dauerbetrieb im Fenster")
        check(s.logging.intervalS == 10, "Logging")
        check(s.hardLimits.maxPerDayMl == nil && s.hardLimits.maxRunS == nil, "älteres Gerät ohne v1.5-Grenzen")
    },
    "rest/settings_user_calibration.json": model(DeviceSettings.self) { s in
        check(s.dosing.calibrationSource == .user && s.dosing.stepsPerMl == 152.5 && s.dosing.fertilizerName == "Mein Dünger", "v1.3: Nutzerkalibrierung")
        check(s.dosing.factoryStepsPerMl == 140, "Werkswert bleibt lesbar")
    },
    "rest/settings_cycle.json": model(DeviceSettings.self) { s in
        check(s.dosing.calibrationSource == nil && s.dosing.fertilizerName == nil && s.dosing.factoryStepsPerMl == nil, "älteres Gerät ohne v1.3-Felder")
        let row = s.schedules.circulation[0]
        check(row.cycle == CirculationCycle(onS: 900, offS: 4500), "cycle gelesen (on_s 900, off_s 4500)")
        check(row.startLocal == "06:00" && row.endLocal == "21:00", "Fenster mit Zyklus")
        // Round-Trip: cycle bleibt erhalten; ohne cycle wird kein Feld (auch kein null) geschrieben.
        let encoded = String(data: try! APICoding.encoder().encode(row), encoding: .utf8) ?? ""
        check(encoded.contains("\"on_s\"") && encoded.contains("\"off_s\""), "cycle wird geschrieben")
        var plain = row; plain.cycle = nil
        let plainText = String(data: try! APICoding.encoder().encode(plain), encoding: .utf8) ?? ""
        check(!plainText.contains("cycle"), "ohne cycle kein Feld im JSON")
    },
    "rest/settings_patch.json": { data in
        // Der Patch ist partiell: als Wörterbuch lesen und aus SettingsPatch nachbauen, Ergebnis muss gleich sein.
        let expected = try APICoding.decoder().decode(JSONValue.self, from: data)
        var patch = SettingsPatch(settingsRev: 7)
        patch.setDeviceName("Hydro Küche")
        patch.setThreshold(.waterTempC, max: .set(25))
        let built = try JSONValue(encoding: patch)
        check(built == expected, "SettingsPatch erzeugt exakt die Fixture")
        var clear = SettingsPatch(settingsRev: 7)
        clear.setThreshold(.levelPct, min: .clear)
        let cleared = try JSONValue(encoding: clear)
        check(cleared["thresholds"]?["level_pct"]?["min"]?.isNull == true, "Patch löscht per null")
    },
    "rest/control_circulation_set.json": model(ControlRequest.self) { check($0.command == .circulationSet(.on), "circulation_set") },
    "rest/control_circulation_response.json": model(ControlResponse.self) { check($0.circulation?.on == true && $0.circulation?.mode == .on, "Ack") },
    "rest/control_dosing_start.json": model(ControlRequest.self) { check($0.command == .dosingStart(volumeMl: 2.5), "dosing_start") },
    "rest/control_dosing_start_response.json": model(ControlResponse.self) { check($0.jobId == "d-0043" && $0.estimatedDurationS == 3.5, "Job") },
    "rest/control_dosing_stop.json": model(ControlRequest.self) { check($0.command == .dosingStop, "dosing_stop") },
    "rest/control_dosing_stop_response.json": model(ControlResponse.self) { check($0.dosedMl == 1.1, "dosed_ml") },
    "rest/control_dosing_calibrate.json": model(ControlRequest.self) { check($0.command == .dosingCalibrate(steps: 2000), "dosing_calibrate") },
    "errors/volume_out_of_range.json": model(APIErrorBody.self) { e in
        check(e.error.code == "volume_out_of_range" && e.error.details?["max"]?.double == 5, "Details")
        check(DeviceError.api(status: 422, body: e).germanMessage.contains("Menge"), "deutscher Text")
    },
    "errors/dosing_limit_reached.json": model(APIErrorBody.self) { check($0.error.details == nil, "details optional") },
    "errors/dry_run_protection.json": model(APIErrorBody.self) { check($0.error.code == "dry_run_protection", "Code") },
    "errors/rev_conflict.json": model(APIErrorBody.self) { check($0.settings?.settingsRev == 8, "Einstellungen im Konflikt-Body") },
    "errors/too_many_attempts.json": model(APIErrorBody.self) { check($0.error.details?["retry_after_s"]?.int == 30, "retry_after_s") },
    "errors/unknown_code.json": model(APIErrorBody.self) { e in
        let text = DeviceError.api(status: 500, body: e).germanMessage
        check(text.contains("500") && text.contains("flux_capacitor_overheated"), "unbekannter Code zeigt Status und Code")
    },
    "ws/hello.json": model(WSMessage.self) { check($0.payload == .hello(WSHello(apiVersion: 1, stateIntervalS: 2)), "hello") },
    "ws/state.json": model(WSMessage.self) { m in
        if case .state(let s) = m.payload { check(s.measurements.levelPct == 78, "state in WS") } else { check(false, "state erwartet") }
    },
    "ws/event_alarm_raised.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.type == "alarm_raised" && e.data["limit"]?.double == 26, "alarm_raised") } else { check(false, "event erwartet") }
    },
    "ws/event_dosing_finished.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data["job_id"]?.string == "d-0043", "dosing_finished") } else { check(false, "event erwartet") }
    },
    "rest/settings_auto.json": model(DeviceSettings.self) { s in
        check(s.autoDosing?.isComplete == true && s.autoDosing?.targetEcMsCm == 1.3 && s.autoDosing?.mixWaitS == 120, "auto_dosing gelesen")
        check(s.phGuard == PhGuard(min: 5.0, max: 7.0), "ph_guard gelesen")
    },
    "rest/state_auto.json": model(DeviceState.self) { s in
        check(s.measurements.ph == 6.1 && s.sensorStatus[.ph] == .ok, "pH mit Wert")
        check(s.autoDosing?.state == .waitingMix && s.autoDosing?.reason == nil && s.autoDosing?.nextCheckUtc != nil, "waiting_mix")
        check(s.autoDosing?.dosedTodayMl == 7.0 && s.autoDosing?.lastDoseUtc != nil, "heute / zuletzt")
        check(s.actuators.dosing.dosedTodayMl == s.autoDosing?.dosedTodayMl, "Tagesmenge an beiden Stellen gleich")
    },
    "rest/state_climate.json": model(DeviceState.self) { s in
        check(s.measurements.airPressureHpa == 1013.2 && s.sensorStatus[.airPressureHpa] == .ok, "v1.4: Luftdruck mit Wert")
        check(s.measurements.waterLevelPct == 64 && s.sensorStatus[.waterLevelPct] == .ok && s.measurements.levelPct == 78, "v1.4: Wasserstand stufenlos, Schwimmer bleibt")
        check(s.climate?.state == .idle && s.climate?.reason == nil && s.climate?.effect == ClimateEffect.none, "climate idle")
        check(s.measurements[.airPressureHpa] == 1013.2 && Metric.airPressureHpa.unit == "hPa" && Metric.waterLevelPct.unit == "%", "Metric-Zugriff und Einheit")
    },
    "rest/state_climate_blocked.json": model(DeviceState.self) { s in
        check(s.climate?.state == .blocked && s.climate?.reason == .dryRunProtection, "climate blocked (dry_run_protection)")
        check(!s.actuators.circulation.on && s.actuators.circulation.reason == .dryRunProtection && s.alarms[0].code == "level_empty", "leerer Tank: Pumpe aus, Alarm")
    },
    "rest/state_climate_sensor_error.json": model(DeviceState.self) { s in
        check(s.measurements.airPressureHpa == nil && s.sensorStatus[.airPressureHpa] == .error, "Sensor ausgefallen: Wert nil, Status error")
        check(s.measurements.waterLevelPct == nil && s.sensorStatus[.waterLevelPct] == .notInstalled, "Wasserstand ohne Sensor: not_installed")
        check(s.climate?.state == .off && s.climate?.reason == .sensorMissing, "climate off (sensor_missing)")
    },
    "rest/settings_climate.json": model(DeviceSettings.self) { s in
        check(s.climateControl == ClimateSettings(enabled: true), "climate_control enabled")
        check(s.thresholds[.airPressureHpa]?.min == nil && s.thresholds[.waterLevelPct] != nil, "Schwellen der neuen Felder (null)")
        var patch = SettingsPatch(settingsRev: s.settingsRev)
        patch.set(["climate_control", "enabled"], to: .bool(false))
        let built = try? JSONValue(encoding: patch)
        check(built == .object(["settings_rev": .number(Double(s.settingsRev)), "climate_control": .object(["enabled": .bool(false)])]), "Patch climate_control.enabled")
    },
    "rest/state_auto_blocked.json": model(DeviceState.self) { s in
        check(s.autoDosing?.state == .blocked && s.autoDosing?.reason == .phOutOfRange && s.autoDosing?.nextCheckUtc == nil, "blocked ph_out_of_range")
    },
    "ws/event_auto_dose_started.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.type == "auto_dose_started" && e.data["ec_mS_cm"]?.double == 1.31, "auto_dose_started") } else { check(false, "event erwartet") }
    },
    "ws/event_auto_dose_finished.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.type == "auto_dose_finished" && e.data["aborted"]?.bool == false, "auto_dose_finished") } else { check(false, "event erwartet") }
    },
    "ws/event_auto_dosing_blocked.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data["reason"]?.string == "tank_empty", "auto_dosing_blocked") } else { check(false, "event erwartet") }
    },
    "ws/event_settings_changed.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data["settings_rev"]?.int == 8, "settings_changed") } else { check(false, "event erwartet") }
    },
    "ws/event_failsafe_entered.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data.isEmpty, "failsafe_entered ohne Daten") } else { check(false, "event erwartet") }
    },
    // API v1.5
    "rest/state_full.json": model(DeviceState.self) { s in
        check(s.actuators.circulation.mode == .off && s.actuators.circulation.remainingS == 2700, "v1.5: Restdauer der Pause")
        check(s.sensorStatus[.ecMsCm] == .outOfRange && s.measurements.ecMsCm == 2.0, "v1.5: EC über Messbereich, Wert bleibt")
        check(s.autoDosing?.reason == .outOfRange && s.climate != nil, "alle optionalen Zustände vorhanden")
        check(Metric.allCases.allSatisfy { s.measurements[$0] != nil && s.sensorStatus[$0] != nil }, "alle Messgrößen vorhanden")
    },
    "rest/settings_full.json": model(DeviceSettings.self) { s in
        check(s.hardLimits.maxPerDayMl == 60 && s.hardLimits.maxRunS == 15, "v1.5: Tages- und Laufzeitgrenze")
        check(s.thresholds[.ecMsCm]?.max == 1.8, "EC-Obergrenze im Messbereich")
        check(s.autoDosing != nil && s.phGuard != nil && s.climateControl != nil && s.schedules.circulation[0].cycle != nil && s.dosing.factoryStepsPerMl != nil, "alle optionalen Einstellungen vorhanden")
        check(Metric.allCases.allSatisfy { s.thresholds[$0] != nil }, "Schwellen für alle Messgrößen")
    },
    "rest/control_circulation_pause.json": { data in
        let request = try APICoding.decoder().decode(ControlRequest.self, from: data)
        check(request.command == .circulationSet(.off) && request.durationS == 1800, "v1.5: Pause mit Dauer")
        let expected = try APICoding.decoder().decode(JSONValue.self, from: data)
        let sent = try JSONValue(encoding: request)
        check(sent == expected, "Pause wird exakt so gesendet")
        let plain = try JSONValue(encoding: ControlRequest(requestId: "x", command: .circulationSet(.off)))
        check(plain["duration_s"] == nil, "ohne Dauer kein Feld im JSON")
        let on = try JSONValue(encoding: ControlRequest(requestId: "x", command: .circulationSet(.on), durationS: 60))
        check(on["duration_s"] == nil, "Dauer nur bei off")
    },
    "rest/control_circulation_pause_response.json": model(ControlResponse.self) { check($0.circulation?.mode == .off && $0.circulation?.remainingS == 1800, "Ack mit Restdauer") },
    "rest/control_dosing_calibrate_response.json": model(ControlResponse.self) { check($0.jobId == "d-0044" && $0.estimatedDurationS == 20 && $0.volumeMl == nil, "Kalibrierlauf ohne volume_ml") },
    "ws/event_dosing_started.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.type == "dosing_started" && e.data["volume_ml"]?.double == 2.5, "dosing_started") } else { check(false, "event erwartet") }
    },
    "ws/event_dosing_aborted.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.eventId == "e-000129" && e.data["aborted"]?.bool == true && e.data["reason"]?.string == "tank_empty", "Abbruch mit Grund") } else { check(false, "event erwartet") }
    },
    "ws/event_alarm_cleared.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data["code"]?.string == "water_temp_C_high", "alarm_cleared") } else { check(false, "event erwartet") }
    },
    "ws/event_circulation_changed.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.data["on"]?.bool == true && e.data["reason"]?.string == "manual", "circulation_changed") } else { check(false, "event erwartet") }
    },
    "ws/event_failsafe_left.json": model(WSMessage.self) { m in
        if case .event(let e) = m.payload { check(e.type == "failsafe_left" && e.data.isEmpty, "failsafe_left") } else { check(false, "event erwartet") }
    },
    "errors/dosing_too_soon.json": model(APIErrorBody.self) { check($0.error.details?["retry_after_s"]?.int == 42, "Wartezeit") },
    "errors/dosing_limit_reached_day.json": model(APIErrorBody.self) { check($0.error.details?["window"]?.string == "day" && $0.error.details?["limit_ml"]?.double == 60, "Tagesgrenze") },
    "ws/ping.json": model(WSMessage.self) { check($0.payload == .ping, "ping") },
    "ws/pong.json": model(WSMessage.self) { check($0.payload == .pong, "pong") },
    "ws/unknown_type.json": model(WSMessage.self) { check($0.payload == .unknown(type: "diagnostics"), "unbekannter Typ wird ignoriert") },
]

print("1. Fixtures")
let files = (FileManager.default.enumerator(at: fixtureRoot, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
    .filter { $0.pathExtension == "json" }
    .map { String($0.path.dropFirst(fixtureRoot.path.count + 1)) }
    .sorted()
for file in files {
    guard let test = fixtures[file] else {
        check(false, "\(file): keine Prüfung hinterlegt (neue Fixture? dann Eintrag in main.swift ergänzen)")
        continue
    }
    do {
        try test(try Data(contentsOf: fixtureRoot.appendingPathComponent(file)))
        print("  ok  \(file)")
    } catch {
        check(false, "\(file): \(error)")
    }
}
for key in fixtures.keys.sorted() where !files.contains(key) { check(false, "\(key): Fixture-Datei fehlt") }

// MARK: 2. MockDeviceClient

/// Steuerbare Uhr für den Mock.
nonisolated final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    init(_ date: Date) { current = date }
    var now: Date { lock.lock(); defer { lock.unlock() }; return current }
    func advance(_ seconds: TimeInterval) { lock.lock(); current = current.addingTimeInterval(seconds); lock.unlock() }
}

func makeMock(_ clock: TestClock) -> MockDeviceClient {
    MockDeviceClient(clock: { clock.now }, latency: .zero, timeoutDelay: .zero, liveInterval: .milliseconds(20))
}

func expectError(_ code: String, status: Int? = nil, _ message: String, _ body: () async throws -> Void) async {
    do {
        try await body()
        check(false, "\(message): kein Fehler geworfen, erwartet \(code)")
    } catch let error as DeviceError {
        check(error.code == code && (status == nil || error.status == status), "\(message): erwartet \(code), bekam \(error)")
    } catch {
        check(false, "\(message): unerwarteter Fehler \(error)")
    }
}

func dosing(_ ml: Double, id: String = UUID().uuidString) -> ControlRequest {
    ControlRequest(requestId: id, command: .dosingStart(volumeMl: ml))
}

// 12:00 Ortszeit im Winter (UTC+1) an einem Mittwoch, Pumpe läuft laut Zeitplan (06–22 Uhr).
let wednesdayNoon = ISO8601DateFormatter().date(from: "2026-12-16T11:00:00Z")!

print("2. MockDeviceClient")
do {
    let clock = TestClock(wednesdayNoon)
    let mock = makeMock(clock)

    // Zustand: plausibel, ph nil, Round-Trip durch JSON
    let state = try await mock.state()
    let roundTrip = try APICoding.decoder().decode(DeviceState.self, from: try APICoding.encoder().encode(state))
    check(roundTrip == state, "Mock-State übersteht JSON-Round-Trip")
    check(state.measurements.ph == nil && state.sensorStatus[.ph] == .notInstalled, "ph nil / not_installed")
    check(state.measurements.lux ?? 0 > 5000, "Mittag: viel Licht (\(state.measurements.lux ?? -1))")
    check((15...30).contains(state.measurements.airTempC ?? 0), "Lufttemperatur plausibel")
    check((16...26).contains(state.measurements.waterTempC ?? 0), "Wassertemperatur plausibel")
    check((1.0...2.4).contains(state.measurements.ecMsCm ?? 0), "EC plausibel")
    check((20...100).contains(state.measurements.levelPct ?? 0), "Füllstand plausibel")
    check(state.actuators.circulation.on && state.actuators.circulation.reason == .schedule, "Pumpe läuft nach Zeitplan")
    check(state.actuators.dosing.state == .idle && state.actuators.dosing.dosedTodayMl == 2, "heutige Dosierung 2 ml")

    // Nacht: kein Licht, Pumpe aus
    let night = makeMock(TestClock(ISO8601DateFormatter().date(from: "2026-12-16T01:00:00Z")!))
    let nightState = try await night.state()
    check(nightState.measurements.lux == 0 && !nightState.actuators.circulation.on, "Nacht: dunkel, Pumpe aus")

    // Dosierung: Erfolg, danach Prüfungen in der Reihenfolge der API.md
    let started = try await mock.control(dosing(2.5))
    check(started.accepted && started.jobId != nil && abs((started.estimatedDurationS ?? 0) - 3.5) < 1e-9, "dosing_start: 2,5 ml × 140 Schritte × 10 ms = 3,5 s")
    await expectError("dosing_busy", status: 409, "zweite Dosierung während Lauf") { _ = try await mock.control(dosing(1)) }
    clock.advance(26)
    let finished = try await mock.state()
    check(finished.actuators.dosing.state == .idle && finished.actuators.dosing.dosedLastHourMl > 0, "Dosierung beendet")
    let events = try await mock.events(from: clock.now.addingTimeInterval(-3600), to: clock.now.addingTimeInterval(1), limit: 100)
    check(events.first?.type == "dosing_finished" || events.contains { $0.type == "dosing_finished" }, "Ereignis dosing_finished")
    await expectError("dosing_too_soon", status: 409, "Mindestabstand") { _ = try await mock.control(dosing(1)) }
    clock.advance(120)

    await expectError("volume_out_of_range", status: 422, "zu große Menge") { _ = try await mock.control(dosing(6)) }
    await expectError("volume_out_of_range", status: 422, "Menge 0") { _ = try await mock.control(dosing(0)) }

    // Idempotenz: gleiche request_id → gleiche Antwort, kein zweiter Job
    let a = try await mock.control(dosing(1, id: "same-id"))
    let b = try await mock.control(dosing(1, id: "same-id"))
    check(a == b, "gleiche request_id liefert gespeicherte Antwort")

    // Fehlerfälle per Fault
    let limit = makeMock(TestClock(wednesdayNoon))
    await limit.setFault(.dosingLimitReached, enabled: true)
    await expectError("dosing_limit_reached", status: 409, "Stundenlimit") { _ = try await limit.control(dosing(1)) }
    let blocked = try await limit.state()
    check(blocked.actuators.dosing.state == .blocked && blocked.alarms.contains { $0.code == "dosing_limit_reached" }, "blocked + Alarm")

    let empty = makeMock(TestClock(wednesdayNoon))
    await empty.setFault(.tankEmpty, enabled: true)
    await expectError("dry_run_protection", status: 409, "Dosierung bei leerem Tank") { _ = try await empty.control(dosing(1)) }
    await expectError("dry_run_protection", status: 409, "Pumpe an bei leerem Tank") {
        _ = try await empty.control(ControlRequest(command: .circulationSet(.on)))
    }
    let emptyState = try await empty.state()
    check(emptyState.alarms.contains { $0.code == "level_empty" && $0.severity == .critical }, "Alarm level_empty")
    check(!emptyState.actuators.circulation.on && emptyState.actuators.circulation.reason == .dryRunProtection, "Pumpe gesperrt")

    let sensor = makeMock(TestClock(wednesdayNoon))
    await sensor.setFault(.sensorError(.ecMsCm), enabled: true)
    let sensorState = try await sensor.state()
    check(sensorState.measurements.ecMsCm == nil && sensorState.sensorStatus[.ecMsCm] == .error, "sensor_status error")
    check(sensorState.alarms.contains { $0.code == "sensor_error:ec_mS_cm" }, "Alarm sensor_error")

    let slow = makeMock(TestClock(wednesdayNoon))
    await slow.setFault(.timeout, enabled: true)
    do { _ = try await slow.state(); check(false, "Timeout: kein Fehler") } catch { check((error as? DeviceError) == .timeout, "Timeout") }
    await slow.setFault(.timeout, enabled: false)

    // Pumpe manuell, dann Zeitplan
    let manual = try await mock.control(ControlRequest(command: .circulationSet(.off)))
    check(manual.circulation?.on == false && manual.circulation?.mode == .off, "Pumpe manuell aus")
    await expectError("circulation_off", status: 409, "Dosierung bei Pumpe aus") {
        clock.advance(3590) // die Pause ohne Angabe endet nach 3600 s (v1.5)
        _ = try await mock.control(dosing(1))
    }
    _ = try await mock.control(ControlRequest(command: .circulationSet(.auto)))

    // Einstellungen: Merge-Patch, Revisionskonflikt, Validierung
    let settings = try await mock.settings()
    var patch = SettingsPatch(settingsRev: settings.settingsRev)
    patch.setDeviceName("Hydro Küche")
    patch.setThreshold(.waterTempC, max: .set(25))
    patch.setThreshold(.levelPct, min: .clear)
    let updated = try await mock.updateSettings(patch)
    check(updated.settingsRev == settings.settingsRev + 1 && updated.deviceName == "Hydro Küche", "PUT erhöht Revision")
    check(updated.thresholds[.waterTempC] == Threshold(min: 16, max: 25), "Merge: nur max geändert")
    check(updated.thresholds[.levelPct]?.min == nil, "null löscht Schwellwert")
    await expectError("rev_conflict", status: 409, "veraltete Revision") { _ = try await mock.updateSettings(patch) }
    do { _ = try await mock.updateSettings(patch) } catch let e as DeviceError {
        check(e.conflictSettings?.settingsRev == updated.settingsRev, "Konflikt liefert aktuelle Einstellungen")
    }
    await mock.setFault(.revConflict, enabled: true)
    var fresh = SettingsPatch(settingsRev: updated.settingsRev)
    fresh.setDeviceName("Anders")
    await expectError("rev_conflict", status: 409, "Fault revConflict") { _ = try await mock.updateSettings(fresh) }
    let afterConflict = try await mock.settings()
    check(afterConflict.deviceName == "Hydro Küche", "bei Konflikt nichts übernommen")
    var bad = SettingsPatch(settingsRev: afterConflict.settingsRev)
    bad.set(["dosing", "max_single_ml"], to: .number(50)) // über hard_limits
    await expectError("validation_failed", status: 422, "über hard_limits") { _ = try await mock.updateSettings(bad) }
    var hard = SettingsPatch(settingsRev: afterConflict.settingsRev)
    hard.set(["hard_limits", "max_single_ml"], to: .number(99))
    await expectError("validation_failed", status: 422, "hard_limits schreibgeschützt") { _ = try await mock.updateSettings(hard) }
    let afterInvalid = try await mock.settings()
    check(afterInvalid.settingsRev == afterConflict.settingsRev, "422: nichts teilweise übernommen")

    // Verlauf: res-Logik
    let day = try await mock.history(from: wednesdayNoon.addingTimeInterval(-86_400), to: wednesdayNoon, resolution: 300, fields: [.waterTempC, .ecMsCm])
    check(day.resS == 300 && day.points.count == 288, "24 h / 300 s = 288 Punkte (war \(day.points.count))")
    check(day.points.contains { $0[.waterTempC] != nil } && day.points.allSatisfy { $0[.waterTempC].map { $0.min <= $0.avg && $0.avg <= $0.max } ?? true }, "min ≤ avg ≤ max")
    check(day.points.contains { $0[.ecMsCm] == nil }, "EC-Lücke als nil")
    let raised = try await mock.history(from: wednesdayNoon.addingTimeInterval(-30 * 86_400), to: wednesdayNoon, resolution: 60, fields: [.lux])
    check(raised.points.count <= 1000 && raised.resS > 60, "res wird angehoben (res_s=\(raised.resS), Punkte=\(raised.points.count))")
    let auto = try await mock.history(from: wednesdayNoon.addingTimeInterval(-7 * 86_400), to: wednesdayNoon, resolution: nil, fields: nil)
    check(auto.points.count <= 500 && auto.fields.count == 7 && auto.fields.contains("air_pressure_hpa") && !auto.fields.contains("ph"), "ohne res: ≤ 500 Punkte, alle installierten Felder")
    let tiny = try await mock.history(from: wednesdayNoon.addingTimeInterval(-600), to: wednesdayNoon, resolution: 1, fields: [.lux])
    check(tiny.resS == 10 && tiny.points.count == 60, "res unter Rohintervall wird auf 10 s angehoben")
    let future = try await mock.history(from: clock.now, to: clock.now.addingTimeInterval(600), resolution: 60, fields: [.lux])
    check(future.points.allSatisfy { $0[.lux] == nil }, "Zukunft: keine Daten")
    let encoded = try APICoding.encoder().encode(day)
    let decodedDay = try APICoding.decoder().decode(HistoryResponse.self, from: encoded)
    check(decodedDay == day, "Verlauf übersteht JSON-Round-Trip")
    await expectError("invalid_range", status: 400, "from ≥ to") {
        _ = try await mock.history(from: wednesdayNoon, to: wednesdayNoon, resolution: nil, fields: nil)
    }
    await expectError("invalid_range", status: 400, "Spanne > 366 d") {
        _ = try await mock.history(from: wednesdayNoon.addingTimeInterval(-400 * 86_400), to: wednesdayNoon, resolution: nil, fields: nil)
    }

    // Kopplung
    await expectError("invalid_pin", status: 401, "falsche PIN") { _ = try await mock.pair(pin: "000000", clientName: "Test") }
    let paired = try await mock.pair(pin: "483920", clientName: "Test")
    check(paired.token.count == 64, "Token mit 64 Zeichen")
    let lock = makeMock(TestClock(wednesdayNoon))
    for _ in 0..<5 { _ = try? await lock.pair(pin: "1", clientName: "x") }
    await expectError("too_many_attempts", status: 429, "PIN-Sperre") { _ = try await lock.pair(pin: "483920", clientName: "x") }

    // Kalibrierlauf
    let cal = makeMock(TestClock(wednesdayNoon))
    let calibration = try await cal.control(ControlRequest(command: .dosingCalibrate(steps: 2000)))
    check(calibration.accepted && calibration.jobId != nil && abs((calibration.estimatedDurationS ?? 0) - 20) < 1e-9, "Kalibrierlauf: 2000 Schritte × 10 ms = 20 s")
    await expectError("validation_failed", status: 422, "zu viele Schritte") { _ = try await cal.control(ControlRequest(command: .dosingCalibrate(steps: 6000))) }

    // v1.3: Quelle der Kalibrierung (Entscheidung 1 = 10 ms je Schritt; Freigabe Noah 2026-12-20)
    let src = makeMock(TestClock(wednesdayNoon))
    var cur = try await src.settings()
    check(cur.dosing.calibrationSource == .factory && cur.dosing.fertilizerName == "Herbs-Dünger" && cur.dosing.factoryStepsPerMl == 140, "Mock startet mit Werkskalibrierung")
    var userPatch = SettingsPatch(settingsRev: cur.settingsRev)
    userPatch.setStepsPerMl(152.5)
    cur = try await src.updateSettings(userPatch)
    check(cur.dosing.calibrationSource == .user && cur.dosing.factoryStepsPerMl == 140, "neuer Wert → Quelle user, Werkswert bleibt")
    var backPatch = SettingsPatch(settingsRev: cur.settingsRev)
    backPatch.setStepsPerMl(cur.dosing.factoryStepsPerMl ?? 0)
    cur = try await src.updateSettings(backPatch)
    check(cur.dosing.calibrationSource == .factory && cur.dosing.stepsPerMl == 140, "Werkswert zurückschreiben → Quelle factory")
    var namePatch = SettingsPatch(settingsRev: cur.settingsRev)
    namePatch.setFertilizerName("Mein Dünger")
    cur = try await src.updateSettings(namePatch)
    check(cur.dosing.fertilizerName == "Mein Dünger" && cur.dosing.calibrationSource == .factory, "Name änderbar, Quelle bleibt")
    var longName = SettingsPatch(settingsRev: cur.settingsRev)
    longName.setFertilizerName(String(repeating: "x", count: 41))
    await expectError("validation_failed", status: 422, "Name über 40 Zeichen") { _ = try await src.updateSettings(longName) }
    var readonly = SettingsPatch(settingsRev: cur.settingsRev)
    readonly.set(["dosing", "calibration_source"], to: .string("user"))
    await expectError("validation_failed", status: 422, "calibration_source nur lesbar") { _ = try await src.updateSettings(readonly) }
    var readonly2 = SettingsPatch(settingsRev: cur.settingsRev)
    readonly2.set(["dosing", "factory_steps_per_ml"], to: .number(1))
    await expectError("validation_failed", status: 422, "factory_steps_per_ml nur lesbar") { _ = try await src.updateSettings(readonly2) }
    let dec = try APICoding.decoder().decode(DosingSettings.self, from: Data(#"{"steps_per_ml":1,"calibration_source":"neu","max_single_ml":1,"max_per_hour_ml":1,"min_interval_s":0,"require_circulation":false}"#.utf8))
    check(dec.calibrationSource == .unknown, "unbekannte Quelle → unknown")
} catch {
    check(false, "Mock-Test abgebrochen: \(error)")
}

// MARK: 2b. Klima und Licht (API v1.4)

print("2b. Klima (v1.4)")
do {
    let mock = makeMock(TestClock(wednesdayNoon))
    let s0 = try await mock.state()
    check(s0.sensorStatus[.airPressureHpa] == .ok && (900...1100).contains(s0.measurements.airPressureHpa ?? 0), "Luftdruck plausibel (hPa)")
    check(s0.sensorStatus[.waterLevelPct] == .notInstalled && s0.measurements.waterLevelPct == nil, "Ultraschall standardmäßig nicht verbaut")
    check(s0.climate?.state == .off && s0.climate?.reason == .disabled, "ohne climate_control: off/disabled")
    let s0settings = try await mock.settings()
    check(s0settings.climateControl == nil, "Standard: climate_control fehlt (älteres Gerät)")

    await mock.setWaterLevelInstalled(true)
    let s1 = try await mock.state()
    check(s1.sensorStatus[.waterLevelPct] == .ok && (0...100).contains(s1.measurements.waterLevelPct ?? -1), "Wasserstand stufenlos 0–100")

    // Einschalten per PUT, Zustand folgt; kein Eingriff (Regel erst M3).
    var patch = SettingsPatch(settingsRev: try await mock.settings().settingsRev)
    patch.set(["climate_control", "enabled"], to: .bool(true))
    let saved = try await mock.updateSettings(patch)
    check(saved.climateControl == ClimateSettings(enabled: true), "climate_control gespeichert")
    let s2 = try await mock.state()
    check(s2.climate?.state == .idle && s2.climate?.reason == nil, "idle bei Sensor ok")

    // Tank leer: Schwimmer und Wasserstand 0, Klima pausiert wegen Trockenlaufschutz.
    await mock.setFault(.tankEmpty, enabled: true)
    let s3 = try await mock.state()
    check(s3.measurements.levelPct == 0 && s3.measurements.waterLevelPct == 0, "Tank leer: beide 0")
    check(s3.climate?.state == .blocked && s3.climate?.reason == .dryRunProtection, "blocked/dry_run_protection")
    await mock.setFault(.tankEmpty, enabled: false)

    // Sensor ausgefallen: Wert nil, Status error, Alarm, Klima aus.
    await mock.setFault(.sensorError(.airPressureHpa), enabled: true)
    let s4 = try await mock.state()
    check(s4.measurements.airPressureHpa == nil && s4.sensorStatus[.airPressureHpa] == .error, "Luftdruck: Sensor ausgefallen")
    check(s4.alarms.contains { $0.code == "sensor_error:air_pressure_hpa" }, "Alarm sensor_error:air_pressure_hpa")
    await mock.setFault(.sensorError(.airPressureHpa), enabled: false)
    await mock.setFault(.sensorError(.airTempC), enabled: true)
    let s5 = try await mock.state()
    check(s5.climate?.state == .off && s5.climate?.reason == .sensorMissing, "Temperatursensor aus → Klima off/sensor_missing")
    await mock.setFault(.sensorError(.airTempC), enabled: false)

    // Ohne BME280: alles not_installed, Werte nil.
    await mock.setClimateSensorInstalled(false)
    let s6 = try await mock.state()
    check([Metric.airTempC, .airHumidityPct, .airPressureHpa].allSatisfy { s6.sensorStatus[$0] == .notInstalled && s6.measurements[$0] == nil }, "ohne Klimasensor: not_installed")

    // Verlauf ohne `fields`: alle verbauten Messgrößen, Wasserstand ohne Sensor nicht.
    let hist = try await makeMock(TestClock(wednesdayNoon)).history(from: wednesdayNoon.addingTimeInterval(-3600), to: wednesdayNoon, resolution: nil, fields: nil)
    check(hist.fields.contains("air_pressure_hpa") && !hist.fields.contains("water_level_pct"), "Standardverlauf: alle verbauten Messgrößen")
}

// MARK: 3. Live-Kanal

print("Große Zahlen (APPN-11)")
for number in [1e20, -1e20, 9.3e18, Double.infinity, -Double.infinity, .nan] {
    check(JSONValue.number(number).int == nil, "\(number): keine Ganzzahl statt Absturz")
    _ = number.clampedInt + 30
}
check(JSONValue.number(7.9).int == 7 && JSONValue.number(-7.9).int == -7, "Nachkommastellen fallen weg wie bisher")
check(1e20.clampedInt == 1_000_000_000_000_000 && Double.nan.clampedInt == 0 && 12.7.clampedInt == 12, "Begrenzte Umwandlung")

print("3. Live-Kanal")
do {
    let mock = makeMock(TestClock(wednesdayNoon))
    var received: [LiveUpdate] = []
    var iterator = mock.liveUpdates().makeAsyncIterator()
    for _ in 0..<3 { if let u = await iterator.next() { received.append(u) } }
    check({ if case .connected = received.first { true } else { false } }(), "erste Meldung: connected")
    check(received.dropFirst().allSatisfy { if case .state = $0 { true } else { false } }, "danach state")

    await mock.setFault(.liveDisconnected, enabled: true)
    var sawDisconnect = false
    for _ in 0..<5 { if case .disconnected? = await iterator.next() { sawDisconnect = true; break } }
    check(sawDisconnect, "Trennung wird gemeldet")
    await mock.setFault(.liveDisconnected, enabled: false)
    var reconnected = false
    for _ in 0..<5 { if case .connected? = await iterator.next() { reconnected = true; break } }
    check(reconnected, "Wiederverbindung wird gemeldet")
}

print("\n\(checks) Prüfungen, \(failures) Fehler")
exit(failures == 0 ? 0 : 1)
