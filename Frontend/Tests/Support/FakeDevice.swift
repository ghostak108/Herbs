import CryptoKit
import Foundation
import Network

/// Fake-ESP32 (HTTP + WebSocket) mit den Beispieldaten aus `Frontend/Fixtures`, nicht Teil der App.
/// Benutzt von `run-network-tests.sh` (nur dieser Mac) und `run-fake-device.sh` (im WLAN, für das echte iPhone).
nonisolated final class FakeDevice: @unchecked Sendable {
    struct Seen { var method: String; var target: String; var headers: [String: String]; var body: Data }
    /// `normal`: gültige Zustände · `faulty`: Gruß, dann nur unlesbare Zustände · `silent`: Gruß, dann nichts ·
    /// `reject`: Verbindung abgelehnt.
    enum WSMode: String { case normal, faulty, silent, reject }

    private let lock = NSLock()
    private var _seen: [Seen] = []
    private var _routes: [String: (Int, Data)] = [:]
    private var _silent: Set<String> = []
    private var _sockets: [NWConnection] = []
    private var _clientTexts: [String] = []
    private var _mode: WSMode = .normal
    private var _handshakes = 0
    private var _answersRest = true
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
    /// `false`: keine REST-Anfrage wird beantwortet, der Client läuft in den Timeout.
    var answersRest: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _answersRest }
        set { lock.lock(); _answersRest = newValue; lock.unlock() }
    }
    func route(_ key: String, _ status: Int, _ body: Data) { lock.lock(); _routes[key] = (status, body); lock.unlock() }
    func neverAnswer(_ key: String) { lock.lock(); _silent.insert(key); lock.unlock() }
    func dropSockets() {
        lock.lock(); let all = _sockets; _sockets = []; lock.unlock()
        all.forEach { $0.cancel() }
    }

    private let fixtures: URL
    /// Uhr des Geräts: `true` ersetzt den festen Zeitstempel der Beispieldaten durch die echte Uhrzeit.
    private let currentTime: Bool
    private let stateInterval: Duration

    /// Standard: nur auf diesem Mac erreichbar, freier Port. `lan`: im ganzen WLAN erreichbar (Skript `run-fake-device.sh`).
    init(fixtures: URL, lan: Bool = false, port requested: UInt16 = 0, currentTime: Bool = false,
         stateInterval: Duration = .milliseconds(400)) {
        self.fixtures = fixtures
        self.currentTime = currentTime
        self.stateInterval = stateInterval
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        if !lan { params.requiredInterfaceType = .loopback }
        listener = try! NWListener(using: params, on: requested == 0 ? .any : NWEndpoint.Port(rawValue: requested)!)
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = {
            switch $0 {
            case .ready: ready.signal()
            case .failed(let error):
                print("Fake-Gerät: Port nicht nutzbar (\(error))")
                exit(1)
            default: break
            }
        }
        listener.newConnectionHandler = { [unowned self] c in
            c.start(queue: queue)
            readRequest(c, Data())
        }
        listener.start(queue: queue)
        ready.wait()
        port = listener.port!.rawValue
    }

    private func file(_ name: String) -> Data {
        (try? Data(contentsOf: fixtures.appendingPathComponent(name))) ?? Data()
    }

    /// Alles, was die App zum Verbinden und Anzeigen braucht.
    func serveDefaultRoutes() {
        route("GET /api/v1/info", 200, file("rest/info.json"))
        route("GET /api/v1/state", 200, file("rest/state.json"))
        route("GET /api/v1/history", 200, file("rest/history.json"))
        route("GET /api/v1/events", 200, file("rest/events.json"))
        route("GET /api/v1/settings", 200, file("rest/settings.json"))
        route("POST /api/v1/pair", 200, file("rest/pair_response.json"))
        route("DELETE /api/v1/pair", 204, Data())
    }

    /// Zustand mit `since_utc: null`: gültiges JSON, aber gegen den Vertrag (so meldete es die Prüfung, API-19).
    var faultyRestState: Data { Self.damaged(file("rest/state.json")) }

    private static func damaged(_ data: Data) -> Data {
        let text = String(decoding: data, as: UTF8.self)
        return Data(text.replacingOccurrences(of: #""since_utc": *"[^"]*""#, with: #""since_utc": null"#, options: .regularExpression).utf8)
    }

    /// Schreibt die aktuelle Uhrzeit in `time_utc` und `t_utc`.
    private func stamped(_ data: Data) -> Data {
        guard currentTime else { return data }
        let now = ISO8601DateFormatter().string(from: Date())
        let text = String(decoding: data, as: UTF8.self)
        return Data(text.replacingOccurrences(of: #""(time_utc|t_utc)": *"[^"]*""#, with: "\"$1\": \"\(now)\"", options: .regularExpression).utf8)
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
        let silent = !_answersRest || _silent.contains(key)
        let route = _routes[key]
        lock.unlock()

        if headers["upgrade"]?.lowercased() == "websocket" { handleWebSocket(c, headers); return }
        if silent { return } // Antwort bleibt aus: der Client läuft in den Timeout
        let (status, payload) = route ?? (404, Data("{\"error\":{\"code\":\"not_found\"}}".utf8))
        respond(c, status, status == 200 && key == "GET /api/v1/state" ? stamped(payload) : payload)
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

        sendFrame(c, file("ws/hello.json"))
        if mode == .normal { sendFrame(c, stamped(file("ws/event_alarm_raised.json"))) }
        sendState(c)
        // Der Modus wird vor jedem Senden neu gelesen: So lässt er sich bei offener Verbindung umschalten.
        Task.detached { [weak self] in
            while true {
                switch c.state {
                case .cancelled, .failed: return
                default: break
                }
                guard let interval = self?.stateInterval else { return }
                try? await Task.sleep(for: interval)
                self?.sendState(c)
            }
        }
        readFrames(c, Data())
    }

    /// Schickt für jeden Code einen Alarm an alle offenen Live-Verbindungen, alle mit derselben Uhrzeit.
    func sendAlarms(_ codes: [String]) {
        let time = ISO8601DateFormatter().string(from: Date())
        let frames = codes.map { code in
            Data(#"{"type":"event","seq":1,"data":{"type":"alarm_raised","t_utc":"\#(time)","data":{"code":"\#(code)","severity":"warning"}}}"#.utf8)
        }
        lock.lock(); let open = _sockets; lock.unlock()
        for c in open { frames.forEach { sendFrame(c, $0) } }
    }

    private func sendState(_ c: NWConnection) {
        switch mode {
        case .normal: sendFrame(c, stamped(file("ws/state.json")))
        case .faulty: sendFrame(c, Self.damaged(stamped(file("ws/state.json"))))
        case .silent, .reject: break
        }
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
