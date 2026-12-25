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
    /// Optional (v1.5): Kennung vom Gerät (JSON-Feld `id`), eindeutig auch über Neustarts.
    var eventId: String?

    /// Kennung vom Gerät. Ältere Firmware schickt keine: dann Typ, Zeit und Alarmcode oder Auftrag, denn Zeitstempel
    /// haben nur Sekundenauflösung und zwei Alarme derselben Sekunde wären sonst dieselbe Meldung.
    var id: String {
        if let eventId, !eventId.isEmpty { return eventId }
        let subject = data["code"]?.string ?? data["job_id"]?.string ?? ""
        return "\(type)@\(tUtc.timeIntervalSince1970)#\(subject)"
    }

    /// Führt nachgeladene mit bekannten Ereignissen zusammen: jede Kennung einmal, neueste zuerst, höchstens `limit`.
    /// Ereignisse ohne gültige Uhrzeit stehen vorn: `GET /events` liefert sie nicht nach, sie dürfen nicht herausfallen.
    /// Was vor `since` liegt, fällt weg. Wird es zu viel, gehen zuerst Schaltungen nach Zeitplan, nie ein Alarm an ihrer Stelle.
    static func merged(_ known: [DeviceEvent], with loaded: [DeviceEvent], limit: Int, since: Date = .distantPast) -> [DeviceEvent] {
        var seen = Set<String>()
        let unique = (loaded + known).filter { seen.insert($0.id).inserted }
        let undated = unique.filter { !$0.tUtc.isDeviceTimeSet }
        let dated = unique.filter { $0.tUtc.isDeviceTimeSet && $0.tUtc >= since }.enumerated()
            .sorted { ($1.element.tUtc, $0.offset) < ($0.element.tUtc, $1.offset) }   // gleiche Sekunde: Reihenfolge bleibt
            .map(\.element)
        let all = undated + dated
        guard all.count > limit else { return all }
        var routineLeft = Swift.max(0, limit - all.filter { !$0.isRoutine }.count)
        return Array(all.filter { event in
            guard event.isRoutine else { return true }
            routineLeft -= 1
            return routineLeft >= 0
        }.prefix(limit))
    }

    /// Alltag nach Plan: Die Pumpe schaltet nach Zeitplan, oder das Düngen wartet, weil sie gerade steht.
    /// Bis zu 96-mal am Tag; im Standardmodus nicht gezeigt.
    var isRoutine: Bool {
        switch type {
        case "circulation_changed": data["reason"]?.string == CirculationReason.schedule.rawValue
        case "auto_dosing_blocked": data["reason"]?.string == AutoDosingBlockReason.pumpOff.rawValue
        default: false
        }
    }

    enum CodingKeys: String, CodingKey {
        case tUtc = "t_utc"
        case type, data
        case eventId = "id"
    }

    init(tUtc: Date, type: String, data: [String: JSONValue] = [:], eventId: String? = nil) {
        self.tUtc = tUtc
        self.type = type
        self.data = data
        self.eventId = eventId
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tUtc = try c.decode(Date.self, forKey: .tUtc)
        type = try c.decode(String.self, forKey: .type)
        data = try c.decodeIfPresent([String: JSONValue].self, forKey: .data) ?? [:]
        eventId = try c.decodeIfPresent(String.self, forKey: .eventId)
    }
}

nonisolated struct EventsResponse: Codable, Sendable, Equatable {
    var events: [DeviceEvent]
}
