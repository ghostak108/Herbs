import Foundation

/// Echtes Gerät: REST per `URLSession` (API.md Abschnitte 2 bis 9) und Live-Kanal per WebSocket
/// (`LiveConnection`). Fehler kommen als `DeviceError` an, damit die Oberfläche für Mock und
/// Gerät dieselben Texte nutzt.
nonisolated final class ESP32Client: DeviceClient {
    let endpoint: DeviceEndpoint
    private let tokenProvider: @Sendable () -> String?
    private let session: URLSession
    private let liveSettings: LiveConnection.Timing

    /// `tokenProvider`: liefert das Bearer-Token (nur `info` und `pair` kommen ohne aus).
    init(endpoint: DeviceEndpoint,
         tokenProvider: @escaping @Sendable () -> String? = { nil },
         requestTimeout: TimeInterval = 8,
         liveTiming: LiveConnection.Timing = .standard) {
        self.endpoint = endpoint
        self.tokenProvider = tokenProvider
        self.liveSettings = liveTiming
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeout
        config.waitsForConnectivity = false
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        self.session = URLSession(configuration: config)
    }

    // MARK: DeviceClient

    func info() async throws -> DeviceInfo {
        try await decode(await send("GET", "info", auth: false))
    }

    func pair(pin: String, clientName: String) async throws -> PairResponse {
        let body = try APICoding.encoder().encode(PairRequest(pin: pin, clientName: clientName))
        return try await decode(await send("POST", "pair", body: body, auth: false))
    }

    func unpair() async throws {
        _ = try await send("DELETE", "pair")
    }

    func state() async throws -> DeviceState {
        try await decode(await send("GET", "state"))
    }

    func history(from: Date, to: Date, resolution: Int?, fields: [Metric]?) async throws -> HistoryResponse {
        var query = [URLQueryItem(name: "from", value: Self.timestamp(from)),
                     URLQueryItem(name: "to", value: Self.timestamp(to))]
        if let resolution { query.append(URLQueryItem(name: "res", value: String(resolution))) }
        if let fields, !fields.isEmpty {
            query.append(URLQueryItem(name: "fields", value: fields.map(\.rawValue).joined(separator: ",")))
        }
        // Das Gerät streamt die Antwort von der SD-Karte: großzügiger als die übrigen Anfragen.
        return try await decode(await send("GET", "history", query: query, timeout: 30))
    }

    func events(from: Date, to: Date, limit: Int) async throws -> [DeviceEvent] {
        let query = [URLQueryItem(name: "from", value: Self.timestamp(from)),
                     URLQueryItem(name: "to", value: Self.timestamp(to)),
                     URLQueryItem(name: "limit", value: String(limit))]
        let wrapper: EventsResponse = try await decode(await send("GET", "events", query: query))
        return wrapper.events
    }

    func settings() async throws -> DeviceSettings {
        try await decode(await send("GET", "settings"))
    }

    func updateSettings(_ patch: SettingsPatch) async throws -> DeviceSettings {
        let body = try APICoding.encoder().encode(patch)
        return try await decode(await send("PUT", "settings", body: body))
    }

    func control(_ request: ControlRequest) async throws -> ControlResponse {
        let body = try APICoding.encoder().encode(request)
        return try await decode(await send("POST", "control", body: body))
    }

    func liveUpdates() -> AsyncStream<LiveUpdate> {
        LiveConnection(endpoint: endpoint, tokenProvider: tokenProvider, timing: liveSettings).updates()
    }

    // MARK: HTTP

    private struct EventsResponse: Decodable, Sendable { var events: [DeviceEvent] }

    /// UTC, Sekundenauflösung, Suffix `Z` (API.md Abschnitt 1).
    static func timestamp(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
                      auth: Bool = true, timeout: TimeInterval? = nil) async throws -> Data {
        var request = URLRequest(url: endpoint.httpURL(path: "/api/v1/\(path)", query: query))
        request.httpMethod = method
        if let timeout { request.timeoutInterval = timeout }
        if auth, let token = tokenProvider() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Self.map(error)
        }
        guard let http = response as? HTTPURLResponse else { throw DeviceError.transport("Keine HTTP-Antwort") }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? await APICoding.decodeInBackground(APIErrorBody.self, from: data) {
                throw DeviceError.api(status: http.statusCode, body: body)
            }
            // Kein Fehlerformat (z. B. Fehlerseite eines Proxys): HTTP-Klasse und Status anzeigen.
            throw DeviceError.api(http.statusCode, "http_\(http.statusCode)")
        }
        return data
    }

    private func decode<T: Decodable & Sendable>(_ data: Data) async throws -> T {
        do {
            return try await APICoding.decodeInBackground(T.self, from: data)
        } catch {
            throw DeviceError.decoding(String(describing: error).prefix(160).description)
        }
    }

    /// Netzwerkfehler → `DeviceError`. Abbruch durch die App bleibt `CancellationError`.
    static func map(_ error: Error) -> Error {
        guard let urlError = error as? URLError else { return DeviceError.transport(error.localizedDescription) }
        switch urlError.code {
        case .cancelled: return CancellationError()
        case .timedOut: return DeviceError.timeout
        case .notConnectedToInternet, .cannotConnectToHost, .networkConnectionLost, .cannotFindHost,
             .dnsLookupFailed, .internationalRoamingOff:
            return DeviceError.disconnected
        default: return DeviceError.transport(urlError.localizedDescription)
        }
    }
}

/// Platzhalter, solange kein Gerät gefunden oder gekoppelt ist: jeder Aufruf scheitert mit
/// `DeviceError.disconnected`, damit `AppState` und die Oberfläche „getrennt“ zeigen statt alter Mock-Werte.
nonisolated struct OfflineDeviceClient: DeviceClient {
    func info() async throws -> DeviceInfo { throw DeviceError.disconnected }
    func pair(pin: String, clientName: String) async throws -> PairResponse { throw DeviceError.disconnected }
    func unpair() async throws { throw DeviceError.disconnected }
    func state() async throws -> DeviceState { throw DeviceError.disconnected }
    func history(from: Date, to: Date, resolution: Int?, fields: [Metric]?) async throws -> HistoryResponse { throw DeviceError.disconnected }
    func events(from: Date, to: Date, limit: Int) async throws -> [DeviceEvent] { throw DeviceError.disconnected }
    func settings() async throws -> DeviceSettings { throw DeviceError.disconnected }
    func updateSettings(_ patch: SettingsPatch) async throws -> DeviceSettings { throw DeviceError.disconnected }
    func control(_ request: ControlRequest) async throws -> ControlResponse { throw DeviceError.disconnected }
    func liveUpdates() -> AsyncStream<LiveUpdate> { AsyncStream { $0.finish() } }
}
