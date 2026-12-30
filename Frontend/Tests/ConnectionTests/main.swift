import Foundation
import Observation
import Synchronization

// Test des Verbindungsablaufs (ConnectionManager, AppState, Entwurf der Einstellungen) mit der einstellbaren
// Attrappe `ScriptedDeviceClient`: ohne Netzwerk, ohne Gerät, mit eigener Uhr. Aufruf: run-connection-tests.sh

var failures = 0
var checks = 0

func check(_ condition: Bool, _ message: String) {
    checks += 1
    if !condition { failures += 1; print("  FEHLER: \(message)") }
}

func waitUntil(_ seconds: Double = 2, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// Zeit für Dinge, die gerade NICHT passieren sollen.
func pause() async { try? await Task.sleep(for: .milliseconds(120)) }

let hello = LiveUpdate.connected(WSHello(apiVersion: 1, stateIntervalS: 2))

/// Gerät mit eigenem Namen und eigener Wassertemperatur, damit Werte zweier Geräte unterscheidbar sind.
func makeDevice(_ name: String, water: Double, pairing: Bool = false) -> ScriptedDeviceClient {
    let device = ScriptedDeviceClient(base: MockDeviceClient(latency: .zero, liveInterval: .milliseconds(50)))
    device.editInfo = { $0.deviceId = "hydro-\(name)"; $0.deviceName = name; $0.pairingRequired = pairing }
    device.editState = { $0.measurements.waterTempC = water }
    device.editSettings = { $0.deviceName = name }
    return device
}

/// App mit eingespritzter Suche, Uhr und Geräten. Adressen sind nur Schlüssel, es wird nichts gesendet.
@MainActor
final class World {
    let app: AppState
    let defaults: UserDefaults
    let tokens = TokenStore(service: "HydroApp.test.\(UUID().uuidString)", usesDataProtection: false)
    private(set) var link: ConnectionManager!
    private let suite = "HydroApp.test.\(UUID().uuidString)"

    var devices: [String: ScriptedDeviceClient] = [:]
    var infos: [String: DeviceInfo] = [:]
    /// Welche Adressen gerade auf die Suche antworten.
    var reachable: Set<String> = []
    var searches = 0
    /// iOS sperrt „Lokales Netzwerk“: Auch eine feste Adresse antwortet dann nicht.
    var networkDenied = false
    var clock = Date(timeIntervalSince1970: 1_800_000_000)

    init(debug: Bool = false, source: DeviceSource? = nil, mode: AppMode = .standard, start: Bool = true,
         devices: [(host: String, device: ScriptedDeviceClient, info: DeviceInfo)] = []) {
        app = AppState(client: OfflineDeviceClient(), fallbackInterval: .milliseconds(40))
        defaults = UserDefaults(suiteName: suite)!
        if let source { defaults.set(source.rawValue, forKey: "deviceSource") }
        defaults.set(mode.rawValue, forKey: AppMode.storageKey)
        for entry in devices {
            self.devices[entry.host] = entry.device
            infos[entry.host] = entry.info
            reachable.insert(entry.host)
        }
        var services = ConnectionServices()
        services.isDebugBuild = debug
        services.cache = { _ in nil }
        services.now = { [unowned self] in clock }
        services.probe = { [unowned self] endpoint, _ in searches += 1; return found(endpoint.host) }
        services.discover = { [unowned self] in
            searches += 1
            return DiscoveryResult(devices: reachable.sorted().compactMap { found($0) })
        }
        services.isDenied = { [unowned self] _ in networkDenied }
        services.makeClient = { [unowned self] endpoint, _ in
            if let device = self.devices[endpoint.host] { return device }
            return OfflineDeviceClient()
        }
        link = ConnectionManager(app: app, tokens: tokens, defaults: defaults, services: services)
        if start { link.start() }
    }

    private func found(_ host: String) -> FoundDevice? {
        guard reachable.contains(host), let info = infos[host] else { return nil }
        return FoundDevice(endpoint: DeviceEndpoint(host: host), info: info)
    }

    var isMock: Bool { app.client is MockDeviceClient }
    var water: Double? { app.state?.measurements.waterTempC }
    var isConnected: Bool { if case .connected = link.state { true } else { false } }
    var isDenied: Bool { if case .localNetworkDenied = link.state { true } else { false } }
    var isFailed: Bool { if case .failed = link.state { true } else { false } }
    var needsPairing: Bool { if case .needsPairing = link.state { true } else { false } }

    func close() {
        app.stop()
        infos.values.forEach { tokens.delete(deviceId: $0.deviceId) }
        defaults.removePersistentDomain(forName: suite)
    }
}

func entry(_ host: String, _ name: String, water: Double, pairing: Bool = false) async -> (host: String, device: ScriptedDeviceClient, info: DeviceInfo) {
    let device = makeDevice(name, water: water, pairing: pairing)
    let info = try! await device.info()
    return (host, device, info)
}

// MARK: - Attrappe

func testScriptedClient() async {
    print("Attrappe")
    let device = makeDevice("A", water: 20)
    let request = ControlRequest(requestId: "lost-1", command: .circulationSet(.on))
    device.script[.control] = [.lostAnswer]
    var error: DeviceError?
    do { _ = try await device.control(request) } catch let caught { error = caught as? DeviceError }
    check(error == .timeout, "Antwort verloren: App sieht eine Zeitüberschreitung")
    check(device.executed == [request], "Antwort verloren: Befehl wurde trotzdem ausgeführt")

    device.script[.control] = [.fail(.disconnected)]
    _ = try? await device.control(ControlRequest(requestId: "fail-1", command: .dosingStop))
    check(device.executed.count == 1, "Fehler: Befehl kam nicht an")

    device.script[.state] = [.delay(.seconds(30))]
    let slow = Task { () -> Bool in do { _ = try await device.state(); return false } catch { return error is CancellationError } }
    _ = await waitUntil { device.count(.state) == 1 }
    slow.cancel()
    check(await slow.value, "Verzögert und abgebrochen: CancellationError statt 30 s warten")

    device.script[.state] = [.hold]
    let late = Task { try? await device.state() }
    check(await waitUntil { device.isHolding(.state) }, "Antwort wird zurückgehalten")
    device.release(.state)
    check(await late.value != nil, "Nach dem Freigeben kommt die Antwort an")
}

// MARK: - APPN-1: kein Mock im Release

func testSource() async {
    print("Quelle (APPN-1)")
    let fresh = World()
    await pause()
    check(!fresh.isMock, "Release, frisch installiert, „Überspringen“: kein simuliertes Gerät")
    check(fresh.app.state == nil, "Release, frisch installiert: keine Werte")
    check(fresh.searches == 0, "Release, frisch installiert: keine Suche vor der Einrichtung (\(fresh.searches))")
    fresh.close()

    let freshDeveloper = World(mode: .developer)
    await pause()
    check(!freshDeveloper.isMock, "Release, Entwicklermodus ohne Wahl: kein simuliertes Gerät")
    freshDeveloper.close()

    let leftover = World(source: .mock)
    await pause()
    check(!leftover.isMock, "Release, Standardmodus mit alter Auswahl „simuliert“: kein simuliertes Gerät")
    leftover.close()

    let chosen = World(source: .mock, mode: .developer)
    check(chosen.isMock, "Release, Entwicklermodus, bewusst gewählt: simuliertes Gerät")
    chosen.close()

    let debug = World(debug: true)
    check(debug.isMock, "Debug ohne Wahl: simuliertes Gerät wie bisher")
    debug.close()

    let real = World(source: .device, devices: [await entry("10.0.0.1", "A", water: 20)])
    check(await waitUntil { real.isConnected && real.water == 20 }, "Eingerichtet: verbindet sich beim Start von allein")
    check(!real.isMock, "Eingerichtet: echtes Gerät")
    check(!real.app.isSimulated, "Eingerichtet: nicht als „Simuliert“ gekennzeichnet")
    real.link.connect(); real.defaults.set("mock", forKey: "deviceSource"); real.defaults.set("developer", forKey: AppMode.storageKey)
    real.link.sourceChanged()   // Suche abgebrochen, bevor sie loslief
    await pause()
    check(real.link.state == .mock && real.app.isSimulated, "Überholte Suche ändert die Anzeige nicht (\(real.link.state))")
    real.defaults.set("standard", forKey: AppMode.storageKey)
    real.link.modeChanged()
    check(await waitUntil { real.isConnected && real.water == 20 }, "Entwicklermodus verlassen: zurück zum eingerichteten Gerät")
    real.close()

    let undecided = World(source: .mock, mode: .developer)
    undecided.defaults.set("standard", forKey: AppMode.storageKey)
    undecided.link.modeChanged()
    undecided.link.connect()
    undecided.link.retryWhenActive()
    await pause()
    check(undecided.link.state == .notSetUp && undecided.app.state == nil && undecided.searches == 0,
          "Entwicklermodus verlassen, nie eingerichtet: kein Mock, keine Suche")
    undecided.close()
}

// MARK: - APPN-7: „nicht gefunden“ trotz Verbindung

/// Verbundenes Gerät A, danach Ausfall und gescheiterte Suche.
func outage() async -> (World, ScriptedDeviceClient) {
    let a = await entry("10.0.0.1", "A", water: 20)
    let world = World(source: .device, devices: [a])
    check(await waitUntil { world.isConnected && world.app.connection == .restOnly }, "Ausgangslage: verbunden")
    a.device.always[.state] = .fail(.disconnected)
    world.reachable = []
    check(await waitUntil { world.app.connection == .disconnected }, "Ausfall erkannt")
    world.link.watchdogTick()
    check(world.isConnected, "Kurzer Ausfall: noch keine neue Suche")
    world.clock += 21
    world.link.watchdogTick()
    check(await waitUntil { world.isFailed }, "Nach 21 s: Suche, nichts gefunden")
    return (world, a.device)
}

func testRecovery() async {
    print("Ausfall und Wiederkehr (APPN-7)")
    let (world, device) = await outage()
    device.always[.state] = .answer
    check(await waitUntil { world.app.connection == .restOnly }, "Gerät antwortet dem alten Client wieder")
    world.link.watchdogTick()
    check(world.isConnected, "Wieder da: „nicht gefunden“ verschwindet")
    world.close()

    // App wird wieder geöffnet, während „nicht gefunden“ dasteht: gleich suchen, nicht erst nach 20 s.
    let (reopened, back) = await outage()
    back.always[.state] = .answer
    reopened.reachable = ["10.0.0.1"]
    let before = reopened.searches
    reopened.link.retryWhenActive()
    check(await waitUntil { reopened.isConnected } && reopened.searches > before, "Wieder geöffnet: sofort gesucht und verbunden")
    reopened.close()

    // Das Gerät kommt mit neuer Adresse zurück: die nächste Suche muss es finden.
    let (moved, _) = await outage()
    let draft = SettingsModel(app: moved.app)
    draft.draft?.deviceName = "Balkon"
    let new = await entry("10.0.0.9", "A", water: 22)
    moved.devices["10.0.0.9"] = new.device
    moved.infos["10.0.0.9"] = new.info
    moved.reachable = ["10.0.0.9"]
    moved.link.watchdogTick()
    moved.clock += 21
    moved.link.watchdogTick()
    check(await waitUntil { moved.isConnected && moved.water == 22 }, "Neue Adresse: wird gefunden und benutzt")
    draft.syncFromApp()
    check(draft.draft?.deviceName == "Balkon", "Neue Adresse, gleiches Gerät: Entwurf bleibt")
    moved.close()

    // Falsche Adresse von Hand eingetragen, altes Gerät läuft weiter: die Fehlermeldung muss stehen bleiben.
    let manual = World(source: .device, devices: [await entry("10.0.0.1", "A", water: 20)])
    check(await waitUntil { manual.isConnected && manual.app.connection == .restOnly }, "Ausgangslage: verbunden")
    manual.link.preferManualAddress()
    manual.defaults.set("10.0.0.77", forKey: "manualHost")
    manual.link.connect()
    check(await waitUntil { manual.isFailed }, "Falsche Adresse: Meldung")
    manual.link.watchdogTick()
    check(manual.isFailed, "Falsche Adresse: Meldung verschwindet nicht, nur weil das alte Gerät noch antwortet")
    manual.close()

    // C08: feste Adresse, aber iOS sperrt das lokale Netzwerk. „Adresse falsch“ wäre die falsche Fährte.
    let locked = World(source: .device, start: false)
    locked.networkDenied = true
    locked.link.preferManualAddress()
    locked.defaults.set("10.0.0.1", forKey: "manualHost")
    locked.link.connect()
    check(await waitUntil { locked.isDenied }, "Feste Adresse, Netzwerk gesperrt: Hinweis auf die Erlaubnis")
    let allowed = await entry("10.0.0.1", "A", water: 20)
    locked.devices["10.0.0.1"] = allowed.device
    locked.infos["10.0.0.1"] = allowed.info
    locked.reachable = ["10.0.0.1"]
    locked.networkDenied = false
    locked.link.retryWhenActive()
    check(await waitUntil { locked.isConnected }, "Erlaubnis erteilt: verbindet sich von allein")
    locked.close()
}

// MARK: - C66: Sensorliste meldet sich nur bei echter Änderung

func testSensorStatus() async {
    print("Sensorstatus (C66)")
    let device = makeDevice("A", water: 20)
    let app = AppState(client: device)
    let changes = Mutex(0)
    func watch() { withObservationTracking { _ = app.sensorStatus } onChange: { changes.withLock { $0 += 1 } } }
    await app.refreshState()
    check(app.sensorStatus != nil && app.sensorStatus == app.state?.sensorStatus, "Sensorstatus kommt mit dem Zustand")
    watch()
    device.editState = { $0.measurements.waterTempC = 25 }
    await app.refreshState()
    check(app.state?.measurements.waterTempC == 25 && changes.withLock { $0 } == 0, "neuer Messwert: keine Meldung")
    device.editState = { $0.sensorStatus[.waterTempC] = .error }
    await app.refreshState()
    check(changes.withLock { $0 } == 1 && app.sensorStatus?[.waterTempC] == .error, "Sensor gestört: eine Meldung, neuer Wert")
    watch()
    app.replaceClient(makeDevice("B", water: 30), cache: nil)
    check(app.sensorStatus == nil && changes.withLock { $0 } == 2, "Gerätewechsel verwirft auch den Sensorstatus")
    app.stop()
}

// MARK: - APPN-9: alte Antworten nach Gerätewechsel

func testDeviceSwitch() async {
    print("Gerätewechsel (APPN-9)")
    // A: der abgebrochene Rückfall-Task des alten Geräts fragt nicht noch schnell das neue.
    let idle = makeDevice("A", water: 20), next = makeDevice("B", water: 30)
    let app = AppState(client: idle, fallbackInterval: .seconds(60))
    app.start()
    check(await waitUntil { app.state != nil && idle.liveStreams == 1 }, "Gerät A geladen")
    next.always[.state] = .hold
    app.replaceClient(next, cache: nil)
    check(app.state == nil && app.settings == nil && app.lastDataAt == nil, "Wechsel verwirft alle Werte sofort")
    await pause()
    // Genau eine: die eigene erste Abfrage des neuen Geräts. Eine zweite käme vom abgebrochenen Rückfall des alten.
    check(next.count(.state) == 1, "Abgebrochener Rückfall fragt das neue Gerät nicht ab (\(next.count(.state)))")
    next.always[.state] = nil
    next.release(.state)
    check(await waitUntil { app.state?.measurements.waterTempC == 30 }, "Gerät B geladen")
    app.stop()

    // Späte Antworten von A, während B noch lädt: Erfolg, Fehler, 401, Abbruch.
    let lateSteps: [(String, ScriptedDeviceClient.Step)] = [
        ("Erfolg", .answer), ("Zeitüberschreitung", .fail(.timeout)),
        ("401", .fail(.api(401, "unauthorized"))), ("Abbruch", .cancelled)]
    for (name, step) in lateSteps {
        for call in [ScriptedDeviceClient.Call.info, .settings, .state, .events] {
            let a = makeDevice("A", water: 20), b = makeDevice("B", water: 30)
            a.script[call] = [.hold]
            let app = AppState(client: a, fallbackInterval: .seconds(60))
            app.start()
            check(await waitUntil { a.isHolding(call) }, "\(call): Antwort von A steht aus")
            // B schweigt ganz: Was jetzt auftaucht, kann nur von A stammen.
            b.always = [.info: .hold, .state: .hold]
            app.replaceClient(b, cache: nil)
            a.release(call, step)
            await pause()
            check(app.lastError == nil, "\(name) auf \(call): kein Fehler von A bei B (\(String(describing: app.lastError)))")
            check(app.connection == .disconnected && app.state == nil && app.settings == nil && app.recentEvents.isEmpty,
                  "\(name) auf \(call): kein Wert von A bei B")
            check(a.liveStreams + b.liveStreams <= 1, "\(name) auf \(call): alter Ablauf öffnet keinen Live-Kanal beim neuen Gerät")
            app.stop()
            b.release(.info); b.release(.state)
        }
    }

    // B: schon zugestellte Live-Meldung von A darf nach dem Wechsel nicht durchlaufen.
    let a = makeDevice("A", water: 20), b = makeDevice("B", water: 30)
    let live = AppState(client: a, fallbackInterval: .seconds(60))
    live.start()
    check(await waitUntil { a.liveStreams == 1 }, "Live-Kanal A offen")
    a.sendLive(hello)
    check(await waitUntil { live.connection == .live }, "A ist live")
    if var state = live.state {
        state.measurements.waterTempC = 99
        a.sendLive(.state(state))   // liegt bereit, der Task lief aber noch nicht
        b.always = [.info: .hold, .state: .hold]
        live.replaceClient(b, cache: nil)
        await pause()
        check(live.state == nil && live.connection != .live, "Bereitliegende Live-Meldung von A wird verworfen")
    }
    live.stop()
    b.release(.info); b.release(.state)
}

/// Offener Entwurf der Einstellungen beim Gerätewechsel (APPR-10).
func testSettingsDraft() async {
    print("Entwurf der Einstellungen (APPR-10)")
    let a = makeDevice("A", water: 20), b = makeDevice("B", water: 30)
    let app = AppState(client: a, fallbackInterval: .seconds(60))
    app.start()
    check(await waitUntil { app.settings != nil }, "Einstellungen von A geladen")
    let model = SettingsModel(app: app)
    model.draft?.deviceName = "Balkon"
    check(model.hasChanges, "Entwurf hat eine Änderung")

    app.suspend(); app.resume(); model.syncFromApp()
    check(model.draft?.deviceName == "Balkon", "Gleiches Gerät nach dem Hintergrund: Entwurf bleibt")

    app.replaceClient(OfflineDeviceClient(), cache: nil)
    model.syncFromApp()
    check(model.draft == nil && model.base == nil && !model.hasChanges, "Kein Gerät: alter Entwurf ist weg")
    app.replaceClient(b, cache: nil)
    check(await waitUntil { app.settings != nil }, "Einstellungen von B geladen")
    model.syncFromApp()
    check(model.draft?.deviceName == "B", "Neues Gerät: eigener Stand (\(model.draft?.deviceName ?? "–"))")

    // Sichern läuft noch, dann Wechsel: die Antwort von B darf nicht beim nächsten Gerät landen.
    model.draft?.deviceName = "Küche"
    b.script[.updateSettings] = [.hold]
    let saving = Task { await model.save() }
    check(await waitUntil { b.isHolding(.updateSettings) }, "Sichern läuft")
    app.replaceClient(OfflineDeviceClient(), cache: nil)
    model.syncFromApp()
    b.release(.updateSettings)
    await saving.value
    check(app.settings == nil && model.draft == nil && model.feedback == nil, "Späte Antwort auf das Sichern wird verworfen")
    app.stop()
}

// MARK: - Hintergrund

func testSuspendResume() async {
    print("Hintergrund: suspend und resume")
    let device = makeDevice("A", water: 20)
    let app = AppState(client: device, fallbackInterval: .milliseconds(40))
    app.start(); app.start()
    check(await waitUntil { device.liveStreams == 1 && app.state != nil }, "Gestartet")
    check(device.count(.info) == 1, "Doppelter Start ist harmlos")
    device.sendLive(hello)
    check(await waitUntil { app.connection == .live }, "live")
    await pause()

    app.suspend()
    await pause()
    let before = device.calls.count
    await pause()
    check(device.calls.count == before, "Im Hintergrund keine Anfragen")
    check(app.state != nil && app.settings != nil, "Im Hintergrund bleiben die Werte")

    app.resume()
    check(app.connection == .restOnly, "Nach der Rückkehr nicht blind „live“")
    app.resume()
    check(await waitUntil { device.liveStreams == 2 }, "Live-Kanal neu geöffnet")
    check(device.count(.info) == 2, "Doppeltes resume startet nur einmal")
    device.sendLive(hello)
    check(await waitUntil { app.connection == .live }, "wieder live")
    check(device.executed.isEmpty, "Kein Steuerbefehl durch suspend oder resume")

    // Abfrage läuft beim Wechsel in den Hintergrund: ihr Abbruch ist kein Gerätefehler.
    app.suspend()
    await pause()   // der alte Ablauf ist beendet, die nächste Abfrage gehört sicher zum neuen
    device.always[.state] = .hold
    app.resume()
    check(await waitUntil { device.isHolding(.state) }, "Abfrage unterwegs")
    app.suspend()
    device.release(.state, .cancelled)
    await pause()
    check(app.lastError == nil && app.connection != .disconnected, "Abbruch im Hintergrund: kein „getrennt“ (\(String(describing: app.lastError)))")
    app.stop()
}

/// Rhythmus der Pumpe ändern (`ControlModel`), während das Gerät wechselt. Steuerbefehle selbst: Punkt C04.
func testControlSettings() async {
    print("Einstellungen aus der Steuerung")
    for conflict in [false, true] {
        let a = makeDevice("A", water: 20), b = makeDevice("B", water: 30)
        let app = AppState(client: a, fallbackInterval: .seconds(60))
        app.start()
        check(await waitUntil { app.recentEvents.isEmpty == false || a.liveStreams == 1 }, "Gerät A geladen")
        let model = ControlModel(app: app)
        a.script[.updateSettings] = [.hold]
        let sending = Task { await model.setAutoDosing(enabled: false) }
        check(await waitUntil { a.isHolding(.updateSettings) }, "Schreiben an A läuft")
        b.always[.info] = .hold
        app.replaceClient(b, cache: nil)
        a.release(.updateSettings, conflict ? .fail(.api(409, "rev_conflict")) : .answer)
        await sending.value
        check(app.settings == nil, "Antwort von A landet nicht bei B (Konflikt: \(conflict))")
        check(b.count(.updateSettings) == 0, "Kein Schreiben an B (Konflikt: \(conflict))")
        app.stop(); b.release(.info)
    }
}

// MARK: - APPN-3, APPN-6: Ereignisse nachladen, Teile unabhängig laden

func testEvents() async {
    print("Ereignisse und Nachladen (APPN-3, APPN-6)")
    // `info` scheitert einmal: der Rest kommt trotzdem.
    let a = makeDevice("A", water: 20)
    a.script[.info] = [.fail(.api(503, "busy"))]
    let app = AppState(client: a, fallbackInterval: .milliseconds(40))
    app.start()
    check(await waitUntil { app.state != nil && app.settings != nil && !app.recentEvents.isEmpty },
          "Info gescheitert: Einstellungen, Zustand und Ereignisse trotzdem da")
    check(await waitUntil { app.deviceInfo != nil }, "Info wird nachgeholt")
    app.stop()

    // Gerät beim Start nicht erreichbar, Live-Kanal kommt später: alles wird nachgeholt.
    let late = makeDevice("A", water: 20)
    late.always = [.info: .fail(.disconnected), .settings: .fail(.disconnected), .state: .fail(.disconnected), .events: .fail(.disconnected)]
    let lateApp = AppState(client: late, fallbackInterval: .seconds(60))
    lateApp.start()
    check(await waitUntil { late.liveStreams == 1 }, "Nicht erreichbar: Live-Kanal wird trotzdem versucht")
    late.always = [:]
    late.sendLive(hello)
    check(await waitUntil { lateApp.deviceInfo != nil && lateApp.settings != nil && !lateApp.recentEvents.isEmpty },
          "Nach dem Verbinden: Info, Einstellungen, Ereignisse nachgeladen")
    lateApp.stop()

    // Unterbrechung: fehlende Ereignisse kommen nach, ohne Doppelte.
    let b = makeDevice("B", water: 20)
    let live = AppState(client: b, fallbackInterval: .seconds(60))
    live.start()
    check(await waitUntil { b.liveStreams == 1 && !live.recentEvents.isEmpty }, "Ereignisse geladen")
    b.sendLive(hello)
    let known = live.recentEvents
    let missed = DeviceEvent(tUtc: Date(), type: "alarm_raised", data: ["code": .string("ph_high")], eventId: "e-900001")
    b.extraEvents = [missed]
    b.sendLive(.disconnected)
    b.sendLive(hello)
    check(await waitUntil { live.recentEvents.contains { $0.eventId == "e-900001" } }, "Verpasstes Ereignis nach der Unterbrechung nachgeladen")
    b.sendLive(.event(missed))   // kommt zusätzlich über den Live-Kanal
    await pause()
    check(live.recentEvents.filter { $0.eventId == "e-900001" }.count == 1, "Kein doppeltes Ereignis")
    check(live.recentEvents.count == known.count + 1 && Set(live.recentEvents.map(\.id)).count == live.recentEvents.count,
          "Bekannte Ereignisse bleiben, jede Kennung einmal (\(live.recentEvents.count))")

    // Zwei Alarme in derselben Sekunde.
    let now = Date()
    let before = live.recentEvents.count
    for code in ["level_empty", "ec_mS_cm_low"] {
        b.sendLive(.event(DeviceEvent(tUtc: now, type: "alarm_raised", data: ["code": .string(code)])))
    }
    await pause()
    check(live.recentEvents.count == before + 2 && Set(live.recentEvents.map(\.id)).count == before + 2,
          "Zwei Alarme in derselben Sekunde: zwei Meldungen mit eigener Kennung")
    live.stop()
}

// MARK: - C08: wirklich die letzten 7 Tage

func testSevenDays() async {
    print("Meldungen der letzten 7 Tage (C08)")
    let now = Date()
    // Rhythmus „Jungpflanzen“: 96 Schaltungen am Tag, 7 Tage lang, dazwischen jeden Tag ein Alarm.
    let switching = (0..<672).map { i in
        DeviceEvent(tUtc: now.addingTimeInterval(-Double(i) * 900 - 60), type: "circulation_changed",
                    data: ["reason": .string("schedule"), "on": .bool(i % 2 == 0)], eventId: "s-\(i)")
    }
    let alarms = (0..<7).map { day in
        DeviceEvent(tUtc: now.addingTimeInterval(-Double(day) * 86_400 - 80_000), type: "alarm_raised",
                    data: ["code": .string("ph_high")], eventId: "a-\(day)")
    }
    let tooOld = DeviceEvent(tUtc: now.addingTimeInterval(-8 * 86_400), type: "alarm_raised", data: ["code": .string("ph_low")], eventId: "old")
    func alarmCount(_ app: AppState) -> Int { app.recentEvents.filter { $0.type == "alarm_raised" }.count }

    let device = makeDevice("A", water: 20)
    device.eventLog = switching + alarms + [tooOld]
    let app = AppState(client: device, fallbackInterval: .seconds(60))
    check(!app.hasAllEvents, "Vor dem Laden: „nichts passiert“ wäre geraten")
    app.start()
    check(await waitUntil { app.hasAllEvents }, "Alles geladen")
    check(alarmCount(app) == 7, "672 Schaltungen in 7 Tagen: alle 7 Alarme da (\(alarmCount(app)))")
    check(app.recentEvents.count == 679 && Set(app.recentEvents.map(\.id)).count == 679, "Jedes Ereignis genau einmal (\(app.recentEvents.count))")
    check(device.eventLimits.allSatisfy { $0 <= 500 } && device.count(.events) == 2, "Zwei Abfragen, je höchstens 500")

    // Kurze Unterbrechung: eine Seite genügt, sie schließt an Bekanntes an.
    device.sendLive(hello)
    await pause()
    let before = device.count(.events)
    device.sendLive(.disconnected)
    device.sendLive(hello)
    check(await waitUntil { device.count(.events) > before }, "Nach der Unterbrechung wird nachgeladen")
    await pause()
    check(device.count(.events) == before + 1 && alarmCount(app) == 7, "Lückenlos: eine Abfrage reicht")
    app.stop()

    // Die zweite Seite scheitert: nicht so tun, als wäre alles da; später vollständig nachholen.
    let flaky = makeDevice("B", water: 20)
    flaky.eventLog = switching + alarms
    flaky.script[.events] = [.answer, .fail(.timeout)]
    let partial = AppState(client: flaky, fallbackInterval: .seconds(60))
    partial.start()
    check(await waitUntil { flaky.count(.events) >= 2 && flaky.liveStreams == 1 }, "Zweite Seite abgefragt")
    check(!partial.hasAllEvents && !partial.recentEvents.isEmpty, "Teil geladen: Liste gefüllt, aber nicht als vollständig gemeldet")
    check(await waitUntil { partial.eventsFailed }, "Gescheitertes Laden ist sichtbar (C63)")
    await partial.reloadEvents()      // „Erneut versuchen“
    check(partial.hasAllEvents, "Rest nachgeholt")
    check(!partial.eventsFailed, "Nach dem Erfolg steht kein Fehler mehr da")
    check(alarmCount(partial) == 7, "Danach alle Alarme da (\(alarmCount(partial)))")

    // Gerätewechsel mitten im Laden: Ereignisse von B landen nicht bei C.
    let next = makeDevice("C", water: 20)
    next.eventLog = []
    partial.replaceClient(next, cache: nil)
    check(!partial.hasAllEvents && partial.recentEvents.isEmpty, "Neues Gerät: Liste leer und noch nicht vollständig")
    check(await waitUntil { partial.hasAllEvents }, "Neues Gerät ohne Ereignisse: jetzt gilt „nichts passiert“")
    check(partial.recentEvents.isEmpty, "Keine Ereignisse vom alten Gerät")
    partial.stop()

    // Obergrenze: Schaltungen nach Plan weichen, Alarme nie.
    let kept = DeviceEvent.merged(switching, with: alarms, limit: 100)
    check(kept.count == 100 && kept.filter { $0.type == "alarm_raised" }.count == 7, "Zu viel: Alarme bleiben")
}

// MARK: - APPN-2, API-19: Alter der Daten, unlesbarer Zustand

func testDataAge() async {
    print("Alter der Daten und Störung (APPN-2)")
    // Verbunden, aber es kommt nichts mehr: nach der Frist nicht mehr „live“.
    let quiet = makeDevice("A", water: 20)
    let app = AppState(client: quiet, fallbackInterval: .seconds(60), staleAfter: 0.4)
    app.start()
    check(await waitUntil { quiet.liveStreams == 1 }, "Gestartet")
    quiet.sendLive(hello)
    check(await waitUntil { app.connection == .live && app.dataStatus == .current }, "Frisch: live")
    quiet.always[.state] = .hold
    check(await waitUntil { app.connection != .live && app.dataStatus != .current }, "Frist abgelaufen: nicht mehr „live“ (\(app.connection.title))")
    quiet.sendLive(hello)
    await pause()
    check(app.connection != .live, "Gruß ohne Zustand macht alte Werte nicht „live“")
    if let state = app.state { quiet.sendLive(.state(state)) }
    check(await waitUntil { app.connection == .live && app.dataStatus == .current }, "Neuer Zustand: wieder live und frisch")
    app.stop()

    // Unlesbare Zustände: Einzelne schaden nicht, drei in Folge schon.
    let bad = makeDevice("A", water: 20)
    let live = AppState(client: bad, fallbackInterval: .seconds(60))
    live.start()
    check(await waitUntil { bad.liveStreams == 1 && live.deviceInfo != nil }, "Gestartet")
    bad.sendLive(hello)
    check(await waitUntil { live.connection == .live }, "live")
    bad.always[.state] = .fail(.decoding("since_utc"))
    let unreadable = LiveUpdate.unreadableState(.decoding("since_utc"))
    bad.sendLive(unreadable); bad.sendLive(unreadable)
    if let state = live.state { bad.sendLive(.state(state)) }
    bad.sendLive(unreadable); bad.sendLive(unreadable)
    await pause()
    check(live.connection == .live, "Zwei in Folge: noch live")
    bad.sendLive(unreadable)
    await pause()
    check(live.connection == .faulty && live.dataStatus == .faulty && live.lastError == .decoding("since_utc"), "Drei in Folge: gestört mit Ursache")
    live.stop()

    // REST-Fehler: 503 vom eigenen Gerät ist „gestört“, dieselbe Antwort von etwas anderem ist „getrennt“.
    for (name, foreign) in [("eigenes Gerät", false), ("fremdes Gerät an der Adresse", true)] {
        let device = makeDevice("A", water: 20)
        let rest = AppState(client: device, fallbackInterval: .milliseconds(40))
        rest.start()
        check(await waitUntil { rest.connection == .restOnly && rest.deviceInfo != nil }, "\(name): verbunden")
        if foreign { device.editInfo = { $0.deviceId = "drucker" } }
        device.always[.state] = .fail(.api(503, "busy"))
        check(await waitUntil { rest.connection == (foreign ? .disconnected : .faulty) }, "\(name): 503 → \(rest.connection.title)")
        rest.stop()
    }

    // Rückkehr aus dem Hintergrund: lange weg → „wird aktualisiert“, kurz weg → nichts flackert.
    let device = makeDevice("A", water: 20)
    let back = AppState(client: device, fallbackInterval: .seconds(60), staleAfter: 0.3)
    back.start()
    check(await waitUntil { device.liveStreams == 1 }, "Gestartet")
    back.suspend()
    back.resume()
    check(back.dataStatus == .current, "Kurz im Hintergrund: Werte gelten weiter")
    await pause()
    back.suspend()
    try? await Task.sleep(for: .milliseconds(400))
    device.always[.state] = .hold
    back.resume()
    check(back.dataStatus == .updating, "Lange im Hintergrund: Werte werden aktualisiert")
    check(await waitUntil { device.isHolding(.state) }, "Abfrage unterwegs")
    device.always[.state] = nil
    device.release(.state)
    check(await waitUntil { back.dataStatus == .current }, "Antwort da: wieder frisch")
    back.stop()
}

// MARK: - Kopplung

func testPairing() async {
    print("Kopplung und 401")
    let a = await entry("10.0.0.1", "A", water: 20, pairing: true)
    let world = World(source: .device, devices: [a])
    guard world.tokens.save("probe", for: a.info.deviceId) else {
        check(false, "Schlüsselbund nicht nutzbar: Kopplung ungeprüft"); world.close(); return
    }
    world.tokens.delete(deviceId: a.info.deviceId)
    check(await waitUntil { world.needsPairing }, "Ohne Token: PIN nötig")
    await world.link.pair(pin: "000000")
    check(world.needsPairing && world.link.pairError != nil, "Falsche PIN: Meldung, weiter PIN nötig")
    await world.link.pair(pin: "483920")
    check(world.isConnected && world.tokens.token(for: a.info.deviceId) != nil, "Richtige PIN: gekoppelt")
    check(await waitUntil { world.water == 20 }, "Werte nach der Kopplung")

    a.device.always[.state] = .fail(.api(401, "unauthorized"))
    check(await waitUntil { world.app.lastError?.code == "unauthorized" }, "401 im Betrieb")
    world.link.watchdogTick()
    check(world.needsPairing && world.tokens.token(for: a.info.deviceId) == nil, "401 im Betrieb: Token weg, PIN-Abfrage")
    world.close()

    // Spätes 401 von A nach dem Wechsel zu B: das Token von B muss bleiben.
    let a2 = await entry("10.0.0.1", "A", water: 20, pairing: true), b2 = await entry("10.0.0.2", "B", water: 30, pairing: true)
    let two = World(source: .device, start: false, devices: [a2, b2])
    two.tokens.save("ta", for: a2.info.deviceId); two.tokens.save("tb", for: b2.info.deviceId)
    a2.device.always[.info] = .hold; b2.device.always = [.info: .hold, .state: .hold]
    two.link.select(FoundDevice(endpoint: DeviceEndpoint(host: "10.0.0.1"), info: a2.info))
    check(await waitUntil { a2.device.isHolding(.info) }, "Anfrage an A steht aus")
    two.link.select(FoundDevice(endpoint: DeviceEndpoint(host: "10.0.0.2"), info: b2.info))
    a2.device.release(.info, .fail(.api(401, "unauthorized")))
    await pause()
    two.link.watchdogTick()
    check(two.isConnected && two.tokens.token(for: b2.info.deviceId) == "tb", "Spätes 401 von A löscht das Token von B nicht")
    two.close()
    b2.device.release(.info); b2.device.release(.state)

    // Antwort auf die PIN kommt erst, nachdem ein anderes Gerät gewählt wurde.
    let a3 = await entry("10.0.0.1", "A", water: 20, pairing: true), b3 = await entry("10.0.0.2", "B", water: 30)
    let late = World(source: .device, start: false, devices: [a3, b3])
    late.link.select(FoundDevice(endpoint: DeviceEndpoint(host: "10.0.0.1"), info: a3.info))
    a3.device.script[.pair] = [.hold]
    let pairing = Task { await late.link.pair(pin: "483920") }
    check(await waitUntil { a3.device.isHolding(.pair) }, "Kopplung mit A läuft")
    late.link.select(FoundDevice(endpoint: DeviceEndpoint(host: "10.0.0.2"), info: b3.info))
    a3.device.release(.pair)
    await pairing.value
    check(await waitUntil { late.water == 30 }, "Späte Kopplung mit A verdrängt B nicht (\(String(describing: late.water)))")
    late.close()
}

// MARK: - Widget: einmal im Hintergrund lesen (C83)

func testReadOnce() async {
    print("Hintergrund-Abruf")
    let a = await entry("10.0.0.1", "A", water: 21)
    let world = World(source: .device, devices: [a])
    check(await waitUntil { world.water == 21 }, "verbunden")
    world.app.suspend()
    await pause()
    let calls = a.device.calls.count, searches = world.searches, taken = world.app.lastDataAt
    a.device.editState = { $0.measurements.waterTempC = 24 }
    let result = await world.link.readOnce()
    check(result?.0.measurements.waterTempC == 24, "liest den neuen Zustand")
    check(Array(a.device.calls.dropFirst(calls)) == [.state, .settings], "nur Zustand und Einstellungen: \(a.device.calls.dropFirst(calls))")
    check(a.device.executed.isEmpty, "kein Steuerbefehl")
    check(world.searches == searches + 1, "eine bekannte Adresse, keine Suche")
    check(world.water == 21 && world.app.lastDataAt == taken && world.isConnected, "die App selbst bleibt unberührt")

    a.device.script[.state] = [.fail(.timeout)]
    check(await world.link.readOnce() == nil, "keine Antwort: kein Stand")
    a.device.script[.settings] = [.fail(.timeout)]
    check(await world.link.readOnce() == nil, "ohne Grenzwerte und ohne Zwischenspeicher: kein Stand")
    world.reachable = []
    let before = world.searches
    check(await world.link.readOnce() == nil && world.searches == before + 1, "nicht erreichbar: keine weitere Suche")
    world.reachable = ["10.0.0.1"]

    // Während der Abfrage auf das simulierte Gerät gewechselt: Die Antwort gehört nicht mehr dazu.
    a.device.script[.state] = [.hold]
    let late = Task { await world.link.readOnce() }
    check(await waitUntil { a.device.isHolding(.state) }, "Abfrage läuft")
    world.defaults.set(DeviceSource.mock.rawValue, forKey: DeviceSource.storageKey)
    world.defaults.set(AppMode.developer.rawValue, forKey: AppMode.storageKey)
    a.device.release(.state)
    check(await late.value == nil, "Quelle gewechselt: Antwort verworfen")
    check(!world.link.canReadOnce, "simuliertes Gerät: kein Hintergrund-Abruf")
    world.close()

    // Gerät mit Kopplung, aber ohne Token: nicht fragen.
    let p = await entry("10.0.0.2", "P", water: 22, pairing: true)
    let locked = World(source: .device, devices: [p])
    check(await waitUntil { locked.needsPairing }, "Kopplung nötig")
    check(await locked.link.readOnce() == nil && p.device.count(.state) == 0, "ohne Token keine Abfrage")
    locked.close()

    let fresh = World()
    check(await fresh.link.readOnce() == nil && fresh.searches == 0, "nie eingerichtet: nichts")
    fresh.close()
}

await testScriptedClient()
await testSource()
await testRecovery()
await testSensorStatus()
await testDeviceSwitch()
await testSettingsDraft()
await testSuspendResume()
await testControlSettings()
await testEvents()
await testSevenDays()
await testDataAge()
await testPairing()
await testReadOnce()
print("\(checks - failures) von \(checks) Prüfungen ok")
if failures > 0 { exit(1) }
