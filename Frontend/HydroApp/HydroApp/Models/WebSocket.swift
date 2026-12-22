import Foundation

// WebSocket-Nachrichten (API.md Abschnitt 7): Hülle `{ "type", "seq", "data" }`.

nonisolated struct WSHello: Codable, Sendable, Equatable {
    var apiVersion: Int
    var stateIntervalS: Double

    enum CodingKeys: String, CodingKey {
        case apiVersion = "api_version"
        case stateIntervalS = "state_interval_s"
    }
}

nonisolated enum WSPayload: Sendable, Equatable {
    case hello(WSHello)
    case state(DeviceState)
    case event(DeviceEvent)
    case ping
    case pong
    /// Unbekannter `type`: ignorieren, nicht abstürzen.
    case unknown(type: String)
}

/// Nur der Typ einer Nachricht: sagt auch bei einem unlesbaren Inhalt noch, was es hätte sein sollen.
nonisolated struct WSHead: Decodable, Sendable {
    var type: String
}

nonisolated struct WSMessage: Codable, Sendable, Equatable {
    /// Zählt je Verbindung hoch (Lückenerkennung).
    var seq: Int
    var payload: WSPayload

    private enum Keys: String, CodingKey { case type, seq, data }

    init(seq: Int, payload: WSPayload) {
        self.seq = seq
        self.payload = payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        seq = try c.decode(Int.self, forKey: .seq)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hello": payload = .hello(try c.decode(WSHello.self, forKey: .data))
        case "state": payload = .state(try c.decode(DeviceState.self, forKey: .data))
        case "event": payload = .event(try c.decode(DeviceEvent.self, forKey: .data))
        case "ping": payload = .ping
        case "pong": payload = .pong
        default: payload = .unknown(type: type)
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(seq, forKey: .seq)
        switch payload {
        case .hello(let v): try c.encode("hello", forKey: .type); try c.encode(v, forKey: .data)
        case .state(let v): try c.encode("state", forKey: .type); try c.encode(v, forKey: .data)
        case .event(let v): try c.encode("event", forKey: .type); try c.encode(v, forKey: .data)
        case .ping: try c.encode("ping", forKey: .type); try c.encode([String: JSONValue](), forKey: .data)
        case .pong: try c.encode("pong", forKey: .type); try c.encode([String: JSONValue](), forKey: .data)
        case .unknown(let type): try c.encode(type, forKey: .type)
        }
    }
}
