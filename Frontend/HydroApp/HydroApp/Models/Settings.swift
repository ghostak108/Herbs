import Foundation

// `GET/PUT /api/v1/settings` (API.md Abschnitt 8).

nonisolated enum Weekday: String, FallbackStringEnum {
    case mon, tue, wed, thu, fri, sat, sun, unknown
    static var fallback: Weekday { .unknown }

    static let week: [Weekday] = [.mon, .tue, .wed, .thu, .fri, .sat, .sun]

    /// Kalenderwochentag (1 = Sonntag, wie `Calendar`) → `Weekday`.
    init(calendarWeekday n: Int) {
        let order: [Weekday] = [.sun, .mon, .tue, .wed, .thu, .fri, .sat]
        self = order[(n - 1 + 7) % 7]
    }

    var previous: Weekday {
        let i = Weekday.week.firstIndex(of: self) ?? 0
        return Weekday.week[(i + 6) % 7]
    }
}

/// `nil` bei `min`/`max` = keine Grenze.
nonisolated struct Threshold: Codable, Sendable, Equatable {
    var min: Double?
    var max: Double?
}

/// Woher `dosing.steps_per_ml` stammt (API v1.3). Unbekannte Werte (neuere Firmware) werden zu `.unknown`.
nonisolated enum CalibrationSource: String, FallbackStringEnum {
    case factory, user, unknown
    static var fallback: CalibrationSource { .unknown }
}

nonisolated struct DosingSettings: Codable, Sendable, Equatable {
    var stepsPerMl: Double
    var maxSingleMl: Double
    var maxPerHourMl: Double
    var minIntervalS: Int
    var requireCirculation: Bool
    /// Optional (v1.3): fehlt bei älteren Geräten, die App zeigt dann weder „Werk“ noch „Eigener Dünger“.
    var calibrationSource: CalibrationSource? = nil
    var fertilizerName: String? = nil
    /// Nur lesbar; Ziel von „Zurück auf Werk“. `nil` = es gibt keinen Werkswert.
    var factoryStepsPerMl: Double? = nil

    enum CodingKeys: String, CodingKey {
        case calibrationSource = "calibration_source"
        case fertilizerName = "fertilizer_name"
        case factoryStepsPerMl = "factory_steps_per_ml"
        case stepsPerMl = "steps_per_ml"
        case maxSingleMl = "max_single_ml"
        case maxPerHourMl = "max_per_hour_ml"
        case minIntervalS = "min_interval_s"
        case requireCirculation = "require_circulation"
    }
}

/// Schreibgeschützt (fest in der Firmware); die App nutzt sie für Eingabegrenzen.
nonisolated struct HardLimits: Codable, Sendable, Equatable {
    var maxSingleMl: Double
    var maxPerHourMl: Double
    var maxCalibrationSteps: Int
    /// Optional (v1.5): harte Tagesmenge und höchste Laufzeit einer Dosis; fehlen bei älteren Geräten.
    var maxPerDayMl: Double? = nil
    var maxRunS: Double? = nil

    enum CodingKeys: String, CodingKey {
        case maxPerDayMl = "max_per_day_ml"
        case maxRunS = "max_run_s"
        case maxSingleMl = "max_single_ml"
        case maxPerHourMl = "max_per_hour_ml"
        case maxCalibrationSteps = "max_calibration_steps"
    }
}

/// Automatische Düngung (additiv seit API v1.2). Alle Zahlen `nil`, solange sie nicht festgelegt sind:
/// dann dosiert das Gerät nicht (Zustand `off`). Die Werte legt Noah mit der Firmware fest.
nonisolated struct AutoDosingSettings: Codable, Sendable, Equatable {
    var enabled: Bool
    var targetEcMsCm: Double?
    var bandMsCm: Double?
    var doseMl: Double?
    var mixWaitS: Int?
    var maxDosesPerHour: Int?
    var maxMlPerDay: Double?

    enum CodingKeys: String, CodingKey {
        case enabled
        case targetEcMsCm = "target_ec_mS_cm"
        case bandMsCm = "band_mS_cm"
        case doseMl = "dose_ml"
        case mixWaitS = "mix_wait_s"
        case maxDosesPerHour = "max_doses_per_hour"
        case maxMlPerDay = "max_ml_per_day"
    }

    /// Alle Parameter gesetzt (sonst darf nicht automatisch gedüngt werden).
    var isComplete: Bool {
        targetEcMsCm != nil && bandMsCm != nil && doseMl != nil && mixWaitS != nil && maxDosesPerHour != nil && maxMlPerDay != nil
    }
}

/// Sperrgrenzen für die automatische Düngung (additiv seit API v1.2); `nil` = keine Grenze.
/// Klimaautomatik an/aus (additiv seit API v1.4). Bewusst keine Regelwerte (legt Noah mit der Firmware fest).
nonisolated struct ClimateSettings: Codable, Sendable, Equatable {
    var enabled: Bool
}

nonisolated struct PhGuard: Codable, Sendable, Equatable {
    var min: Double?
    var max: Double?
}

nonisolated struct CirculationSchedule: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var enabled: Bool
    var days: [Weekday]
    /// Lokale Zeit der `timezone`, Format `HH:mm`.
    var startLocal: String
    var endLocal: String
    /// Optional (additiv seit API v1.1): Intervall innerhalb des Fensters. `nil` = Dauerbetrieb im Fenster.
    var cycle: CirculationCycle? = nil
    /// Felder neuerer Geräte, die diese App nicht kennt: unverändert mitsenden (die Liste wird komplett ersetzt).
    var unknown: [String: JSONValue] = [:]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, enabled, days, cycle
        case startLocal = "start_local"
        case endLocal = "end_local"
    }
}

/// `cycle` einer Zeitplanzeile der Tauchpumpe: `on_s` Sekunden an, danach `off_s` Sekunden aus, wiederholt bis Fensterende.
nonisolated struct CirculationCycle: Codable, Sendable, Equatable {
    var onS: Int
    var offS: Int
    var unknown: [String: JSONValue] = [:]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case onS = "on_s"
        case offS = "off_s"
    }
}

nonisolated struct DosingSchedule: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var enabled: Bool
    var days: [Weekday]
    var timeLocal: String
    var volumeMl: Double
    var unknown: [String: JSONValue] = [:]

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id, enabled, days
        case timeLocal = "time_local"
        case volumeMl = "volume_ml"
    }
}

// Eigenes Lesen und Schreiben, damit unbekannte Felder erhalten bleiben (in Erweiterungen, der Memberwise-Init bleibt).

nonisolated extension CirculationSchedule {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        days = try c.decode([Weekday].self, forKey: .days)
        startLocal = try c.decode(String.self, forKey: .startLocal)
        endLocal = try c.decode(String.self, forKey: .endLocal)
        cycle = try c.decodeIfPresent(CirculationCycle.self, forKey: .cycle)
        unknown = try decoder.unknownFields(besides: CodingKeys.self)
    }

    func encode(to encoder: Encoder) throws {
        try encoder.encodeUnknownFields(unknown)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(days, forKey: .days)
        try c.encode(startLocal, forKey: .startLocal)
        try c.encode(endLocal, forKey: .endLocal)
        try c.encodeIfPresent(cycle, forKey: .cycle)
    }
}

nonisolated extension CirculationCycle {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onS = try c.decode(Int.self, forKey: .onS)
        offS = try c.decode(Int.self, forKey: .offS)
        unknown = try decoder.unknownFields(besides: CodingKeys.self)
    }

    func encode(to encoder: Encoder) throws {
        try encoder.encodeUnknownFields(unknown)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(onS, forKey: .onS)
        try c.encode(offS, forKey: .offS)
    }
}

nonisolated extension DosingSchedule {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        days = try c.decode([Weekday].self, forKey: .days)
        timeLocal = try c.decode(String.self, forKey: .timeLocal)
        volumeMl = try c.decode(Double.self, forKey: .volumeMl)
        unknown = try decoder.unknownFields(besides: CodingKeys.self)
    }

    func encode(to encoder: Encoder) throws {
        try encoder.encodeUnknownFields(unknown)
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(days, forKey: .days)
        try c.encode(timeLocal, forKey: .timeLocal)
        try c.encode(volumeMl, forKey: .volumeMl)
    }
}

private nonisolated extension Decoder {
    func unknownFields<K: CodingKey & CaseIterable>(besides _: K.Type) throws -> [String: JSONValue] {
        let known = Set(K.allCases.map(\.stringValue))
        let c = try container(keyedBy: DynamicKey.self)
        var result: [String: JSONValue] = [:]
        for key in c.allKeys where !known.contains(key.stringValue) {
            result[key.stringValue] = try c.decode(JSONValue.self, forKey: key)
        }
        return result
    }
}

private nonisolated extension Encoder {
    func encodeUnknownFields(_ fields: [String: JSONValue]) throws {
        var c = container(keyedBy: DynamicKey.self)
        for (key, value) in fields { try c.encode(value, forKey: DynamicKey(key)) }
    }
}

nonisolated struct Schedules: Codable, Sendable, Equatable {
    var circulation: [CirculationSchedule]
    var dosing: [DosingSchedule]
}

nonisolated struct LoggingSettings: Codable, Sendable, Equatable {
    var intervalS: Int

    enum CodingKeys: String, CodingKey { case intervalS = "interval_s" }
}

nonisolated struct DeviceSettings: Codable, Sendable, Equatable {
    var settingsRev: Int
    var deviceName: String
    var timezone: String
    var thresholds: MetricMap<Threshold>
    var dosing: DosingSettings
    var hardLimits: HardLimits
    var schedules: Schedules
    var logging: LoggingSettings
    /// Optional (additiv seit API v1.2); fehlt bei älteren Geräten.
    var autoDosing: AutoDosingSettings? = nil
    var phGuard: PhGuard? = nil
    /// Optional (additiv seit API v1.4); fehlt = aus.
    var climateControl: ClimateSettings? = nil

    enum CodingKeys: String, CodingKey {
        case settingsRev = "settings_rev"
        case deviceName = "device_name"
        case timezone, thresholds, dosing
        case hardLimits = "hard_limits"
        case schedules, logging
        case autoDosing = "auto_dosing"
        case phGuard = "ph_guard"
        case climateControl = "climate_control"
    }
}

/// Wert in einem Merge-Patch: unverändert lassen, setzen oder (bei Schwellwerten) löschen.
nonisolated enum PatchValue<T: Sendable & Equatable>: Sendable, Equatable {
    case unchanged
    case set(T)
    case clear
}

/// Body von `PUT /settings`: JSON Merge Patch (RFC 7396) plus Pflichtfeld `settings_rev`.
/// `null` löscht einen Schwellwert; die Zeitplan-Arrays werden komplett ersetzt.
nonisolated struct SettingsPatch: Encodable, Sendable, Equatable {
    var settingsRev: Int
    /// Oberste Ebene des Patches (ohne `settings_rev`).
    private(set) var changes: [String: JSONValue] = [:]

    init(settingsRev: Int) { self.settingsRev = settingsRev }

    /// Setzt `value` am verschachtelten Pfad (legt Zwischenobjekte an).
    mutating func set(_ path: [String], to value: JSONValue) {
        guard let first = path.first else { return }
        if path.count == 1 {
            changes[first] = value
            return
        }
        var nested = SettingsPatch(settingsRev: settingsRev)
        if case .object(let existing)? = changes[first] { nested.changes = existing }
        nested.set(Array(path.dropFirst()), to: value)
        changes[first] = .object(nested.changes)
    }

    mutating func setDeviceName(_ name: String) { set(["device_name"], to: .string(name)) }

    mutating func setStepsPerMl(_ value: Double) { set(["dosing", "steps_per_ml"], to: .number(value)) }

    /// `nil` löscht den Namen (Merge Patch: `null`).
    mutating func setFertilizerName(_ name: String?) { set(["dosing", "fertilizer_name"], to: name.map { .string($0) } ?? .null) }

    mutating func setThreshold(_ metric: Metric, min: PatchValue<Double> = .unchanged, max: PatchValue<Double> = .unchanged) {
        for (key, bound) in [("min", min), ("max", max)] {
            switch bound {
            case .unchanged: break
            case .set(let v): set(["thresholds", metric.rawValue, key], to: .number(v))
            case .clear: set(["thresholds", metric.rawValue, key], to: .null)
            }
        }
    }

    /// Nur der Schalter; Ziel, Band, Dosis und Grenzen bleiben, wie sie sind (Merge-Patch).
    mutating func setAutoDosingEnabled(_ enabled: Bool) { set(["auto_dosing", "enabled"], to: .bool(enabled)) }

    mutating func setClimateControlEnabled(_ enabled: Bool) { set(["climate_control", "enabled"], to: .bool(enabled)) }

    mutating func replaceCirculationSchedules(_ list: [CirculationSchedule]) throws {
        set(["schedules", "circulation"], to: try JSONValue(encoding: list))
    }

    mutating func replaceDosingSchedules(_ list: [DosingSchedule]) throws {
        set(["schedules", "dosing"], to: try JSONValue(encoding: list))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        try container.encode(settingsRev, forKey: "settings_rev")
        for (key, value) in changes.sorted(by: { $0.key < $1.key }) {
            try container.encode(value, forKey: DynamicKey(key))
        }
    }
}
