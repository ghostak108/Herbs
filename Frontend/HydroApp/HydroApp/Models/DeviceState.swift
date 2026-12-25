import Foundation

// `GET /api/v1/state` und WebSocket-`state` (API.md Abschnitt 4). Identisches Modell für beides.

nonisolated enum TimeSource: String, FallbackStringEnum {
    case ntp, rtc, none, unknown
    static var fallback: TimeSource { .unknown }
}

nonisolated enum CirculationMode: String, FallbackStringEnum {
    case auto, on, off, failsafe, unknown
    static var fallback: CirculationMode { .unknown }
}

nonisolated enum CirculationReason: String, FallbackStringEnum {
    case schedule, manual, failsafe
    case dryRunProtection = "dry_run_protection"
    /// Seit API v1.5: läuft wegen einer Dosis oder ihrer Mischzeit.
    case dosing
    case unknown
    static var fallback: CirculationReason { .unknown }
}

nonisolated enum DosingState: String, FallbackStringEnum {
    case idle, running, blocked, unknown
    static var fallback: DosingState { .unknown }
}

/// Zustand der automatischen Düngung (additiv seit API v1.2).
nonisolated enum AutoDosingPhase: String, FallbackStringEnum {
    case off, idle, blocked, dosing
    case waitingMix = "waiting_mix"
    case unknown
    static var fallback: AutoDosingPhase { .unknown }
}

/// Grund einer Sperre. Unbekannte Gründe (neuere Firmware) werden zu `.unknown` und als allgemeine Pause gezeigt.
nonisolated enum AutoDosingBlockReason: String, FallbackStringEnum {
    case sensorError = "sensor_error"
    case staleValue = "stale_value"
    case outOfRange = "out_of_range"
    case phOutOfRange = "ph_out_of_range"
    case alarmActive = "alarm_active"
    case tankEmpty = "tank_empty"
    case pumpOff = "pump_off"
    /// Seit API v1.5: WLAN länger als 10 min weg.
    case wifiLost = "wifi_lost"
    case notCalibrated = "not_calibrated"
    case rateLimit = "rate_limit"
    case dailyLimit = "daily_limit"
    case unknown
    static var fallback: AutoDosingBlockReason { .unknown }
}

/// Zustand der Klimaautomatik (additiv seit API v1.4). Regelzahlen gibt es im Vertrag nicht.
nonisolated enum ClimatePhase: String, FallbackStringEnum {
    case off, idle, adjusting, blocked, unknown
    static var fallback: ClimatePhase { .unknown }
}

/// Schlüsselwort, kein Freitext. Unbekannte Gründe (neuere Firmware) werden zu `.unknown` und generisch gezeigt.
nonisolated enum ClimateReason: String, FallbackStringEnum {
    case sensorMissing = "sensor_missing"
    case disabled
    case tooWarm = "too_warm"
    case tooCold = "too_cold"
    case tooHumid = "too_humid"
    case tooDry = "too_dry"
    case dryRunProtection = "dry_run_protection"
    case failsafe
    case unknown
    static var fallback: ClimateReason { .unknown }
}

nonisolated enum ClimateEffect: String, FallbackStringEnum {
    case pumpCycleShortened = "pump_cycle_shortened"
    case pumpCycleExtended = "pump_cycle_extended"
    case none
    case unknown
    static var fallback: ClimateEffect { .unknown }
}

nonisolated struct ClimateState: Codable, Sendable, Equatable {
    var state: ClimatePhase
    var reason: ClimateReason?
    var effect: ClimateEffect?
}

nonisolated struct AutoDosingState: Codable, Sendable, Equatable {
    var state: AutoDosingPhase
    /// Nur bei `blocked` gesetzt.
    var reason: AutoDosingBlockReason?
    /// Nur bei `waitingMix`: Ende der Wartezeit.
    var nextCheckUtc: Date?
    var lastDoseUtc: Date?
    var dosedTodayMl: Double

    enum CodingKeys: String, CodingKey {
        case state, reason
        case nextCheckUtc = "next_check_utc"
        case lastDoseUtc = "last_dose_utc"
        case dosedTodayMl = "dosed_today_ml"
    }
}

nonisolated enum Severity: String, FallbackStringEnum {
    case info, warning, critical, unknown
    static var fallback: Severity { .unknown }
}

/// Messwerte; `nil` = Wert nicht verfügbar (Grund steht in `sensorStatus`).
nonisolated struct Measurements: Codable, Sendable, Equatable {
    var airTempC: Double?
    var airHumidityPct: Double?
    var lux: Double?
    var waterTempC: Double?
    var ecMsCm: Double?
    var ph: Double?
    var levelPct: Double?
    /// Additiv seit API v1.4; fehlt bei älteren Geräten (= `nil`).
    var airPressureHpa: Double?
    var waterLevelPct: Double?

    enum CodingKeys: String, CodingKey {
        case airTempC = "air_temp_C"
        case airHumidityPct = "air_humidity_pct"
        case lux
        case waterTempC = "water_temp_C"
        case ecMsCm = "ec_mS_cm"
        case ph
        case levelPct = "level_pct"
        case airPressureHpa = "air_pressure_hpa"
        case waterLevelPct = "water_level_pct"
    }

    subscript(metric: Metric) -> Double? {
        switch metric {
        case .airTempC: airTempC
        case .airHumidityPct: airHumidityPct
        case .lux: lux
        case .waterTempC: waterTempC
        case .ecMsCm: ecMsCm
        case .ph: ph
        case .levelPct: levelPct
        case .airPressureHpa: airPressureHpa
        case .waterLevelPct: waterLevelPct
        }
    }
}

nonisolated struct Circulation: Codable, Sendable, Equatable {
    var on: Bool
    var mode: CirculationMode
    var reason: CirculationReason
    var sinceUtc: Date
    /// Optional (v1.5): Restdauer der Pause in Sekunden, nur bei `mode: off`.
    var remainingS: Int? = nil

    enum CodingKeys: String, CodingKey {
        case on, mode, reason
        case sinceUtc = "since_utc"
        case remainingS = "remaining_s"
    }
}

nonisolated struct Dosing: Codable, Sendable, Equatable {
    var state: DosingState
    var jobId: String?
    var remainingMl: Double
    var dosedLastHourMl: Double
    var dosedTodayMl: Double
    var calibrated: Bool

    enum CodingKeys: String, CodingKey {
        case state
        case jobId = "job_id"
        case remainingMl = "remaining_ml"
        case dosedLastHourMl = "dosed_last_hour_ml"
        case dosedTodayMl = "dosed_today_ml"
        case calibrated
    }
}

nonisolated struct Actuators: Codable, Sendable, Equatable {
    var circulation: Circulation
    var dosing: Dosing
}

/// Aktiver Alarm. `code` bleibt ein String: unbekannte Codes müssen als generische Warnung erscheinen.
nonisolated struct Alarm: Codable, Sendable, Equatable, Identifiable {
    var code: String
    var severity: Severity
    var sinceUtc: Date
    var value: Double?
    var limit: Double?

    var id: String { code }

    enum CodingKeys: String, CodingKey {
        case code, severity, value, limit
        case sinceUtc = "since_utc"
    }
}

nonisolated struct DeviceHealth: Codable, Sendable, Equatable {
    var wifiRssiDbm: Int
    var ip: String
    var sdOk: Bool
    var sdFreeMb: Int
    var heapFreeKb: Int

    enum CodingKeys: String, CodingKey {
        case wifiRssiDbm = "wifi_rssi_dBm"
        case ip
        case sdOk = "sd_ok"
        case sdFreeMb = "sd_free_MB"
        case heapFreeKb = "heap_free_kB"
    }
}

nonisolated struct DeviceState: Codable, Sendable, Equatable {
    var timeUtc: Date
    var timeSource: TimeSource
    var timeValid: Bool
    var uptimeS: Int
    var measurements: Measurements
    var sensorStatus: MetricMap<SensorStatus>
    var actuators: Actuators
    /// Optional (additiv seit API v1.2); fehlt bei älteren Geräten.
    var autoDosing: AutoDosingState?
    /// Optional (additiv seit API v1.4); fehlt bei älteren Geräten (= aus, Grund „kein Klimasensor“).
    var climate: ClimateState?
    var alarms: [Alarm]
    var device: DeviceHealth

    enum CodingKeys: String, CodingKey {
        case timeUtc = "time_utc"
        case timeSource = "time_source"
        case timeValid = "time_valid"
        case uptimeS = "uptime_s"
        case measurements
        case sensorStatus = "sensor_status"
        case actuators, alarms, device
        case autoDosing = "auto_dosing"
        case climate
    }
}

/// `GET /api/v1/info` (ohne Token).
nonisolated struct DeviceInfo: Codable, Sendable, Equatable {
    var deviceId: String
    var deviceName: String
    var apiVersion: Int
    var firmwareVersion: String
    var pairingRequired: Bool

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case deviceName = "device_name"
        case apiVersion = "api_version"
        case firmwareVersion = "firmware_version"
        case pairingRequired = "pairing_required"
    }

    /// API-Version, die diese App-Version kennt.
    static let supportedApiVersion = 1
}

/// `POST /api/v1/pair`.
nonisolated struct PairRequest: Codable, Sendable, Equatable {
    var pin: String
    var clientName: String

    enum CodingKeys: String, CodingKey {
        case pin
        case clientName = "client_name"
    }
}

nonisolated struct PairResponse: Codable, Sendable, Equatable {
    var token: String
    var deviceId: String

    enum CodingKeys: String, CodingKey {
        case token
        case deviceId = "device_id"
    }
}
