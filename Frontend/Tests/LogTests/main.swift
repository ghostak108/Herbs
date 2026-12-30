import Foundation
import OSLog

// Nachweis, dass `AppLog` keine Geheimnisse schreibt. Aufruf: run-log-tests.sh

var failures = 0
var checks = 0
func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition { failures += 1; print("  FEHLER: \(message)") }
}
func waitUntil(_ seconds: Double = 6, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return condition()
}

let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
func fixture(_ name: String) -> Data { try! Data(contentsOf: fixtures.appendingPathComponent(name)) }

let pin = "483920"
let token = try! APICoding.decoder().decode(PairResponse.self, from: fixture("rest/pair_response.json")).token
let info = try! APICoding.decoder().decode(DeviceInfo.self, from: fixture("rest/info.json"))

let device = FakeDevice(fixtures: fixtures, currentTime: true)
device.serveDefaultRoutes()
let address = "127.0.0.1"
let secrets = ["Token": token, "PIN": pin, "Adresse": address, "Port": String(device.port), "Gerätekennung": info.deviceId, "Gerätename": info.deviceName]
/// Fehlerantwort, die alle Geheimnisse im Code, in der Meldung und in den Details trägt.
let leaky = Data(#"{"error":{"code":"\#(pin) \#(token)","message":"\#(address) \#(pin)","details":{"pin":"\#(pin)"}}}"#.utf8)
/// Kein gültiges Format, die Geheimnisse stehen in der Antwort und damit im Text des Lesefehlers.
let unreadable = Data(#"{"\#(token)":"\#(pin)","time_utc":"\#(address)"}"#.utf8)

let begin = Date().addingTimeInterval(-1)
let suite = "HydroApp.test.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defaults.set(DeviceSource.device.rawValue, forKey: DeviceSource.storageKey)
defaults.set(ConnectionMode.manual.rawValue, forKey: "connectionMode")
defaults.set("\(address):\(device.port)", forKey: "manualHost")
let tokens = TokenStore(service: suite, usesDataProtection: false)
var services = ConnectionServices()
services.cache = { _ in nil }
services.makeClient = { endpoint, token in ESP32Client(endpoint: endpoint, tokenProvider: { token }, requestTimeout: 1) }
let app = AppState(client: OfflineDeviceClient(), fallbackInterval: .milliseconds(200))
let link = ConnectionManager(app: app, tokens: tokens, defaults: defaults, services: services)

print("Koppeln und Verbinden")
link.start()
check(await waitUntil { if case .needsPairing = link.state { true } else { false } }, "Fake-Gerät gefunden, PIN nötig")
device.route("POST /api/v1/pair", 403, leaky)
await link.pair(pin: pin)
check(link.pairError?.contains(pin) == true, "Gegenprobe: Der Fehlertext trägt die PIN wirklich")
device.route("POST /api/v1/pair", 403, Data(#"{"error":{"code":"invalid_pin"}}"#.utf8))
await link.pair(pin: pin)
device.route("POST /api/v1/pair", 200, unreadable)
await link.pair(pin: pin)
device.route("POST /api/v1/pair", 200, fixture("rest/pair_response.json"))
await link.pair(pin: pin)
check(tokens.token(for: info.deviceId) == token, "gekoppelt, Token im Schlüsselbund")
check(await waitUntil { app.connection == .live }, "Live-Kanal steht")
check(device.seen.contains { $0.headers["authorization"] == "Bearer \(token)" }, "Gegenprobe: Token wurde wirklich gesendet")

print("Steuern")
let control = ControlModel(app: app)
device.route("POST /api/v1/control", 202, fixture("rest/control_dosing_start_response.json"))
await control.startDosing()
device.route("POST /api/v1/control", 409, leaky)
await control.stopDosing()
device.route("POST /api/v1/control", 200, unreadable)
await control.setCirculation(.off)

print("Störungen")
device.route("GET /api/v1/state", 200, unreadable)
device.mode = .reject
device.dropSockets()
check(await waitUntil { app.connection == .faulty }, "unlesbar: gestört")
device.route("GET /api/v1/state", 500, leaky)
check(await waitUntil { app.lastError?.status == 500 }, "HTTP 500")
device.answersRest = false
check(await waitUntil { app.connection == .disconnected }, "Gerät stumm: getrennt")
link.connect()
check(await waitUntil(12) { if case .failed = link.state { true } else { false } }, "Adresse antwortet nicht")
await link.pair(pin: pin)
app.stop()

print("Protokoll zurücklesen")
let store = try OSLogStore(scope: .currentProcessIdentifier)
func lines(_ subsystem: String) throws -> [String] {
    try store.getEntries(at: store.position(date: begin), matching: NSPredicate(format: "subsystem == %@", subsystem))
        .compactMap { $0 as? OSLogEntryLog }.map { "[\($0.category)] \($0.composedMessage)" }
}
/// Gegenprobe: Findet die Suche ein Geheimnis, wenn es wirklich im Protokoll steht?
let planted = "HydroApp.test.gegenprobe"
Logger(subsystem: planted, category: "Probe").notice("\(secrets.values.joined(separator: " "), privacy: .public)")
try? await Task.sleep(for: .milliseconds(300))
let probe = try lines(planted).joined(separator: "\n")
for (name, value) in secrets { check(probe.contains(value), "Gegenprobe: \(name) wäre auffindbar") }

let log = try lines(AppLog.subsystem)
print(log.map { "    " + $0 }.joined(separator: "\n"))
let text = log.joined(separator: "\n")
for (name, value) in secrets { check(!text.localizedCaseInsensitiveContains(value), "\(name) steht im Protokoll") }
for word in ["gekoppelt", "invalid_pin", "unbekannter Fehlercode · HTTP 403", "Antwort unlesbar", "erste Werte", "live", "Befehl: Dosieren",
             "Befehl angenommen", "Befehl gescheitert", "HTTP 500", "getrennt", "kein Gerät gefunden"] {
    check(text.contains(word), "„\(word)“ fehlt im Protokoll")
}
check(log.count < 60, "Protokoll bleibt knapp (\(log.count) Zeilen)")

tokens.delete(deviceId: info.deviceId)
defaults.removePersistentDomain(forName: suite)
device.stop()
print("\(checks - failures) von \(checks) Prüfungen ok")
exit(failures > 0 ? 1 : 0)
