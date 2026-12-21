import Foundation

/// Fehlerfälle, die der Mock auf Wunsch auslösen kann (API.md Abschnitt 10).
/// Der Mock hält sich an dieselben Prüfungen wie die Firmware; die Fälle verändern nur den Gerätezustand,
/// die Fehler entstehen durch die normale Prüfung.
nonisolated enum MockFault: Hashable, Sendable {
    /// Tank leer: `level_pct` = 0, Alarm `level_empty`, `409 dry_run_protection`.
    case tankEmpty
    /// Stundenmenge ausgeschöpft: `409 dosing_limit_reached`.
    case dosingLimitReached
    /// Jemand anders ändert die Einstellungen kurz vor dem nächsten `PUT`: `409 rev_conflict` (einmalig).
    case revConflict
    /// Alle REST-Aufrufe laufen in eine Zeitüberschreitung.
    case timeout
    /// Live-Kanal getrennt, REST funktioniert weiter (Status „nur REST“).
    case liveDisconnected
    /// Sensor liefert Fehler: Wert `nil`, `sensor_status: error`, Alarm `sensor_error:<messgröße>`.
    case sensorError(Metric)
    /// Messwert bleibt, aber `sensor_status: stale` (veraltet; sperrt die Auto-Düngung).
    case staleSensor(Metric)
    /// pH weicht stark ab (Platzhalter +2), sodass er außerhalb von `ph_guard` liegt.
    case phOutOfRange
    /// Kritischer Alarm `failsafe_active` ohne Failsafe-Modus (sperrt die Auto-Düngung).
    case criticalAlarm
    /// Erzwingt die Sperre der Auto-Düngung mit diesem Grund (nur zum Ansehen aller Texte im Simulator).
    case forcedBlock(AutoDosingBlockReason)
}

/// Platzhalter des Mocks für die Auto-Düngung: **nicht gemessen, nicht festgelegt** (API.md Abschnitt 11).
/// Sie dienen nur dazu, den Regelkreis im Simulator und in Tests zu zeigen.
nonisolated enum MockAutoDosingPlaceholders {
    /// Einstellungen für Vorschau und Tests (Ziel liegt über dem Mock-EC von ca. 1,6 mS/cm, damit gedüngt wird).
    static let settings = AutoDosingSettings(enabled: true, targetEcMsCm: 1.8, bandMsCm: 0.1, doseMl: 1.0,
                                              mixWaitS: 120, maxDosesPerHour: 6, maxMlPerDay: 20)
    static let phGuard = PhGuard(min: 5.0, max: 7.0)
    /// EC-Anstieg je ml Dünger und Abklingzeit (Mock-Annahmen).
    static let ecPerMl = 0.05
    static let decayS = 6.0 * 3600
    static let phBase = 6.0
}

/// Simuliertes Gerät. Messwerte sind deterministische Funktionen der Zeit (Tag/Nacht, Drift), damit
/// Verläufe und Momentaufnahmen zusammenpassen und reproduzierbar sind.
actor MockDeviceClient: DeviceClient {
    // MARK: Konfiguration

    private let clock: @Sendable () -> Date
    private let latency: Duration
    private let timeoutDelay: Duration
    private let liveInterval: Duration
    private let timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current

    // MARK: Zustand des simulierten Geräts

    private var faults: Set<MockFault> = []
    private var store: DeviceSettings
    private var circulationMode: CirculationMode = .auto
    private var circulation = Circulation(on: false, mode: .auto, reason: .schedule, sinceUtc: .distantPast)
    private var job: Job?
    private var doseLog: [DoseEntry] = []
    private var lastDosingEnd: Date?
    private var jobCounter = 42
    private var requestCache: [String: ControlResponse] = [:]
    private var requestOrder: [String] = []
    private var eventLog: [DeviceEvent] = []
    private var activeAlarms: [String: Alarm] = [:]
    private var pinAttempts = 0
    private let bootDate: Date
    private var phInstalled = false
    /// API v1.4: BME280 (Temperatur, Feuchte, Luftdruck) verbaut (Standard ja) und Ultraschall-Wasserstand (Standard nein, optional).
    private var climateSensorInstalled = true
    private var luxInstalled = true
    private var waterLevelInstalled = false
    private var lastAutoDoseEnd: Date?
    private var autoDoseEnds: [Date] = []
    private var autoDecision: AutoDosingDecision?
    private var lastBlockReason: AutoDosingBlockReason?

    private struct Job {
        var id: String
        var isCalibration: Bool
        var start: Date
        var end: Date
        var volumeMl: Double
        var isAuto = false
    }

    private struct DoseEntry {
        var end: Date
        var ml: Double
    }

    init(clock: @escaping @Sendable () -> Date = { Date() },
         latency: Duration = .milliseconds(60),
         timeoutDelay: Duration = .seconds(2),
         liveInterval: Duration = .seconds(2),
         autoDosingDemo: Bool = false) {
        self.clock = clock
        self.latency = latency
        self.timeoutDelay = timeoutDelay
        self.liveInterval = liveInterval
        let now = clock()
        self.bootDate = now.addingTimeInterval(-86_412)
        self.store = MockDeviceClient.defaultSettings()
        self.circulation.sinceUtc = now
        if autoDosingDemo {
            // App-Mock: Karte „Automatisch düngen“ sichtbar, aber ausgeschaltet; pH „verbaut“ (für die pH-Sperre).
            var demo = MockAutoDosingPlaceholders.settings
            demo.enabled = false
            store.autoDosing = demo
            store.phGuard = MockAutoDosingPlaceholders.phGuard
            phInstalled = true
        }
    }

    /// Der Actor-`init` darf keine Methoden aufrufen: Startzustand (Vorgeschichte, Pumpe) beim ersten Zugriff anlegen.
    private var booted = false

    private func bootIfNeeded(_ now: Date) {
        guard !booted else { return }
        booted = true
        seedHistory(now: now)
        updateCirculation(now: now, silent: true)
    }

    // MARK: Steuerung des Mocks (für Tests und Vorschau)

    func setFault(_ fault: MockFault, enabled: Bool) {
        if enabled { faults.insert(fault) } else { faults.remove(fault) }
    }

    func clearFaults() { faults.removeAll() }

    /// pH-Sensor „verbaut“ (Standard: nicht verbaut, wie bisher).
    func setPhInstalled(_ installed: Bool) { phInstalled = installed }

    /// Klimasensor BME280 „verbaut“ (Standard: ja). Aus: Lufttemperatur, Luftfeuchte und Luftdruck `not_installed`.
    func setClimateSensorInstalled(_ installed: Bool) { climateSensorInstalled = installed }

    /// Lichtsensor BH1750 „verbaut“ (Standard: ja). Aus: `lux` ist `not_installed`.
    func setLuxInstalled(_ installed: Bool) { luxInstalled = installed }

    /// Ultraschall-Wasserstand „verbaut“ (Standard: nein, wie ein Gerät ohne Pos. 21).
    func setWaterLevelInstalled(_ installed: Bool) { waterLevelInstalled = installed }

    /// Klimaautomatik an/aus (Standard: fehlt wie bei einem älteren Gerät). Nur für Tests und Vorschau.
    func setClimateControl(_ settings: ClimateSettings?) { store.climateControl = settings }

    private func isInstalled(_ metric: Metric) -> Bool {
        switch metric {
        case .ph: phInstalled
        case .airTempC, .airHumidityPct, .airPressureHpa: climateSensorInstalled
        case .waterLevelPct: waterLevelInstalled
        case .lux: luxInstalled
        default: true
        }
    }

    /// Auto-Düngung und pH-Sperre einschalten (Standard: fehlt wie bei einem älteren Gerät). Nur für Tests und Vorschau.
    func setAutoDosing(_ settings: AutoDosingSettings?, phGuard: PhGuard? = nil) {
        store.autoDosing = settings
        store.phGuard = phGuard
    }

    // MARK: DeviceClient

    func info() async throws -> DeviceInfo {
        try await prepare()
        return DeviceInfo(deviceId: "hydro-mock01", deviceName: store.deviceName, apiVersion: 1,
                          firmwareVersion: "0.1.0-mock", pairingRequired: true)
    }

    func pair(pin: String, clientName: String) async throws -> PairResponse {
        try await prepare()
        if pinAttempts >= 5 {
            throw DeviceError.api(429, "too_many_attempts", message: "PIN gesperrt.", details: ["retry_after_s": .number(30)])
        }
        guard pin == "483920" else {
            pinAttempts += 1
            throw DeviceError.api(401, "invalid_pin", message: "Falsche PIN.")
        }
        pinAttempts = 0
        return PairResponse(token: String(repeating: "ab12", count: 16), deviceId: "hydro-mock01")
    }

    func unpair() async throws {
        try await prepare()
    }

    func state() async throws -> DeviceState {
        try await prepare()
        return snapshot(now: clock())
    }

    func history(from: Date, to: Date, resolution: Int?, fields: [Metric]?) async throws -> HistoryResponse {
        try await prepare()
        let now = clock()
        let span = to.timeIntervalSince(from)
        guard span > 0, span <= 366 * 86_400 else {
            throw DeviceError.api(400, "invalid_range", message: "from muss vor to liegen, Spanne höchstens 366 Tage.")
        }
        let interval = max(store.logging.intervalS, 1)
        func roundUp(_ value: Int) -> Int { ((max(value, 1) + interval - 1) / interval) * interval }

        // Regeln aus API.md Abschnitt 5: kleinster Wert = Rohintervall; ohne `res` höchstens 500 Punkte;
        // harte Obergrenze 1000 Punkte (Firmware erhöht `res` selbst und meldet den echten Wert).
        var res = roundUp(max(resolution ?? Int((span / 500).rounded(.up)), interval))
        if span / Double(res) > 1000 { res = roundUp(Int((span / 1000).rounded(.up))) }

        let requested = fields ?? Metric.allCases.filter { $0 != .ph && $0 != .airPressureHpa && $0 != .waterLevelPct }
        let count = Int((span / Double(res)).rounded(.up))
        var points: [HistoryPoint] = []
        points.reserveCapacity(count)
        for i in 0..<count {
            let start = from.addingTimeInterval(Double(i * res))
            var values: [Metric: Aggregate] = [:]
            if start < now {
                for metric in requested {
                    if let aggregate = bucket(metric, start: start, width: res, interval: interval, now: now) {
                        values[metric] = aggregate
                    }
                }
            }
            points.append(HistoryPoint(tUtc: start, values: MetricMap(values)))
        }
        return HistoryResponse(fromUtc: from, toUtc: to, resS: res, fields: requested.map(\.rawValue), points: points)
    }

    func events(from: Date, to: Date, limit: Int) async throws -> [DeviceEvent] {
        try await prepare()
        settle(clock())
        guard from < to else { throw DeviceError.api(400, "invalid_range") }
        let cap = limit <= 0 ? 100 : min(limit, 500)
        return Array(eventLog.filter { $0.tUtc >= from && $0.tUtc < to }.reversed().prefix(cap))
    }

    func settings() async throws -> DeviceSettings {
        try await prepare()
        return store
    }

    func updateSettings(_ patch: SettingsPatch) async throws -> DeviceSettings {
        try await prepare()
        let now = clock()
        settle(now)
        if faults.contains(.revConflict) {
            // Ein anderer Client war schneller: Revision am Gerät steigt, bevor unser PUT ankommt.
            faults.remove(.revConflict)
            store.settingsRev += 1
        }
        guard patch.settingsRev == store.settingsRev else {
            throw DeviceError.api(409, "rev_conflict", message: "settings_rev passt nicht zur Revision im Gerät.", settings: store)
        }
        // v1.3: Quelle und Werkswert sind nur lesbar (422), wie `hard_limits`.
        if case .object(let dosingChanges)? = patch.changes["dosing"],
           dosingChanges["calibration_source"] != nil || dosingChanges["factory_steps_per_ml"] != nil {
            throw DeviceError.api(422, "validation_failed", message: "Quelle und Werkswert sind nur lesbar.",
                                  details: ["field": .string("dosing")])
        }
        var merged = try JSONValue(encoding: store)
        merged = MockDeviceClient.mergePatch(merged, into: .object(patch.changes))
        let candidate: DeviceSettings
        do {
            candidate = try APICoding.decoder().decode(DeviceSettings.self, from: try APICoding.encoder().encode(merged))
        } catch {
            throw DeviceError.api(422, "validation_failed", message: "Einstellungen nicht lesbar.")
        }
        if let problem = validate(candidate) { throw problem }
        var accepted = candidate
        // v1.3: neuer `steps_per_ml` = Nutzerwert; genau der Werkswert setzt „Werk“ zurück (ohne eigenen Befehl).
        if accepted.dosing.stepsPerMl != store.dosing.stepsPerMl, accepted.dosing.calibrationSource != nil {
            let isFactory = accepted.dosing.factoryStepsPerMl == accepted.dosing.stepsPerMl
            accepted.dosing.calibrationSource = isFactory ? .factory : .user
        }
        accepted.settingsRev = store.settingsRev + 1
        store = accepted
        appendEvent("settings_changed", at: now, ["settings_rev": .number(Double(accepted.settingsRev))])
        settle(now)
        return store
    }

    func control(_ request: ControlRequest) async throws -> ControlResponse {
        try await prepare()
        let now = clock()
        settle(now)
        if let cached = requestCache[request.requestId] { return cached }

        let response: ControlResponse
        switch request.command {
        case .circulationSet(let mode):
            if mode == .on, levelIsEmpty(now) {
                throw DeviceError.api(409, "dry_run_protection", message: "Tank leer, Pumpe gesperrt.")
            }
            circulationMode = mode == .on ? .on : (mode == .off ? .off : .auto)
            updateCirculation(now: now, silent: false)
            response = ControlResponse(requestId: request.requestId, accepted: true,
                                       circulation: CirculationAck(on: circulation.on, mode: circulation.mode))

        case .dosingStart(let ml):
            try validateDosing(volumeMl: ml, now: now)
            jobCounter += 1
            let duration = pumpSeconds(forMl: ml)
            let id = String(format: "d-%04d", jobCounter)
            job = Job(id: id, isCalibration: false, start: now, end: now.addingTimeInterval(duration), volumeMl: ml)
            appendEvent("dosing_started", at: now, ["job_id": .string(id), "volume_ml": .number(ml), "source": .string("app")])
            response = ControlResponse(requestId: request.requestId, accepted: true, jobId: id, volumeMl: ml, estimatedDurationS: duration)

        case .dosingStop:
            // Ohne laufenden Job kein Fehler, sondern idempotent 200 mit dosed_ml 0 (API.md Abschnitt 6).
            guard let running = job else {
                response = ControlResponse(requestId: request.requestId, accepted: true, dosedMl: 0)
                break
            }
            let elapsed = max(0, min(now.timeIntervalSince(running.start), running.end.timeIntervalSince(running.start)))
            let fraction = elapsed / max(running.end.timeIntervalSince(running.start), 0.001)
            let dosed = running.isCalibration ? 0 : (running.volumeMl * fraction * 10).rounded() / 10
            finishJob(running, dosedMl: dosed, aborted: true, at: now)
            response = ControlResponse(requestId: request.requestId, accepted: true, dosedMl: dosed)

        case .dosingCalibrate(let steps):
            guard steps > 0, steps <= store.hardLimits.maxCalibrationSteps else {
                throw DeviceError.api(422, "validation_failed", message: "Schrittzahl außerhalb des erlaubten Bereichs.",
                                      details: ["field": .string("steps"), "max": .number(Double(store.hardLimits.maxCalibrationSteps))])
            }
            // Kalibrierlauf prüft nur die Schrittgrenze und die Punkte 6 bis 8.
            try checkBusyCirculationLevel(now: now)
            jobCounter += 1
            let duration = Double(steps) * MockDeviceClient.secondsPerStep
            let id = String(format: "d-%04d", jobCounter)
            job = Job(id: id, isCalibration: true, start: now, end: now.addingTimeInterval(duration), volumeMl: 0)
            appendEvent("dosing_started", at: now, ["job_id": .string(id), "volume_ml": .number(0), "source": .string("calibration")])
            response = ControlResponse(requestId: request.requestId, accepted: true, jobId: id, estimatedDurationS: duration)
        }

        requestCache[request.requestId] = response
        requestOrder.append(request.requestId)
        if requestOrder.count > 16 { requestCache.removeValue(forKey: requestOrder.removeFirst()) }
        return response
    }

    nonisolated func liveUpdates() -> AsyncStream<LiveUpdate> {
        AsyncStream { continuation in
            let task = Task {
                var cursor = await self.eventCount()
                var reportedLive: Bool?
                while !Task.isCancelled {
                    let step = await self.liveStep(cursor: cursor)
                    cursor = step.cursor
                    if step.isLive {
                        if reportedLive != true {
                            continuation.yield(.connected(WSHello(apiVersion: 1, stateIntervalS: 2)))
                            reportedLive = true
                        }
                        continuation.yield(.state(step.state))
                        for event in step.events { continuation.yield(.event(event)) }
                    } else if reportedLive != false {
                        continuation.yield(.disconnected)
                        reportedLive = false
                    }
                    try? await Task.sleep(for: self.liveInterval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Live-Kanal (intern)

    private func eventCount() -> Int {
        settle(clock())
        return eventLog.count
    }

    private func liveStep(cursor: Int) -> (isLive: Bool, state: DeviceState, events: [DeviceEvent], cursor: Int) {
        let now = clock()
        let state = snapshot(now: now)
        let newEvents = Array(eventLog.dropFirst(cursor))
        return (!faults.contains(.liveDisconnected), state, newEvents, eventLog.count)
    }

    // MARK: Hilfen: Latenz und Zeitüberschreitung

    private func prepare() async throws {
        if latency > .zero { try await Task.sleep(for: latency) }
        if faults.contains(.timeout) {
            if timeoutDelay > .zero { try await Task.sleep(for: timeoutDelay) }
            throw DeviceError.timeout
        }
    }

    // MARK: Zustand (Momentaufnahme)

    private func snapshot(now: Date) -> DeviceState {
        settle(now)

        let (measurements, status) = measure(now)

        let hour = hourlyDosed(now: now)
        let blocked = hour >= store.dosing.maxPerHourMl - 1e-9
        var dosing = Dosing(state: .idle, jobId: nil, remainingMl: 0,
                            dosedLastHourMl: round1(hour), dosedTodayMl: round1(dosedToday(now: now)),
                            calibrated: store.dosing.stepsPerMl > 0)
        if let job {
            dosing.state = .running
            dosing.jobId = job.id
            let total = max(job.end.timeIntervalSince(job.start), 0.001)
            dosing.remainingMl = round1(job.volumeMl * max(0, job.end.timeIntervalSince(now)) / total)
        } else if blocked {
            dosing.state = .blocked
        }

        let alarms = updateAlarms(now: now, measurements: measurements, status: status, dosingBlocked: blocked, hourly: hour)
        let health = DeviceHealth(wifiRssiDbm: -61 + Int((noise(now, salt: 5) * 6).rounded()), ip: "192.168.1.42",
                                  sdOk: true, sdFreeMb: 14_210, heapFreeKb: 142 + Int((noise(now, salt: 6) * 6).rounded()))
        return DeviceState(timeUtc: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)),
                           timeSource: .ntp, timeValid: true,
                           uptimeS: Int(now.timeIntervalSince(bootDate)),
                           measurements: measurements, sensorStatus: status,
                           actuators: Actuators(circulation: circulation, dosing: dosing),
                           autoDosing: autoDosingState(now: now), climate: climateState(measurements, status, now: now),
                           alarms: alarms, device: health)
    }

    /// Messwerte und Sensorstatus zum Zeitpunkt `now` (ohne Seiteneffekte).
    private func measure(_ now: Date) -> (Measurements, MetricMap<SensorStatus>) {
        var measurements = Measurements()
        var status = MetricMap<SensorStatus>()
        for metric in Metric.allCases {
            if !isInstalled(metric) {
                status[metric] = .notInstalled
            } else if faults.contains(.sensorError(metric)) {
                status[metric] = .error
            } else {
                status[metric] = faults.contains(.staleSensor(metric)) ? .stale : .ok
                let value = ((metric == .levelPct || metric == .waterLevelPct) && faults.contains(.tankEmpty)) ? 0 : measuredValue(metric, at: now)
                switch metric {
                case .airTempC: measurements.airTempC = value
                case .airHumidityPct: measurements.airHumidityPct = value
                case .lux: measurements.lux = value
                case .waterTempC: measurements.waterTempC = value
                case .ecMsCm: measurements.ecMsCm = value
                case .ph: measurements.ph = value
                case .levelPct: measurements.levelPct = value
                case .airPressureHpa: measurements.airPressureHpa = value
                case .waterLevelPct: measurements.waterLevelPct = value
                }
            }
        }
        return (measurements, status)
    }

    /// Klimazustand (API v1.4). **Ohne Regel**: der Mock meldet nur `off` oder `idle` oder `blocked` und greift nie ein
    /// (`adjusting` und Pumpenzyklus-Anpassung kommen erst mit Schritt M3 und Noahs Regelzahlen).
    private func climateState(_ m: Measurements, _ status: MetricMap<SensorStatus>, now: Date) -> ClimateState {
        let sensorsOk = status[.airTempC] == .ok && status[.airHumidityPct] == .ok
        if !sensorsOk { return ClimateState(state: .off, reason: .sensorMissing, effect: ClimateEffect.none) }
        if store.climateControl?.enabled != true { return ClimateState(state: .off, reason: .disabled, effect: ClimateEffect.none) }
        if levelIsEmpty(now) { return ClimateState(state: .blocked, reason: .dryRunProtection, effect: ClimateEffect.none) }
        return ClimateState(state: .idle, reason: nil, effect: ClimateEffect.none)
    }

    /// Rohsignal plus Wirkung des Mocks: Dünger hebt den EC an (nur mit Auto-Düngung), pH-Störung.
    private func measuredValue(_ metric: Metric, at date: Date) -> Double {
        let raw = signal(metric, at: date)
        if metric == .ph, faults.contains(.phOutOfRange) { return raw + 2 }
        guard metric == .ecMsCm, store.autoDosing != nil else { return raw }
        let boost = doseLog.reduce(0.0) { sum, d in
            d.end > date ? sum : sum + d.ml * MockAutoDosingPlaceholders.ecPerMl * exp(-date.timeIntervalSince(d.end) / MockAutoDosingPlaceholders.decayS)
        }
        return ((raw + boost) * 100).rounded() / 100
    }

    /// Bringt zeitabhängigen Zustand auf den Stand `now` (laufende Dosierung, Zeitplan der Pumpe).
    private func settle(_ now: Date) {
        bootIfNeeded(now)
        if let running = job, now >= running.end {
            finishJob(running, dosedMl: running.volumeMl, aborted: false, at: running.end)
        }
        updateCirculation(now: now, silent: false)
        runAutoDosing(now)
    }

    // MARK: Automatische Düngung (Referenz: `AutoDosingPlan`, API.md v1.2)

    private func runAutoDosing(_ now: Date) {
        guard let cfg = store.autoDosing else { autoDecision = nil; return }
        let (m, st) = measure(now)
        let recent = autoDoseEnds.filter { $0 > now.addingTimeInterval(-3600) }
        let input = AutoDosingInput(
            now: now, settings: cfg, phGuard: store.phGuard, dosing: store.dosing, hardLimits: store.hardLimits,
            ec: m.ecMsCm, ecStatus: st[.ecMsCm] ?? .unknown, ph: m.ph, phStatus: st[.ph] ?? .unknown,
            tankEmpty: levelIsEmpty(now), pumpOn: circulation.on, calibrated: store.dosing.stepsPerMl > 0,
            criticalAlarm: faults.contains(.criticalAlarm) || activeAlarms.values.contains { $0.severity == .critical && $0.code != "level_empty" },
            jobRunning: job != nil, lastDoseEnd: lastDosingEnd, lastAutoDoseEnd: lastAutoDoseEnd,
            dosesLastHour: recent.count, dosedLastHourMl: hourlyDosed(now: now), dosedTodayMl: dosedToday(now: now))
        var decision = AutoDosingPlan.evaluate(input)
        if decision.state != .off, let reason = forcedBlockReason {
            decision = .init(state: .blocked, reason: reason, nextCheck: nil, doseMl: nil)
        }
        if let ml = decision.doseMl, (try? validateDosing(volumeMl: ml, now: now)) != nil {
            jobCounter += 1
            let id = String(format: "d-%04d", jobCounter)
            job = Job(id: id, isCalibration: false, start: now, end: now.addingTimeInterval(pumpSeconds(forMl: ml)), volumeMl: ml, isAuto: true)
            appendEvent("auto_dose_started", at: now, ["job_id": .string(id), "volume_ml": .number(ml), "ec_mS_cm": .number(m.ecMsCm ?? 0)])
        } else if decision.doseMl != nil {
            decision = .init(state: .blocked, reason: .rateLimit, nextCheck: nil, doseMl: nil)
        }
        decision.doseMl = nil
        if decision.state == .blocked, decision.reason != lastBlockReason, let reason = decision.reason {
            appendEvent("auto_dosing_blocked", at: now, ["reason": .string(reason.rawValue)])
        }
        lastBlockReason = decision.state == .blocked ? decision.reason : nil
        autoDecision = decision
    }

    private var forcedBlockReason: AutoDosingBlockReason? {
        for fault in faults { if case .forcedBlock(let reason) = fault { return reason } }
        return nil
    }

    private func autoDosingState(now: Date) -> AutoDosingState? {
        guard let d = autoDecision else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = lastAutoDoseEnd.flatMap { calendar.isDate($0, inSameDayAs: now) ? $0 : nil }
        return AutoDosingState(state: d.state, reason: d.reason, nextCheckUtc: d.nextCheck, lastDoseUtc: today,
                               dosedTodayMl: round1(dosedToday(now: now)))
    }

    private func finishJob(_ finished: Job, dosedMl: Double, aborted: Bool, at end: Date) {
        job = nil
        if !finished.isCalibration {
            doseLog.append(DoseEntry(end: end, ml: dosedMl))
            lastDosingEnd = end
        }
        if finished.isAuto {
            lastAutoDoseEnd = end
            autoDoseEnds.append(end)
            appendEvent("auto_dose_finished", at: end, [
                "job_id": .string(finished.id), "dosed_ml": .number(dosedMl),
                "ec_mS_cm": .number(measure(end).0.ecMsCm ?? 0), "aborted": .bool(aborted),
            ])
            return
        }
        appendEvent("dosing_finished", at: end, [
            "job_id": .string(finished.id), "dosed_ml": .number(dosedMl),
            "source": .string(finished.isCalibration ? "calibration" : "app"), "aborted": .bool(aborted),
        ])
    }

    // MARK: Tauchpumpe

    private func levelIsEmpty(_ now: Date) -> Bool {
        faults.contains(.tankEmpty) || signal(.levelPct, at: now) <= 0
    }

    private func updateCirculation(now: Date, silent: Bool) {
        let on: Bool
        let reason: CirculationReason
        if levelIsEmpty(now) {
            (on, reason) = (false, .dryRunProtection)
        } else {
            switch circulationMode {
            case .on: (on, reason) = (true, .manual)
            case .off: (on, reason) = (false, .manual)
            default: (on, reason) = (scheduleWantsCirculation(now), .schedule)
            }
        }
        guard silent || on != circulation.on || reason != circulation.reason || circulationMode != circulation.mode else { return }
        let changed = on != circulation.on || reason != circulation.reason || circulationMode != circulation.mode
        circulation = Circulation(on: on, mode: circulationMode, reason: reason,
                                  sinceUtc: changed ? now : circulation.sinceUtc)
        if !silent {
            appendEvent("circulation_changed", at: now, [
                "on": .bool(on), "mode": .string(circulationMode.rawValue), "reason": .string(reason.rawValue),
            ])
        }
    }

    private func scheduleWantsCirculation(_ now: Date) -> Bool {
        // Fenster und optionaler Zyklus: gemeinsame Logik in `CirculationPlan` (API.md v1.1).
        CirculationPlan.wantsPump(store.schedules.circulation, at: now, timeZone: TimeZone(identifier: store.timezone) ?? timeZone)
    }

    // MARK: Dosierung: die Prüfungen der Firmware (API.md Abschnitt 6, in dieser Reihenfolge)

    /// Entscheidung 1 (Noah, 2026-12-20): 1 Schritt = 10 ms Pumpenlaufzeit (`API.md` Abschnitt 6).
    static let secondsPerStep = 0.01

    /// Laufzeit für `ml` bei der aktuellen Kalibrierung (Schritte = ml × `steps_per_ml`).
    private func pumpSeconds(forMl ml: Double) -> Double {
        ml * max(store.dosing.stepsPerMl, 0) * MockDeviceClient.secondsPerStep
    }

    private func validateDosing(volumeMl ml: Double, now: Date) throws {
        let settings = store.dosing
        let maxSingle = min(settings.maxSingleMl, store.hardLimits.maxSingleMl)
        // 1./2. Menge im erlaubten Bereich (Untergrenze 0,1 ml laut Fehlerbeispiel in API.md Abschnitt 9)
        guard ml >= 0.1, ml <= maxSingle else {
            throw DeviceError.api(422, "volume_out_of_range",
                                  message: "Menge muss zwischen 0,1 und \(MockDeviceClient.germanNumber(maxSingle)) ml liegen.",
                                  details: ["field": .string("volume_ml"), "min": .number(0.1), "max": .number(maxSingle)])
        }
        // 3. Stundenmenge
        let used = hourlyDosed(now: now) + (job.map { $0.isCalibration ? 0 : $0.volumeMl } ?? 0)
        guard used + ml <= settings.maxPerHourMl + 1e-9 else {
            throw DeviceError.api(409, "dosing_limit_reached", message: "Stundenlimit erreicht.",
                                  details: ["limit_ml": .number(settings.maxPerHourMl), "used_ml": .number(used)])
        }
        // 4. Mindestabstand
        if let last = lastDosingEnd, now.timeIntervalSince(last) < Double(settings.minIntervalS) {
            let wait = Double(settings.minIntervalS) - now.timeIntervalSince(last)
            throw DeviceError.api(409, "dosing_too_soon", message: "Mindestabstand noch nicht erreicht.",
                                  details: ["retry_after_s": .number(wait.rounded(.up))])
        }
        // 5. Kalibriert
        guard settings.stepsPerMl > 0 else {
            throw DeviceError.api(409, "not_calibrated", message: "Dosierpumpe nicht kalibriert.")
        }
        // 6.–8.
        try checkBusyCirculationLevel(now: now)
    }

    private func checkBusyCirculationLevel(now: Date) throws {
        if job != nil { throw DeviceError.api(409, "dosing_busy", message: "Es läuft bereits eine Dosierung.") }
        if store.dosing.requireCirculation && !circulation.on && !levelIsEmpty(now) {
            throw DeviceError.api(409, "circulation_off", message: "Tauchpumpe ist aus.")
        }
        if levelIsEmpty(now) { throw DeviceError.api(409, "dry_run_protection", message: "Tank leer, Pumpe gesperrt.") }
    }

    private func hourlyDosed(now: Date) -> Double {
        let recent = doseLog.filter { $0.end > now.addingTimeInterval(-3600) }.reduce(0) { $0 + $1.ml }
        let running = (job.flatMap { $0.isCalibration ? nil : $0.volumeMl }) ?? 0
        let forced = faults.contains(.dosingLimitReached) ? store.dosing.maxPerHourMl : 0
        return recent + running + forced
    }

    private func dosedToday(now: Date) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let startOfDay = calendar.startOfDay(for: now)
        return doseLog.filter { $0.end >= startOfDay }.reduce(0) { $0 + $1.ml }
    }

    // MARK: Alarme

    private func updateAlarms(now: Date, measurements: Measurements, status: MetricMap<SensorStatus>,
                              dosingBlocked: Bool, hourly: Double) -> [Alarm] {
        var current: [String: Alarm] = [:]
        func raise(_ code: String, _ severity: Severity, value: Double? = nil, limit: Double? = nil) {
            current[code] = Alarm(code: code, severity: severity, sinceUtc: activeAlarms[code]?.sinceUtc ?? now, value: value, limit: limit)
        }
        for metric in Metric.allCases {
            if status[metric] == .error { raise("sensor_error:\(metric.rawValue)", .warning) }
            guard let value = measurements[metric], let threshold = store.thresholds[metric] else { continue }
            if let min = threshold.min, value < min { raise("\(metric.rawValue)_low", .warning, value: value, limit: min) }
            if let max = threshold.max, value > max { raise("\(metric.rawValue)_high", .warning, value: value, limit: max) }
        }
        if levelIsEmpty(now) { raise("level_empty", .critical) }
        if faults.contains(.criticalAlarm) { raise("failsafe_active", .critical) }
        if dosingBlocked { raise("dosing_limit_reached", .warning, value: hourly, limit: store.dosing.maxPerHourMl) }

        for (code, alarm) in current.sorted(by: { $0.key < $1.key }) where activeAlarms[code] == nil {
            var data: [String: JSONValue] = ["code": .string(code), "severity": .string(alarm.severity.rawValue)]
            if let v = alarm.value { data["value"] = .number(v) }
            if let l = alarm.limit { data["limit"] = .number(l) }
            appendEvent("alarm_raised", at: now, data)
        }
        for code in activeAlarms.keys.sorted() where current[code] == nil {
            appendEvent("alarm_cleared", at: now, ["code": .string(code)])
        }
        activeAlarms = current
        return current.values.sorted { ($0.sinceUtc, $0.code) < ($1.sinceUtc, $1.code) }
    }

    private func appendEvent(_ type: String, at date: Date, _ data: [String: JSONValue]) {
        eventLog.append(DeviceEvent(tUtc: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)), type: type, data: data))
    }

    private func seedHistory(now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        for dayOffset in [-1, 0] {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: calendar.startOfDay(for: now)),
                  let at = calendar.date(byAdding: .second, value: 8 * 3600 + 5, to: day), at < now else { continue }
            let id = String(format: "d-%04d", 40 + dayOffset + 1)
            appendEvent("dosing_finished", at: at, ["job_id": .string(id), "dosed_ml": .number(2), "source": .string("schedule"), "aborted": .bool(false)])
            doseLog.append(DoseEntry(end: at, ml: 2))
        }
        lastDosingEnd = doseLog.last?.end
    }

    // MARK: Einstellungen: Validierung und Merge-Patch

    private func validate(_ s: DeviceSettings) -> DeviceError? {
        func fail(_ field: String, _ text: String) -> DeviceError {
            .api(422, "validation_failed", message: text, details: ["field": .string(field)])
        }
        if s.hardLimits != store.hardLimits { return fail("hard_limits", "hard_limits sind schreibgeschützt.") }
        if s.dosing.maxSingleMl <= 0 || s.dosing.maxSingleMl > s.hardLimits.maxSingleMl { return fail("dosing.max_single_ml", "Außerhalb der Hardgrenze.") }
        if s.dosing.maxPerHourMl <= 0 || s.dosing.maxPerHourMl > s.hardLimits.maxPerHourMl { return fail("dosing.max_per_hour_ml", "Außerhalb der Hardgrenze.") }
        if s.dosing.stepsPerMl < 0 { return fail("dosing.steps_per_ml", "Darf nicht negativ sein.") }
        if (s.dosing.fertilizerName?.count ?? 0) > 40 { return fail("dosing.fertilizer_name", "Höchstens 40 Zeichen.") }
        if s.dosing.minIntervalS < 0 { return fail("dosing.min_interval_s", "Darf nicht negativ sein.") }
        if s.logging.intervalS < 1 { return fail("logging.interval_s", "Mindestens 1 s.") }
        for (metric, t) in s.thresholds.values {
            if let lo = t.min, let hi = t.max, lo > hi { return fail("thresholds.\(metric.rawValue)", "min darf nicht größer als max sein.") }
        }
        if s.schedules.circulation.count > 8 || s.schedules.dosing.count > 8 { return fail("schedules", "Höchstens 8 Zeilen je Liste.") }
        let timeFormat = #/^([01]\d|2[0-3]):[0-5]\d$/#
        for c in s.schedules.circulation where c.startLocal.wholeMatch(of: timeFormat) == nil || c.endLocal.wholeMatch(of: timeFormat) == nil {
            return fail("schedules.circulation", "Zeit im Format HH:mm erwartet.")
        }
        for c in s.schedules.circulation {
            if let cycle = c.cycle, cycle.onS <= 0 || cycle.offS <= 0 {
                return fail("schedules.circulation", "Ein Zyklus braucht Sekunden größer als 0 für „an“ und „aus“.")
            }
        }
        if let a = s.autoDosing {
            let numbers = [a.targetEcMsCm, a.bandMsCm, a.doseMl, a.maxMlPerDay, a.mixWaitS.map(Double.init), a.maxDosesPerHour.map(Double.init)]
            if numbers.contains(where: { $0.map { $0 <= 0 } ?? false }) { return fail("auto_dosing", "Werte müssen größer als 0 sein.") }
            if let dose = a.doseMl, dose > s.hardLimits.maxSingleMl { return fail("auto_dosing.dose_ml", "Außerhalb der Hardgrenze.") }
        }
        if let g = s.phGuard, let lo = g.min, let hi = g.max, lo > hi { return fail("ph_guard", "min darf nicht größer als max sein.") }
        for d in s.schedules.dosing {
            if d.timeLocal.wholeMatch(of: timeFormat) == nil { return fail("schedules.dosing", "Zeit im Format HH:mm erwartet.") }
            if d.volumeMl <= 0 || d.volumeMl > s.dosing.maxSingleMl { return fail("schedules.dosing", "Menge außerhalb des erlaubten Bereichs.") }
        }
        return nil
    }

    /// JSON Merge Patch (RFC 7396): Objekte rekursiv, `null` löscht, Arrays werden ersetzt.
    private static func mergePatch(_ target: JSONValue, into patch: JSONValue) -> JSONValue {
        guard case .object(let p) = patch else { return patch }
        var result: [String: JSONValue] = [:]
        if case .object(let t) = target { result = t }
        for (key, value) in p {
            if value.isNull { result.removeValue(forKey: key) }
            else { result[key] = mergePatch(result[key] ?? .null, into: value) }
        }
        return .object(result)
    }

    // MARK: Simulierte Signale (deterministisch in der Zeit)

    private func localHour(_ date: Date) -> Double {
        let t = date.timeIntervalSince1970 + Double(timeZone.secondsFromGMT(for: date))
        return t.truncatingRemainder(dividingBy: 86_400) / 3600
    }

    /// Pseudozufall in [-0.5, 0.5), konstant je 10-s-Fenster und Salz.
    private func noise(_ date: Date, salt: Double) -> Double {
        let k = (date.timeIntervalSince1970 / 10).rounded(.down)
        let x = sin(k * 12.9898 + salt * 78.233) * 43_758.5453
        return (x - x.rounded(.down)) - 0.5
    }

    private func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    /// Rohsignal einer Messgröße zum Zeitpunkt `date`.
    private func signal(_ metric: Metric, at date: Date) -> Double {
        let h = localHour(date)
        let t = date.timeIntervalSince1970
        let daily = sin(2 * .pi * (h - 9) / 24) // Maximum gegen 15 Uhr
        switch metric {
        case .airTempC: return round1(20 + 4 * daily + noise(date, salt: 1) * 0.2)
        case .airHumidityPct: return round1(58 - 8 * daily + noise(date, salt: 2) * 0.8)
        case .lux:
            let sun = max(0, sin(.pi * (h - 6) / 12)) // Tag 6–18 Uhr
            return sun > 0 ? (sun * 18_000 + noise(date, salt: 3) * 300).rounded() : 0
        case .waterTempC:
            let drift = 0.9 * sin(2 * .pi * t / (86_400 * 2.3)) + 0.3 * sin(2 * .pi * t / (86_400 * 0.9))
            return round1(21 + drift + noise(date, salt: 4) * 0.1)
        case .ecMsCm: return ((1.6 + 0.2 * sin(2 * .pi * t / (86_400 * 3.1)) + noise(date, salt: 7) * 0.02) * 100).rounded() / 100
        case .ph: return round1(MockAutoDosingPlaceholders.phBase * 10 + 1.5 * sin(2 * .pi * t / (86_400 * 1.7))) / 10 // Platzhalter, nicht gemessen
        case .airPressureHpa: return round1(1013 + 6 * sin(2 * .pi * t / (86_400 * 3.7)) + noise(date, salt: 8) * 0.2)
        case .waterLevelPct:
            // Sägezahn wie `levelPct`, aber stufenlos: sinkt in 4 Tagen von 100 auf 30 %, danach Nachfüllen.
            let phase = (t / (4 * 86_400)).truncatingRemainder(dividingBy: 1)
            return (100 - 70 * phase).rounded()
        case .levelPct:
            // Sägezahn: sinkt in 5 Tagen von 100 auf 20 %, danach Nachfüllen.
            let phase = (t / (5 * 86_400)).truncatingRemainder(dividingBy: 1)
            return (100 - 80 * phase).rounded()
        }
    }

    /// Ausfälle in den Verlaufsdaten: tägliche EC-Lücke 03:00–03:25 UTC, alle 7 Tage Neustart-Lücke 12:00–12:20 UTC.
    private func hasData(_ metric: Metric, at date: Date) -> Bool {
        if !isInstalled(metric) { return false }
        let secondOfDay = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 86_400)
        let dayIndex = Int((date.timeIntervalSince1970 / 86_400).rounded(.down))
        if dayIndex % 7 == 3, (43_200..<44_400).contains(secondOfDay) { return false }
        if metric == .ecMsCm, (10_800..<12_300).contains(secondOfDay) { return false }
        return true
    }

    private func bucket(_ metric: Metric, start: Date, width: Int, interval: Int, now: Date) -> Aggregate? {
        let samples = min(max(width / interval, 1), 8)
        var values: [Double] = []
        for k in 0..<samples {
            let at = start.addingTimeInterval((Double(k) + 0.5) * Double(width) / Double(samples))
            guard at < now, hasData(metric, at: at) else { continue }
            values.append(signal(metric, at: at))
        }
        guard let lo = values.min(), let hi = values.max() else { return nil }
        let avg = values.reduce(0, +) / Double(values.count)
        func r(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        return Aggregate(avg: r(avg), min: r(lo), max: r(hi))
    }

    // MARK: Standard-Einstellungen (Beispielwerte aus API.md Abschnitt 8, nicht gegen Hardware geprüft)

    private static func defaultSettings() -> DeviceSettings {
        DeviceSettings(
            settingsRev: 7, deviceName: "Herbs", timezone: "Europe/Berlin",
            thresholds: MetricMap([
                .airTempC: Threshold(min: 15, max: 32), .airHumidityPct: Threshold(min: 30, max: 85),
                .waterTempC: Threshold(min: 16, max: 26), .ecMsCm: Threshold(min: 1.0, max: 2.4),
                .ph: Threshold(min: nil, max: nil), .levelPct: Threshold(min: 20, max: nil),
                .lux: Threshold(min: nil, max: nil),
            ]),
            dosing: DosingSettings(stepsPerMl: 140, maxSingleMl: 5, maxPerHourMl: 15, minIntervalS: 60, requireCirculation: true,
                                   calibrationSource: .factory, fertilizerName: "Herbs-Dünger", factoryStepsPerMl: 140),
            hardLimits: HardLimits(maxSingleMl: 10, maxPerHourMl: 30, maxCalibrationSteps: 5000),
            schedules: Schedules(
                circulation: [CirculationSchedule(id: "c1", enabled: true, days: Weekday.week, startLocal: "06:00", endLocal: "22:00")],
                dosing: [DosingSchedule(id: "d1", enabled: true, days: [.mon, .wed, .fri], timeLocal: "08:00", volumeMl: 2.0)]),
            logging: LoggingSettings(intervalS: 10))
    }

    private static func germanNumber(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(v).replacingOccurrences(of: ".", with: ",")
    }
}
