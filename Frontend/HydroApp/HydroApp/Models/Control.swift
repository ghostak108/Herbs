import Foundation

// `POST /api/v1/control` (API.md Abschnitt 6). Die App kennt nur ml, keine Schritte.

nonisolated enum CirculationSetMode: String, Codable, Sendable, Equatable, CaseIterable {
    case on, off, auto
}

nonisolated enum ControlCommand: Sendable, Equatable {
    case circulationSet(CirculationSetMode)
    case dosingStart(volumeMl: Double)
    case dosingStop
    case dosingCalibrate(steps: Int)

    /// Setzt die Düngerpumpe in Gang; ein Stopp macht den Befehl gegenstandslos.
    var startsDosingPump: Bool {
        switch self {
        case .dosingStart, .dosingCalibrate: true
        case .circulationSet, .dosingStop: false
        }
    }

    /// Für das Protokoll.
    var logWord: StaticString {
        switch self {
        case .circulationSet(.on): "Befehl: Tauchpumpe an"
        case .circulationSet(.off): "Befehl: Tauchpumpe aus"
        case .circulationSet(.auto): "Befehl: Tauchpumpe nach Plan"
        case .dosingStart: "Befehl: Dosieren"
        case .dosingStop: "Befehl: Dosieren stoppen"
        case .dosingCalibrate: "Befehl: Kalibrierlauf"
        }
    }
}

/// Befehl plus idempotente `request_id` (UUID-String, vom Client erzeugt).
nonisolated struct ControlRequest: Codable, Sendable, Equatable {
    var requestId: String
    var command: ControlCommand
    /// Optional (v1.5): Dauer der Pause in Sekunden, nur bei `circulationSet(.off)`. Ohne Angabe gilt im Gerät 1 h.
    var durationS: Int?

    init(requestId: String = UUID().uuidString, command: ControlCommand, durationS: Int? = nil) {
        self.requestId = requestId
        self.command = command
        self.durationS = durationS
    }

    private enum Keys: String, CodingKey {
        case requestId = "request_id"
        case command, mode
        case volumeMl = "volume_ml"
        case steps
        case durationS = "duration_s"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        requestId = try c.decode(String.self, forKey: .requestId)
        durationS = try c.decodeIfPresent(Int.self, forKey: .durationS)
        switch try c.decode(String.self, forKey: .command) {
        case "circulation_set":
            command = .circulationSet(try c.decode(CirculationSetMode.self, forKey: .mode))
        case "dosing_start":
            command = .dosingStart(volumeMl: try c.decode(Double.self, forKey: .volumeMl))
        case "dosing_stop":
            command = .dosingStop
        case "dosing_calibrate":
            command = .dosingCalibrate(steps: try c.decode(Int.self, forKey: .steps))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .command, in: c, debugDescription: "Unbekannter Befehl \(other)")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(requestId, forKey: .requestId)
        switch command {
        case .circulationSet(let mode):
            try c.encode("circulation_set", forKey: .command)
            try c.encode(mode, forKey: .mode)
            if mode == .off { try c.encodeIfPresent(durationS, forKey: .durationS) }
        case .dosingStart(let ml):
            try c.encode("dosing_start", forKey: .command)
            try c.encode(ml, forKey: .volumeMl)
        case .dosingStop:
            try c.encode("dosing_stop", forKey: .command)
        case .dosingCalibrate(let steps):
            try c.encode("dosing_calibrate", forKey: .command)
            try c.encode(steps, forKey: .steps)
        }
    }
}

nonisolated struct CirculationAck: Codable, Sendable, Equatable {
    var on: Bool
    var mode: CirculationMode
    /// Optional (v1.5): Restdauer der Pause in Sekunden, nur bei `mode: off`.
    var remainingS: Int? = nil

    enum CodingKeys: String, CodingKey {
        case on, mode
        case remainingS = "remaining_s"
    }
}

/// Gemeinsame Antwort aller Befehle; nicht zutreffende Felder sind `nil`.
nonisolated struct ControlResponse: Codable, Sendable, Equatable {
    var requestId: String
    var accepted: Bool
    var jobId: String?
    var volumeMl: Double?
    var estimatedDurationS: Double?
    /// Bei `dosing_stop`: bisher tatsächlich gefördert.
    var dosedMl: Double?
    var circulation: CirculationAck?

    init(requestId: String, accepted: Bool, jobId: String? = nil, volumeMl: Double? = nil,
         estimatedDurationS: Double? = nil, dosedMl: Double? = nil, circulation: CirculationAck? = nil) {
        self.requestId = requestId
        self.accepted = accepted
        self.jobId = jobId
        self.volumeMl = volumeMl
        self.estimatedDurationS = estimatedDurationS
        self.dosedMl = dosedMl
        self.circulation = circulation
    }

    enum CodingKeys: String, CodingKey {
        case requestId = "request_id"
        case accepted
        case jobId = "job_id"
        case volumeMl = "volume_ml"
        case estimatedDurationS = "estimated_duration_s"
        case dosedMl = "dosed_ml"
        case circulation
    }
}
