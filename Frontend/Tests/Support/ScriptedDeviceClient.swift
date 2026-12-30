import Foundation

/// Einstellbare Client-Attrappe für Tests (nicht Teil der App). Sie sitzt vor einem Gerät (`base`, meist der Mock) und
/// verfälscht einzelne Antworten: verzögern, zurückhalten, scheitern, abbrechen oder „ausgeführt, Antwort verloren“.
/// Der Live-Kanal wird von Hand gespeist (`sendLive`).
@MainActor
final class ScriptedDeviceClient: DeviceClient {
    enum Call: Hashable { case info, pair, unpair, state, history, events, settings, updateSettings, control }

    enum Step {
        /// Normal ausführen und antworten.
        case answer
        /// Erst warten, dann ausführen. Bricht der Aufrufer ab, wird nichts ausgeführt (wie `URLSession`).
        case delay(Duration)
        /// Zurückhalten, bis `release` sagt, wie es weitergeht. Ignoriert Abbrüche: so kommt die Antwort sicher zu spät.
        case hold
        /// Nicht ausführen, Fehler melden.
        case fail(DeviceError)
        /// Nicht ausführen, als Abbruch melden (wie `ESP32Client.map` bei `URLError.cancelled`).
        case cancelled
        /// Der gefährlichste Fall: Das Gerät führt den Befehl aus, aber die Antwort geht verloren (`.timeout`).
        case lostAnswer
        /// Wie `lostAnswer`, aber die Verbindung reißt ab, statt dass die Zeit abläuft (`.disconnected`).
        case brokenAnswer
    }

    let base: any DeviceClient
    /// Einmalige Schritte je Aufruf, der Reihe nach. Ist die Liste leer, gilt `always`, sonst `.answer`.
    var script: [Call: [Step]] = [:]
    var always: [Call: Step] = [:]
    /// Alle Aufrufe in der Reihenfolge, in der sie ankamen.
    private(set) var calls: [Call] = []
    /// Nur die Steuerbefehle, die das Gerät wirklich erreicht haben.
    private(set) var executed: [ControlRequest] = []
    private(set) var liveStreams = 0

    /// Antworten des Grundgeräts umschreiben, damit zwei Geräte unterscheidbar sind.
    var editInfo: (inout DeviceInfo) -> Void = { _ in }
    var editState: (inout DeviceState) -> Void = { _ in }
    var editSettings: (inout DeviceSettings) -> Void = { _ in }
    /// Zusätzliche Ereignisse in `GET /events`, z. B. was während einer Unterbrechung geschah.
    var extraEvents: [DeviceEvent] = []
    /// Eigener Ereignisspeicher statt dem des Grundgeräts, abgefragt wie im Vertrag: Zeitraum, neueste zuerst, `limit`.
    var eventLog: [DeviceEvent]?
    /// `limit` je Abfrage, in Reihenfolge.
    private(set) var eventLimits: [Int] = []

    /// Verlaufsabfragen in Reihenfolge und wie viele höchstens gleichzeitig offen waren.
    private(set) var historyRequests: [(from: Date, to: Date, fields: [Metric])] = []
    private(set) var maxOpenHistory = 0
    private var openHistory = 0

    private var held: [Call: [CheckedContinuation<Step, Never>]] = [:]
    private var live: [AsyncStream<LiveUpdate>.Continuation] = []

    init(base: any DeviceClient) { self.base = base }

    func count(_ call: Call) -> Int { calls.filter { $0 == call }.count }
    func isHolding(_ call: Call) -> Bool { !(held[call] ?? []).isEmpty }

    /// Lässt alle zurückgehaltenen Aufrufe dieser Art weiterlaufen.
    func release(_ call: Call, _ step: Step = .answer) {
        let waiting = held.removeValue(forKey: call) ?? []
        waiting.forEach { $0.resume(returning: step) }
    }

    func sendLive(_ update: LiveUpdate) { live.forEach { $0.yield(update) } }

    private func run<T>(_ call: Call, _ body: @MainActor () async throws -> T) async throws -> T {
        calls.append(call)
        var step = always[call] ?? .answer
        if var steps = script[call], !steps.isEmpty { step = steps.removeFirst(); script[call] = steps }
        if case .hold = step { step = await withCheckedContinuation { held[call, default: []].append($0) } }
        switch step {
        case .answer, .hold: return try await body()
        case .delay(let time): try await Task.sleep(for: time); return try await body()
        case .fail(let error): throw error
        case .cancelled: throw CancellationError()
        case .lostAnswer: _ = try await body(); throw DeviceError.timeout
        case .brokenAnswer: _ = try await body(); throw DeviceError.disconnected
        }
    }

    // MARK: DeviceClient
    // `@MainActor` ausdrücklich: Mit den Einstellungen der App gelten Methoden eines `nonisolated` Protokolls sonst als `nonisolated`.

    @MainActor func info() async throws -> DeviceInfo {
        try await run(.info) { var info = try await base.info(); editInfo(&info); return info }
    }
    @MainActor func pair(pin: String, clientName: String) async throws -> PairResponse {
        try await run(.pair) { try await base.pair(pin: pin, clientName: clientName) }
    }
    @MainActor func unpair() async throws { try await run(.unpair) { try await base.unpair() } }
    @MainActor func state() async throws -> DeviceState {
        try await run(.state) { var state = try await base.state(); editState(&state); return state }
    }
    @MainActor func history(from: Date, to: Date, resolution: Int?, fields: [Metric]?) async throws -> HistoryResponse {
        historyRequests.append((from, to, fields ?? []))
        openHistory += 1
        maxOpenHistory = max(maxOpenHistory, openHistory)
        defer { openHistory -= 1 }
        return try await run(.history) { try await base.history(from: from, to: to, resolution: resolution, fields: fields) }
    }
    @MainActor func events(from: Date, to: Date, limit: Int) async throws -> [DeviceEvent] {
        eventLimits.append(limit)
        return try await run(.events) {
            guard let eventLog else { return extraEvents + (try await base.events(from: from, to: to, limit: limit)) }
            return Array(eventLog.filter { $0.tUtc >= from && $0.tUtc <= to }.sorted { $0.tUtc > $1.tUtc }.prefix(min(limit, 500)))
        }
    }
    @MainActor func settings() async throws -> DeviceSettings {
        try await run(.settings) { var settings = try await base.settings(); editSettings(&settings); return settings }
    }
    @MainActor func updateSettings(_ patch: SettingsPatch) async throws -> DeviceSettings {
        try await run(.updateSettings) { var saved = try await base.updateSettings(patch); editSettings(&saved); return saved }
    }
    @MainActor func control(_ request: ControlRequest) async throws -> ControlResponse {
        try await run(.control) { executed.append(request); return try await base.control(request) }
    }

    /// Wird nur vom `AppState` aufgerufen und der läuft auf dem MainActor; ein anderer Aufrufer bricht hier hart ab.
    nonisolated func liveUpdates() -> AsyncStream<LiveUpdate> {
        MainActor.assumeIsolated {
            let (stream, continuation) = AsyncStream<LiveUpdate>.makeStream()
            liveStreams += 1
            live.append(continuation)
            return stream
        }
    }
}
