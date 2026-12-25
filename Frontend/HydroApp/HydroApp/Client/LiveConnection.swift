import Foundation
import Synchronization

/// Wartezeiten vor dem nächsten Verbindungsversuch: 1 s, 2 s, 4 s, 8 s, 16 s, dann höchstens 30 s
/// (API.md Abschnitt 7), je ±20 % gestreut, damit nicht alle Geräte und Telefone im selben Takt neu verbinden
/// (Jitter). Nach einer erfolgreichen Verbindung (`hello` empfangen) beginnt es von vorn.
nonisolated struct ReconnectPolicy: Sendable, Equatable {
    static let delays: [Double] = [1, 2, 4, 8, 16, 30]
    /// Anteil, um den die Wartezeit nach oben oder unten abweichen darf.
    static let jitter = 0.2
    private(set) var attempt = 0

    /// `random` liefert eine Zahl in 0…1 (Tests spritzen feste Werte ein; Standard: Zufall).
    mutating func nextDelay(random: () -> Double = { Double.random(in: 0...1) }) -> Double {
        let base = Self.delays[min(attempt, Self.delays.count - 1)]
        attempt += 1
        let factor = 1 + Self.jitter * (2 * min(max(random(), 0), 1) - 1)
        return base * factor
    }

    mutating func reset() { attempt = 0 }
}

/// Zeitpunkt der letzten Nachricht (von mehreren Tasks gelesen und geschrieben).
private nonisolated final class LiveStamp: Sendable {
    private let state = Mutex((last: Date(), hello: false))

    func touch() { state.withLock { $0.last = Date() } }
    func markHello() { state.withLock { $0.hello = true } }
    var lastReceived: Date { state.withLock { $0.last } }
    var sawHello: Bool { state.withLock { $0.hello } }
}

nonisolated enum LiveError: Error { case silent, incompatible }

/// WebSocket-Live-Kanal mit Wiederverbindung (API.md Abschnitt 7).
///
/// - Kommt `timeout` lang keine Nachricht (Gerät sendet alle 2 s einen `state`), gilt die Verbindung als tot.
/// - Alle `pingInterval` sendet die App ein `ping`, damit WLAN-Verbindungen nicht einschlafen.
/// - Nach einem Abbruch wartet `ReconnectPolicy`; die App fällt währenddessen auf REST zurück (`AppState`).
nonisolated struct LiveConnection: Sendable {
    struct Timing: Sendable {
        var pingInterval: Double
        var timeout: Double
        /// Skaliert die Wartezeiten der `ReconnectPolicy` (Tests: kleiner 1).
        var delayScale: Double = 1
        /// Zufallsquelle (0…1) für den Jitter; Tests setzen einen festen Wert.
        var random: @Sendable () -> Double = { Double.random(in: 0...1) }
        static let standard = Timing(pingInterval: 5, timeout: 10)
    }

    let endpoint: DeviceEndpoint
    let tokenProvider: @Sendable () -> String?
    var timing: Timing = .standard

    /// Endet erst, wenn der Konsument abbricht.
    func updates() -> AsyncStream<LiveUpdate> {
        AsyncStream { continuation in
            let task = Task { await run(continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ continuation: AsyncStream<LiveUpdate>.Continuation) async {
        var policy = ReconnectPolicy()
        while !Task.isCancelled {
            let hadHello = await connectOnce(continuation)
            if Task.isCancelled { break }
            if hadHello {
                policy.reset()
                continuation.yield(.disconnected)
            }
            try? await Task.sleep(for: .seconds(policy.nextDelay(random: timing.random) * timing.delayScale))
        }
        continuation.finish()
    }

    /// Eine Verbindung bis zu ihrem Ende. Rückgabe: `hello` wurde empfangen (Verbindung stand wirklich).
    private func connectOnce(_ continuation: AsyncStream<LiveUpdate>.Continuation) async -> Bool {
        var request = URLRequest(url: endpoint.webSocketURL)
        if let token = tokenProvider() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let socket = session.webSocketTask(with: request)
        socket.resume()
        let stamp = LiveStamp()
        let timing = timing

        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await Self.receiveLoop(socket, stamp, continuation) }
                group.addTask { try await Self.pingLoop(socket, timing.pingInterval) }
                group.addTask { try await Self.watchdog(stamp, timing.timeout) }
                // Die erste Aufgabe, die endet oder scheitert, beendet die Verbindung.
                _ = try await group.next()
                group.cancelAll()
            }
        } catch LiveError.silent {
            AppLog.note(.connection, "Live-Kanal stumm, wird neu verbunden")
        } catch LiveError.incompatible {
            AppLog.note(.connection, "Live-Kanal: andere API-Version")
        } catch {}   // getrennt oder abgelehnt: Den Wechsel der Verbindung meldet `AppState`
        socket.cancel(with: .goingAway, reason: nil)
        return stamp.sawHello
    }

    private static func receiveLoop(_ socket: URLSessionWebSocketTask, _ stamp: LiveStamp,
                                    _ continuation: AsyncStream<LiveUpdate>.Continuation) async throws {
        while true {
            // `receive()` reagiert nicht auf Task-Abbruch: Socket schließen, damit der Aufruf zurückkehrt.
            let message = try await withTaskCancellationHandler {
                try await socket.receive()
            } onCancel: {
                socket.cancel(with: .goingAway, reason: nil)
            }
            stamp.touch()
            let data: Data
            switch message {
            case .string(let text): data = Data(text.utf8)
            case .data(let raw): data = raw
            @unknown default: continue
            }
            // Nicht lesbare Nachrichten ignorieren, nie abstürzen (API.md Abschnitt 1).
            // Ein unlesbarer Zustand wird aber gemeldet, sonst blieben alte Werte unbemerkt als „live“ stehen.
            let decoded: WSMessage
            do {
                decoded = try APICoding.decoder().decode(WSMessage.self, from: data)
            } catch {
                if (try? APICoding.decoder().decode(WSHead.self, from: data))?.type == "state" {
                    continuation.yield(.unreadableState(.decoding(String(String(describing: error).prefix(160)))))
                }
                continue
            }
            switch decoded.payload {
            case .hello(let hello):
                guard hello.apiVersion == DeviceInfo.supportedApiVersion else { throw LiveError.incompatible }
                stamp.markHello()
                continuation.yield(.connected(hello))
            case .state(let state): continuation.yield(.state(state))
            case .event(let event): continuation.yield(.event(event))
            case .ping, .pong, .unknown: break
            }
        }
    }

    private static func pingLoop(_ socket: URLSessionWebSocketTask, _ interval: Double) async throws {
        var seq = 0
        while true {
            try await Task.sleep(for: .seconds(interval))
            seq += 1
            let data = try APICoding.encoder().encode(WSMessage(seq: seq, payload: .ping))
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
        }
    }

    private static func watchdog(_ stamp: LiveStamp, _ timeout: Double) async throws {
        while true {
            try await Task.sleep(for: .milliseconds(250))
            if Date().timeIntervalSince(stamp.lastReceived) > timeout { throw LiveError.silent }
        }
    }
}
