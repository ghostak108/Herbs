import Foundation

// Gemeinsame Bausteine der Modelle (API.md v1).
//
// Das Projekt setzt SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor. Alle Typen in Models/ und Client/
// sind deshalb ausdrücklich `nonisolated`: Sie werden im Netzwerk-/Hintergrundkontext dekodiert.

/// JSON-Schlüssel, die erst zur Laufzeit feststehen (z. B. Messgrößen als Objektschlüssel).
nonisolated struct DynamicKey: CodingKey, Hashable, ExpressibleByStringLiteral {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
    init(_ string: String) { self.stringValue = string }
    init(stringLiteral value: String) { self.stringValue = value }
}

/// Enum aus einem String mit Rückfall auf `fallback` für unbekannte Werte (API.md Abschnitt 1:
/// unbekannte Inhalte dürfen die App nicht abstürzen lassen).
nonisolated protocol FallbackStringEnum: RawRepresentable, Codable, Sendable, Hashable, CaseIterable
where RawValue == String {
    static var fallback: Self { get }
}

nonisolated extension FallbackStringEnum {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.fallback
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Wörterbuch „Messgröße → Wert“. Eigener Typ, weil `JSONDecoder` Dictionaries mit Enum-Schlüsseln
/// nicht als Objekt, sondern als Array behandelt. `null` und unbekannte Messgrößen werden ausgelassen.
nonisolated struct MetricMap<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    var values: [Metric: Value]

    init(_ values: [Metric: Value] = [:]) { self.values = values }

    subscript(metric: Metric) -> Value? {
        get { values[metric] }
        set { values[metric] = newValue }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        var result: [Metric: Value] = [:]
        for key in container.allKeys {
            guard let metric = Metric(rawValue: key.stringValue) else { continue }
            if let value = try container.decodeIfPresent(Value.self, forKey: key) {
                result[metric] = value
            }
        }
        values = result
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        for (metric, value) in values.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            try container.encode(value, forKey: DynamicKey(metric.rawValue))
        }
    }
}

/// Beliebiger JSON-Wert, z. B. für `details` in Fehlern und `data` in Ereignissen.
nonisolated enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else if let v = try? c.decode([String: JSONValue].self) { self = .object(v) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unbekannter JSON-Wert") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// Baut einen `JSONValue` aus einem beliebigen Encodable.
    init<T: Encodable>(encoding value: T) throws {
        let data = try APICoding.encoder().encode(value)
        self = try APICoding.decoder().decode(JSONValue.self, from: data)
    }

    var string: String? { if case .string(let v) = self { v } else { nil } }
    var double: Double? { if case .number(let v) = self { v } else { nil } }
    /// Ganzzahl ohne Nachkommastellen. `nil`, wenn die Zahl nicht in `Int` passt (`Int(1e20)` würde abstürzen).
    var int: Int? { double.flatMap { Int(exactly: $0.rounded(.towardZero)) } }
    var bool: Bool? { if case .bool(let v) = self { v } else { nil } }
    var isNull: Bool { if case .null = self { true } else { false } }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { o[key] } else { nil }
    }
}

/// Einheitliche Encoder/Decoder: Zeitstempel sind UTC-ISO-8601 in Sekunden (`2026-12-14T10:15:30Z`).
nonisolated enum APICoding {
    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// Dekodiert immer im Hintergrund. `nonisolated async` allein genügt nicht: Mit „Approachable Concurrency“ liefe es
    /// auf dem Actor des Aufrufers, also meist auf dem Hauptthread (30 Tage Verlauf: bis 1000 Punkte).
    @concurrent static func decodeInBackground<T: Decodable & Sendable>(_ type: T.Type, from data: Data) async throws -> T {
        try decoder().decode(type, from: data)
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }
}

nonisolated extension Double {
    /// Umwandlung für Zahlen vom Gerät, die nie abstürzt: schneidet Nachkommastellen ab und begrenzt auf ±10^15.
    /// Die Grenze liegt weit unter `Int.max`, damit auch das Weiterrechnen (`+ 30`) nicht überläuft. Keine Zahl ergibt 0.
    var clampedInt: Int { isNaN ? 0 : Int(Swift.min(Swift.max(self, -1e15), 1e15)) }
}

nonisolated extension Date {
    /// `false` für Zeitstempel vor dem ersten Zeitabgleich des Geräts (1970 plus Betriebszeit, API.md Abschnitt 6).
    /// Grenze 2020-01-01: älter als das Projekt, also nie eine echte Gerätezeit.
    var isDeviceTimeSet: Bool { timeIntervalSince1970 >= 1_577_836_800 }
}
