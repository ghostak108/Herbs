import Foundation

/// Messgrößen laut API.md Abschnitt 1. Der Rohwert ist der Feldname im JSON (Einheit steht darin).
nonisolated enum Metric: String, CaseIterable, Codable, Sendable, Hashable, Identifiable {
    case airTempC = "air_temp_C"
    case airHumidityPct = "air_humidity_pct"
    case lux
    case waterTempC = "water_temp_C"
    case ecMsCm = "ec_mS_cm"
    case ph
    case levelPct = "level_pct"

    var id: String { rawValue }

    /// Deutscher Anzeigename.
    var title: String {
        switch self {
        case .airTempC: "Lufttemperatur"
        case .airHumidityPct: "Luftfeuchte"
        case .lux: "Licht"
        case .waterTempC: "Wassertemperatur"
        case .ecMsCm: "Leitfähigkeit (EC)"
        case .ph: "pH-Wert"
        case .levelPct: "Füllstand"
        }
    }

    /// Anzeigeeinheit (leer bei pH).
    var unit: String {
        switch self {
        case .airTempC, .waterTempC: "°C"
        case .airHumidityPct, .levelPct: "%"
        case .lux: "lx"
        case .ecMsCm: "mS/cm"
        case .ph: ""
        }
    }
}

/// `sensor_status` je Messgröße.
nonisolated enum SensorStatus: String, FallbackStringEnum {
    case ok, stale, error, missing
    case notInstalled = "not_installed"
    case unknown
    static var fallback: SensorStatus { .unknown }
}
