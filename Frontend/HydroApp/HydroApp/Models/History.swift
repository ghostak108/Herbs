import Foundation

// `GET /api/v1/history` (API.md Abschnitt 5) und `GET /api/v1/events`.

nonisolated struct Aggregate: Codable, Sendable, Equatable {
    var avg: Double
    var min: Double
    var max: Double
}

/// Ein Bucket. `values` enthält nur Messgrößen mit Daten; fehlt eine, zeichnet die App eine Lücke.
nonisolated struct HistoryPoint: Codable, Sendable, Equatable {
    /// Beginn des Buckets.
    var tUtc: Date
    var values: MetricMap<Aggregate>

    subscript(metric: Metric) -> Aggregate? { values[metric] }

    init(tUtc: Date, values: MetricMap<Aggregate>) {
        self.tUtc = tUtc
        self.values = values
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        tUtc = try container.decode(Date.self, forKey: "t_utc")
        var result: [Metric: Aggregate] = [:]
        for key in container.allKeys where key.stringValue != "t_utc" {
            guard let metric = Metric(rawValue: key.stringValue) else { continue }
            if let value = try container.decodeIfPresent(Aggregate.self, forKey: key) {
                result[metric] = value
            }
        }
        values = MetricMap(result)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        try container.encode(tUtc, forKey: "t_utc")
        for (metric, value) in values.values.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            try container.encode(value, forKey: DynamicKey(metric.rawValue))
        }
    }
}

nonisolated struct HistoryResponse: Codable, Sendable, Equatable {
    var fromUtc: Date
    var toUtc: Date
    /// Tatsächlich verwendete Bucket-Breite in Sekunden. Nicht auf den angefragten Wert verlassen.
    var resS: Int
    var fields: [String]
    var points: [HistoryPoint]

    enum CodingKeys: String, CodingKey {
        case fromUtc = "from_utc"
        case toUtc = "to_utc"
        case resS = "res_s"
        case fields, points
    }
}

/// Ereignis aus `GET /events` und WebSocket-`event`. `type` und `data` bleiben offen (Abschnitt 7).
nonisolated struct DeviceEvent: Codable, Sendable, Equatable, Identifiable {
    var tUtc: Date
    var type: String
    var data: [String: JSONValue]

    var id: String { "\(type)@\(tUtc.timeIntervalSince1970)" }

    enum CodingKeys: String, CodingKey {
        case tUtc = "t_utc"
        case type, data
    }

    init(tUtc: Date, type: String, data: [String: JSONValue] = [:]) {
        self.tUtc = tUtc
        self.type = type
        self.data = data
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tUtc = try c.decode(Date.self, forKey: .tUtc)
        type = try c.decode(String.self, forKey: .type)
        data = try c.decodeIfPresent([String: JSONValue].self, forKey: .data) ?? [:]
    }
}

nonisolated struct EventsResponse: Codable, Sendable, Equatable {
    var events: [DeviceEvent]
}
