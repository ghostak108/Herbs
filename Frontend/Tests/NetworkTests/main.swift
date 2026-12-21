import CryptoKit
import Foundation
import Network

// Test von ESP32Client und LiveConnection gegen einen Fake-ESP32 (HTTP + WebSocket auf Loopback).
// Aufruf: run-network-tests.sh

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { failures += 1; print("  FEHLER: \(message)") }
}

func waitUntil(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
}

let fixtureDir = URL(fileURLWithPath: CommandLine.arguments[1])
nonisolated func fixture(_ name: String) -> Data { (try? Data(contentsOf: fixtureDir.appendingPathComponent(name))) ?? Data() }

// MARK: - Fake-Gerät

nonisolated final class FakeDevice: @unchecked Sendable {
    struct Seen { var method: String; var target: String; var headers: [String: String]; var body: Data }
    enum WSMode { case normal, silent, reject }

    private let lock = NSLock()
    private var _seen: [Seen] = []
    private var _routes: [String: (Int, Data)] = [:]
    private var _silent: Set<String> = []
    private var _sockets: [NWConnection] = []
    private var _clientTexts: [String] = []
    private var _mode: WSMode = .normal
    private var _handshakes = 0
    private var listener: NWListener!
    private(set) var port: UInt16 = 0
    private let queue = DispatchQueue(label: "fake-device")

    var seen: [Seen] { lock.lock(); defer { lock.unlock() }; return _seen }
    var clientTexts: [String] { lock.lock(); defer { lock.unlock() }; return _clientTexts }
    var handshakes: Int { lock.lock(); defer { lock.unlock() }; return _handshakes }
    var mode: WSMode {
        get { lock.lock(); defer { lock.unlock() }; return _mode }
        set { lock.lock(); _mode = newValue; lock.unlock() }
    }
    func route(_ key: String, _ status: Int, _ body: Data) { lock.lock(); _routes[key] = (status, body); lock.unlock() }
    func neverAnswer(_ key: String) { lock.lock(); _silent.insert(key); lock.unlock() }
    func dropSockets() {
        lock.lock(); let all = _sockets; _sockets = []; lock.unlock()
        all.forEach { $0.cancel() }
    }

    init() {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        listener = try! NWListener(using: params, on: .any)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
        listener.newConnectionHandler = { [unowned self] c in
            c.start(queue: queue)
            readRequest(c, Data())
        }
        listener.start(queue: queue)
        ready.wait()
        port = listener.port!.rawValue
    }

    func stop() { dropSockets(); listener.cancel() }

    private func readRequest(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [unowned self] data, _, complete, error in
            var buf = buffer
            if let data { buf.append(data) }
            if let split = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[buf.startIndex..<split.lowerBound], as: UTF8.self)
                let lines = head.components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    }
                }
                let need = Int(headers["content-length"] ?? "0") ?? 0
                let bodyStart = split.upperBound
                if buf.distance(from: bodyStart, to: buf.endIndex) >= need {
                    let parts = lines[0].split(separator: " ")
                    let body = Data(buf[bodyStart..<buf.index(bodyStart, offsetBy: need)])
                    handle(c, method: String(parts[0]), target: String(parts[1]), headers: headers, body: body)
                    return
                }
            }
            if error != nil || complete { c.cancel(); return }
            readRequest(c, buf)
        }
    }

    private func handle(_ c: NWConnection, method: String, target: String, headers: [String: String], body: Data) {
        lock.lock()
        _seen.append(Seen(method: method, target: target, headers: headers, body: body))
        let key = "\(method) \(target.split(separator: "?").first.map(String.init) ?? target)"
        let silent = _silent.contains(key)
        let route = _routes[key]
        lock.unlock()

        if headers["upgrade"]?.lowercased() == "websocket" { handleWebSocket(c, headers); return }
        if silent { return } // Antwort bleibt aus: der Client läuft in den Timeout
        let (status, payload) = route ?? (404, Data("{\"error\":{\"code\":\"not_found\"}}".utf8))
        respond(c, status, payload)
    }

    private func respond(_ c: NWConnection, _ status: Int, _ body: Data) {
        var data = Data("HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        c.send(content: data, completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: WebSocket

    private func handleWebSocket(_ c: NWConnection, _ headers: [String: String]) {
        if mode == .reject || headers["sec-websocket-key"] == nil {
            respond(c, 401, Data("{\"error\":{\"code\":\"unauthorized\"}}".utf8))
            return
        }
        let accept = Data(Insecure.SHA1.hash(data: Data((headers["sec-websocket-key"]! + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        let reply = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
        c.send(content: Data(reply.utf8), completion: .contentProcessed { _ in })
        lock.lock(); _sockets.append(c); _handshakes += 1; lock.unlock()

        sendFrame(c, fixture("ws/hello.json"))
        if mode == .normal {
            sendFrame(c, fixture("ws/state.json"))
            sendFrame(c, fixture("ws/event_alarm_raised.json"))
            Task.detached { [unowned self] in
                while c.state != .cancelled, mode == .normal {
                    try? await Task.sleep(for: .milliseconds(400))
                    sendFrame(c, fixture("ws/state.json"))
                }
            }
        }
        readFrames(c, Data())
    }

    private func sendFrame(_ c: NWConnection, _ payload: Data) {
        var frame = Data([0x81])
        if payload.count < 126 { frame.append(UInt8(payload.count)) }
        else { frame.append(126); frame.append(UInt8(payload.count >> 8)); frame.append(UInt8(payload.count & 0xff)) }
        frame.append(payload)
        c.send(content: frame, completion: .contentProcessed { _ in })
    }

    /// Liest maskierte Client-Frames (nur Längen < 126 und 126) und merkt sich die Texte.
    private func readFrames(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [unowned self] data, _, complete, error in
            var buf = buffer
            if let data { buf.append(data) }
            while buf.count >= 2 {
                let bytes = [UInt8](buf)
                let opcode = bytes[0] & 0x0f
                var len = Int(bytes[1] & 0x7f)
                var offset = 2
                if len == 126 { guard bytes.count >= 4 else { break }; len = Int(bytes[2]) << 8 | Int(bytes[3]); offset = 4 }
                let masked = bytes[1] & 0x80 != 0
                let total = offset + (masked ? 4 : 0) + len
                guard bytes.count >= total else { break }
                var payload = Array(bytes[(offset + (masked ? 4 : 0))..<total])
                if masked { for i in payload.indices { payload[i] ^= bytes[offset + i % 4] } }
                if opcode == 1 {
                    lock.lock(); _clientTexts.append(String(decoding: payload, as: UTF8.self)); lock.unlock()
                } else if opcode == 8 { c.cancel(); return }
                buf = Data(bytes[total...])
            }
            if error != nil || complete { c.cancel(); return }
            readFrames(c, buf)
        }
    }
}

nonisolated final class UpdateLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [LiveUpdate] = []
    func add(_ u: LiveUpdate) { lock.lock(); items.append(u); lock.unlock() }
    var all: [LiveUpdate] { lock.lock(); defer { lock.unlock() }; return items }
    func count(_ match: (LiveUpdate) -> Bool) -> Int { all.filter(match).count }
}
func isConnected(_ u: LiveUpdate) -> Bool { if case .connected = u { true } else { false } }
func isDisconnected(_ u: LiveUpdate) -> Bool { if case .disconnected = u { true } else { false } }
func isState(_ u: LiveUpdate) -> Bool { if case .state = u { true } else { false } }
func isEvent(_ u: LiveUpdate) -> Bool { if case .event = u { true } else { false } }

func checkWait(_ seconds: Double, _ message: String, _ condition: () -> Bool) async {
    let ok = await waitUntil(seconds, condition)
    check(ok, message)
}

// MARK: - Tests

func testPure() {
    print("Reine Logik")
    check(DeviceEndpoint.parse("192.168.1.42") == DeviceEndpoint(host: "192.168.1.42", port: 80), "IPv4")
    check(DeviceEndpoint.parse("  Hydro.local ") == DeviceEndpoint(host: "hydro.local"), "Name, getrimmt, klein")
    check(DeviceEndpoint.parse("http://192.168.1.42:8080/api") == DeviceEndpoint(host: "192.168.1.42", port: 8080), "Schema, Port, Pfad")
    check(DeviceEndpoint.parse("") == nil && DeviceEndpoint.parse("   ") == nil, "leer")
    check(DeviceEndpoint.parse("a b") == nil, "Leerzeichen")
    check(DeviceEndpoint.parse("host:abc") == nil && DeviceEndpoint.parse("host:0") == nil && DeviceEndpoint.parse("host:70000") == nil, "ungültiger Port")
    check(DeviceEndpoint.parse("fe80::1") == nil, "IPv6 nicht unterstützt")
    check(DeviceEndpoint.parse("192.168.1.42").map { $0.display } == "192.168.1.42", "display ohne Port")
    check(DeviceEndpoint(host: "x", port: 81).display == "x:81", "display mit Port")
    check(DeviceEndpoint.parse("192.168.1.42")!.webSocketURL.absoluteString == "ws://192.168.1.42/ws", "WebSocket-URL")

    var policy = ReconnectPolicy()
    check((0..<8).map { _ in policy.nextDelay(random: { 0.5 }) } == [1, 2, 4, 8, 16, 30, 30, 30], "Backoff 1, 2, 4 … 30")
    policy.reset()
    check(policy.nextDelay(random: { 0.5 }) == 1, "Backoff nach reset")

    // Jitter: ±20 % um den Basiswert, Zufallsquelle eingespritzt (0 = unten, 0,5 = Mitte, 1 = oben)
    var low = ReconnectPolicy(), mid = ReconnectPolicy(), high = ReconnectPolicy()
    let lows = (0..<6).map { _ in low.nextDelay(random: { 0 }) }
    let mids = (0..<6).map { _ in mid.nextDelay(random: { 0.5 }) }
    let highs = (0..<6).map { _ in high.nextDelay(random: { 1 }) }
    for (i, base) in ReconnectPolicy.delays.enumerated() {
        check(abs(lows[i] - base * 0.8) < 1e-9, "Jitter unten: \(base) s → \(lows[i])")
        check(abs(mids[i] - base) < 1e-9, "Jitter Mitte: \(base) s unverändert")
        check(abs(highs[i] - base * 1.2) < 1e-9, "Jitter oben: \(base) s → \(highs[i])")
    }
    var wild = ReconnectPolicy()
    check(wild.nextDelay(random: { -5 }) == 0.8 && wild.nextDelay(random: { 9 }) == 2.4, "Zufallswerte außerhalb 0…1 werden begrenzt")
    var real = ReconnectPolicy()
    let ranges = (0..<40).map { _ in real.nextDelay() }
    check(ranges.allSatisfy { $0 >= 0.8 && $0 <= 36 }, "echte Zufallsquelle bleibt in 0,8…36 s")
    check(Set(ranges.suffix(30)).count > 1, "echte Zufallsquelle streut (nicht immer 30 s)")
    var afterReset = ReconnectPolicy()
    for _ in 0..<5 { _ = afterReset.nextDelay(random: { 0.5 }) }
    afterReset.reset()
    check(afterReset.attempt == 0 && afterReset.nextDelay(random: { 0.5 }) == 1, "Wartezeit zurückgesetzt: wieder 1 s")

    check(ESP32Client.timestamp(Date(timeIntervalSince1970: 1_797_243_330)).hasSuffix("Z"), "Zeitstempel mit Z")
    check(ESP32Client.timestamp(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z", "Zeitstempel ohne Bruchteile")
    check(ESP32Client.map(URLError(.timedOut)) as? DeviceError == .timeout, "URLError timedOut")
    check(ESP32Client.map(URLError(.cannotConnectToHost)) as? DeviceError == .disconnected, "URLError cannotConnect")
    check(ESP32Client.map(URLError(.cancelled)) is CancellationError, "URLError cancelled")
}

func testRest(_ device: FakeDevice) async {
    print("REST")
    let endpoint = DeviceEndpoint(host: "127.0.0.1", port: Int(device.port))
    let client = ESP32Client(endpoint: endpoint, tokenProvider: { "tok123" }, requestTimeout: 1.5)
    let anon = ESP32Client(endpoint: endpoint, requestTimeout: 1.5)

    device.route("GET /api/v1/info", 200, fixture("rest/info.json"))
    device.route("GET /api/v1/state", 200, fixture("rest/state.json"))
    device.route("GET /api/v1/history", 200, fixture("rest/history.json"))
    device.route("GET /api/v1/events", 200, fixture("rest/events.json"))
    device.route("GET /api/v1/settings", 200, fixture("rest/settings.json"))
    device.route("PUT /api/v1/settings", 409, fixture("errors/rev_conflict.json"))
    device.route("POST /api/v1/control", 202, fixture("rest/control_dosing_start_response.json"))
    device.route("POST /api/v1/pair", 200, fixture("rest/pair_response.json"))
    device.route("DELETE /api/v1/pair", 204, Data())

    // info: ohne Token
    if let info = try? await client.info() {
        check(info.apiVersion == 1 && !info.deviceId.isEmpty, "info dekodiert")
    } else { check(false, "info") }
    check(device.seen.last?.headers["authorization"] == nil, "info sendet kein Token")

    // state: mit Token
    do { _ = try await client.state() } catch { check(false, "state: \(error)") }
    check(device.seen.last?.headers["authorization"] == "Bearer tok123", "state sendet Bearer-Token")

    // 401 mit Fehlerformat
    device.route("GET /api/v1/state", 401, Data("{\"error\":{\"code\":\"unauthorized\",\"message\":\"x\"}}".utf8))
    do { _ = try await client.state(); check(false, "401 erwartet") } catch let e as DeviceError {
        check(e.code == "unauthorized" && e.status == 401, "401 → unauthorized")
    } catch { check(false, "401: falscher Fehlertyp \(error)") }

    // Fehler ohne Fehlerformat (Proxy-Seite)
    device.route("GET /api/v1/state", 502, Data("<html>Bad Gateway</html>".utf8))
    do { _ = try await client.state(); check(false, "502 erwartet") } catch let e as DeviceError {
        check(e.code == "http_502" && e.status == 502, "502 ohne Fehlerformat → http_502")
    } catch { check(false, "502: falscher Fehlertyp") }

    // 200 mit kaputtem JSON
    device.route("GET /api/v1/state", 200, Data("{ nicht json".utf8))
    do { _ = try await client.state(); check(false, "Decoding-Fehler erwartet") } catch let e as DeviceError {
        if case .decoding = e { check(true, "") } else { check(false, "Decoding-Fehler: \(e)") }
    } catch { check(false, "Decoding: falscher Fehlertyp") }

    // history: Query
    if let history = try? await client.history(from: Date(timeIntervalSince1970: 1_797_200_000), to: Date(timeIntervalSince1970: 1_797_203_600),
                                               resolution: 300, fields: [.waterTempC, .ecMsCm]) {
        check(!history.points.isEmpty, "history dekodiert")
    } else { check(false, "history") }
    let target = device.seen.last(where: { $0.target.hasPrefix("/api/v1/history") })?.target ?? ""
    check(target.contains("from=2026-12-") && target.contains("res=300") && target.contains("fields=water_temp_C,ec_mS_cm"), "history-Query: \(target)")
    check(target.contains("to=2026-12-"), "history-Query enthält to")

    // events: Hülle { "events": [...] }
    if let events = try? await client.events(from: Date(timeIntervalSince1970: 0), to: Date(), limit: 50) {
        check(!events.isEmpty, "events dekodiert")
    } else { check(false, "events") }
    check(device.seen.last?.target.contains("limit=50") == true, "events-Query limit")

    // settings + rev_conflict
    guard let settings = try? await client.settings() else { check(false, "settings"); return }
    var patch = SettingsPatch(settingsRev: settings.settingsRev)
    patch.set(["device_name"], to: .string("Neu"))
    do { _ = try await client.updateSettings(patch); check(false, "rev_conflict erwartet") } catch let e as DeviceError {
        check(e.code == "rev_conflict" && e.conflictSettings?.settingsRev == 8, "rev_conflict mit settings")
    } catch { check(false, "PUT: falscher Fehlertyp") }
    let put = device.seen.last(where: { $0.method == "PUT" })
    let sentBody = (try? JSONSerialization.jsonObject(with: put?.body ?? Data())) as? [String: Any]
    check(sentBody?["settings_rev"] as? Int == settings.settingsRev && sentBody?["device_name"] as? String == "Neu", "PUT sendet Merge-Patch")
    check(put?.headers["content-type"] == "application/json", "PUT Content-Type")

    // control: 202, request_id im Body
    let request = ControlRequest(requestId: "req-1", command: .dosingStart(volumeMl: 2.5))
    if let response = try? await client.control(request) {
        check(response.accepted && response.jobId != nil, "control 202 dekodiert")
    } else { check(false, "control") }
    let controlBody = (try? JSONSerialization.jsonObject(with: device.seen.last(where: { $0.method == "POST" })?.body ?? Data())) as? [String: Any]
    check(controlBody?["request_id"] as? String == "req-1" && controlBody?["command"] as? String == "dosing_start"
          && controlBody?["volume_ml"] as? Double == 2.5, "control sendet request_id, Befehl, Menge")

    // pair (ohne Token), unpair (204 ohne Body)
    if let paired = try? await anon.pair(pin: "483920", clientName: "Test") {
        check(!paired.token.isEmpty, "pair liefert Token")
    } else { check(false, "pair") }
    let pairSeen = device.seen.last(where: { $0.target == "/api/v1/pair" && $0.method == "POST" })
    check(pairSeen?.headers["authorization"] == nil, "pair ohne Token")
    check(String(decoding: pairSeen?.body ?? Data(), as: UTF8.self).contains("\"pin\":\"483920\""), "pair sendet PIN")
    do { try await client.unpair(); check(true, "") } catch { check(false, "unpair: \(error)") }

    // Verbindung verweigert: Port ohne Dienst
    let dead = ESP32Client(endpoint: DeviceEndpoint(host: "127.0.0.1", port: 9), requestTimeout: 1.5)
    do { _ = try await dead.state(); check(false, "disconnected erwartet") } catch let e as DeviceError {
        check(e == .disconnected, "Port ohne Dienst → disconnected (war \(e))")
    } catch { check(false, "dead: falscher Fehlertyp") }

    // Timeout
    device.neverAnswer("GET /api/v1/settings")
    let slow = ESP32Client(endpoint: endpoint, tokenProvider: { "t" }, requestTimeout: 1)
    do { _ = try await slow.settings(); check(false, "timeout erwartet") } catch let e as DeviceError {
        check(e == .timeout, "keine Antwort → timeout (war \(e))")
    } catch { check(false, "slow: falscher Fehlertyp") }

    // Abbruch der aufrufenden Task wird nicht als Gerätefehler gemeldet
    let task = Task { try await slow.settings() }
    try? await Task.sleep(for: .milliseconds(200))
    task.cancel()
    do { _ = try await task.value; check(false, "Abbruch erwartet") } catch {
        check(error is CancellationError, "Abbruch → CancellationError (war \(error))")
    }
}

func testLive(_ device: FakeDevice) async {
    print("Live-Kanal")
    let endpoint = DeviceEndpoint(host: "127.0.0.1", port: Int(device.port))
    let client = ESP32Client(endpoint: endpoint, tokenProvider: { "tok123" }, liveTiming: .init(pingInterval: 1, timeout: 2, delayScale: 0.2))
    let log = UpdateLog()
    let consumer = Task { for await update in client.liveUpdates() { log.add(update) } }

    // 1. verbinden: hello, state, event
    await checkWait(3, "connected + state + event nach dem Verbinden") { log.count(isConnected) >= 1 && log.count(isState) >= 1 && log.count(isEvent) >= 1 }
    check(device.seen.first(where: { $0.headers["upgrade"] != nil })?.headers["authorization"] == "Bearer tok123", "Upgrade-Request mit Bearer-Token")

    // 2. Ping der App
    await checkWait(3, "App sendet ping") { device.clientTexts.contains { $0.contains("\"type\":\"ping\"") } }

    // 3. Abbruch durch das Gerät: disconnected, dann neu verbunden
    let before = log.count(isConnected)
    device.dropSockets()
    await checkWait(3, "Verbindungsabbruch → disconnected") { log.count(isDisconnected) >= 1 }
    await checkWait(5, "Wiederverbindung → connected") { log.count(isConnected) > before }

    // 4. Gerät verstummt (hello, aber keine states): Watchdog trennt nach `timeout`
    device.mode = .silent
    let disconnectsBefore = log.count(isDisconnected)
    device.dropSockets()
    await checkWait(3, "Abbruch (verstummt) → disconnected") { log.count(isDisconnected) > disconnectsBefore }
    let silentConnects = log.count(isConnected)
    await checkWait(5, "verstummtes Gerät: hello kommt trotzdem") { log.count(isConnected) > silentConnects }
    let disconnectsAfterHello = log.count(isDisconnected)
    await checkWait(5, "Watchdog: 2 s ohne Nachricht → disconnected") { log.count(isDisconnected) > disconnectsAfterHello }

    // 5. Gerät lehnt ab (401): keine neue Verbindung, später wieder möglich
    device.mode = .reject
    device.dropSockets()
    let rejectConnects = log.count(isConnected)
    try? await Task.sleep(for: .seconds(2.5))
    check(log.count(isConnected) == rejectConnects, "401 beim Upgrade → keine Verbindung")
    device.mode = .normal
    await checkWait(8, "nach Freigabe wieder verbunden (Backoff läuft weiter)") { log.count(isConnected) > rejectConnects }

    // 6. Abbruch durch den Konsumenten beendet die Schleife
    consumer.cancel()
    _ = await consumer.value
    let handshakes = device.handshakes
    try? await Task.sleep(for: .seconds(1.5))
    check(device.handshakes == handshakes, "nach cancel keine neuen Verbindungen")
}

/// Sicherheitsregel (APP-RECHERCHE 2.8): Nach einem Abbruch wird kein Steuerbefehl wiederholt oder
/// zwischengespeichert. Ein veralteter „Pumpe an“ darf nach dem Wiederverbinden nicht noch einmal ankommen.
func testNoReplay(_ device: FakeDevice) async {
    print("Keine Wiederholung von Steuerbefehlen")
    let endpoint = DeviceEndpoint(host: "127.0.0.1", port: Int(device.port))
    let client = ESP32Client(endpoint: endpoint, tokenProvider: { "tok123" }, requestTimeout: 1.0,
                             liveTiming: .init(pingInterval: 1, timeout: 2, delayScale: 0.2, random: { 0.5 }))
    func controlPosts() -> Int { device.seen.filter { $0.method == "POST" && $0.target.hasPrefix("/api/v1/control") }.count }
    let base = controlPosts()

    // Live-Kanal steht, dann Befehl, Gerät antwortet nicht, Verbindung reißt ab, App verbindet neu.
    let log = UpdateLog()
    let consumer = Task { for await update in client.liveUpdates() { log.add(update) } }
    await checkWait(3, "Live-Kanal steht") { log.count(isConnected) >= 1 }
    device.neverAnswer("POST /api/v1/control")
    let request = ControlRequest(requestId: "no-replay-1", command: .dosingStart(volumeMl: 1))
    var failed = false
    do { _ = try await client.control(request) } catch { failed = true }
    check(failed, "Befehl ohne Antwort scheitert mit Fehler (keine stille Wiederholung)")
    let connectsBefore = log.count(isConnected)
    device.dropSockets()
    await checkWait(5, "nach Abbruch wieder verbunden") { log.count(isConnected) > connectsBefore }
    try? await Task.sleep(for: .seconds(2))
    check(controlPosts() - base == 1, "genau ein POST /control trotz Abbruch und Wiederverbinden (\(controlPosts() - base))")
    check(device.seen.filter { $0.method == "POST" && String(decoding: $0.body, as: UTF8.self).contains("no-replay-1") }.count == 1,
          "dieselbe request_id kam nur einmal an")
    consumer.cancel()
    _ = await consumer.value

    // Gerät weg: Befehl scheitert sofort mit .disconnected, danach kommt nichts mehr nach
    let dead = ESP32Client(endpoint: DeviceEndpoint(host: "127.0.0.1", port: 1), tokenProvider: { "tok123" }, requestTimeout: 1.0)
    var deadError: DeviceError?
    do { _ = try await dead.control(ControlRequest(requestId: "no-replay-2", command: .dosingStop)) } catch { deadError = error as? DeviceError }
    check(deadError == .disconnected, "Gerät nicht erreichbar: .disconnected, kein Zwischenspeichern (\(String(describing: deadError)))")
    try? await Task.sleep(for: .seconds(1))
    check(device.seen.filter { String(decoding: $0.body, as: UTF8.self).contains("no-replay-2") }.isEmpty, "Befehl 2 erreicht nie ein Gerät")
}

func testTokenStore() {
    print("Schlüsselbund")
    let store = TokenStore(service: "HydroApp.test.\(UUID().uuidString)")
    let saved = store.save("abc", for: "hydro-test")
    guard saved else { print("  übersprungen: Schlüsselbund im Kommandozeilenprogramm nicht nutzbar"); return }
    check(store.token(for: "hydro-test") == "abc", "Token gelesen")
    store.save("def", for: "hydro-test")
    check(store.token(for: "hydro-test") == "def", "Token ersetzt")
    check(store.token(for: "anderes") == nil, "anderes Gerät: kein Token")
    store.delete(deviceId: "hydro-test")
    check(store.token(for: "hydro-test") == nil, "Token gelöscht")
}

func testLocalNetwork() {
    print("Lokales Netzwerk gesperrt (R2)")
    check(LocalNetworkRules.policyDenied == -65570, "Bonjour-Fehlercode −65570")
    check(LocalNetworkRules.isDenied(error: .dns(-65570)), "Bonjour-Fehler −65570 = gesperrt")
    check(LocalNetworkRules.isDenied(error: nil, pathReason: .localNetworkDenied), "Pfadgrund localNetworkDenied = gesperrt")
    check(LocalNetworkRules.isDenied(error: .dns(-65570), pathReason: .cellularDenied), "Fehler zählt auch bei anderem Pfadgrund")
    check(!LocalNetworkRules.isDenied(error: nil), "kein Fehler: nicht gesperrt")
    check(!LocalNetworkRules.isDenied(error: .dns(-65537)), "anderer Bonjour-Fehler: nicht gesperrt")
    check(!LocalNetworkRules.isDenied(error: .posix(.ECONNREFUSED)), "Verbindung abgelehnt (Gerät aus): nicht gesperrt")
    check(!LocalNetworkRules.isDenied(error: .posix(.ETIMEDOUT), pathReason: .notAvailable), "Zeitüberschreitung: nicht gesperrt")
    check(!LocalNetworkRules.isDenied(error: nil, pathReason: .wifiDenied), "anderer Pfadgrund: nicht gesperrt")
    check(LocalNetworkRules.shouldShowDenied(signalSeen: true, devicesFound: 0), "Signal und nichts gefunden: Hinweis")
    check(!LocalNetworkRules.shouldShowDenied(signalSeen: true, devicesFound: 1), "Gerät erreichbar trotz Signal: kein Hinweis")
    check(!LocalNetworkRules.shouldShowDenied(signalSeen: false, devicesFound: 0), "kein Signal: normale Fehlermeldung")

    // Der Dialog darf nie beim Start erscheinen: Netzwerkzugriff nur über `connect()` mit Quelle „Echtes Gerät“.
    let manager = (try? String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)) ?? ""
    let start = manager.range(of: "func start()").map { manager[$0.lowerBound...] } ?? ""
    let startBody = start.prefix(while: { _ in true }).split(separator: "\n", omittingEmptySubsequences: false).prefix(10).joined(separator: "\n")
    check(!manager.isEmpty && !startBody.contains("DeviceDiscovery"), "start() ruft die Suche nicht direkt auf")
    check(manager.contains("case .mock:\n            state = .mock"), "Standardquelle Mock: kein Netzwerkzugriff beim Start")
}

let device = FakeDevice()
testPure()
testLocalNetwork()
await testRest(device)
await testLive(device)
await testNoReplay(device)
testTokenStore()
device.stop()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
