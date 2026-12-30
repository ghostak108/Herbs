import Foundation
import Observation

/// Wie weit die Verbindung zum echten Gerät ist (für die Anzeige in den Einstellungen).
enum LinkState: Equatable {
    /// Noch nie eingerichtet: Die App sucht nicht von allein.
    case notSetUp
    /// Simuliertes Gerät: keine Netzwerkverbindung.
    case mock
    case searching
    /// Mehrere Geräte gefunden, keines davon bekannt.
    case choose([FoundDevice])
    /// Gerät gefunden, aber noch kein Token: PIN nötig.
    case needsPairing(FoundDevice)
    case connected(FoundDevice)
    case failed(String)
    /// iOS verweigert den Zugriff auf das lokale Netzwerk (R2): Hinweiskarte statt Fehlertext.
    case localNetworkDenied

    /// Für das Protokoll, ohne Adresse und Gerätename.
    var logWord: StaticString {
        switch self {
        case .notSetUp: "nicht eingerichtet"
        case .mock: "simuliertes Gerät"
        case .searching: "sucht"
        case .choose: "mehrere Geräte gefunden"
        case .needsPairing: "Gerät gefunden, PIN nötig"
        case .connected: "Gerät gewählt"
        case .failed: "kein Gerät gefunden"
        case .localNetworkDenied: "lokales Netzwerk gesperrt"
        }
    }
}

/// Alles, was der `ConnectionManager` von außen braucht. Die Vorgaben sind die echten; Tests ersetzen einzelne
/// (`run-connection-tests.sh`), ohne Netzwerk und ohne Warten.
struct ConnectionServices {
    var probe: (DeviceEndpoint, TimeInterval) async -> FoundDevice? = { await DeviceDiscovery.probe($0, timeout: $1) }
    var discover: () async -> DiscoveryResult = { await DeviceDiscovery.discover() }
    /// Hat iOS den Zugriff auf diese Adresse gesperrt?
    var isDenied: (DeviceEndpoint) async -> Bool = { await DeviceDiscovery.isDenied($0) }
    /// Client zum Gerät; das Token fehlt beim Koppeln und bei Geräten ohne Kopplung.
    var makeClient: (DeviceEndpoint, String?) -> any DeviceClient = { endpoint, token in
        ESP32Client(endpoint: endpoint, tokenProvider: { token })
    }
    var makeMock: () -> any DeviceClient = { MockDeviceClient(autoDosingDemo: true) }
    var cache: (String) -> SettingsCache? = { SettingsCache.forDevice($0) }
    var now: () -> Date = { Date() }
    var isDebugBuild = DeviceSource.isDebugBuild
}

/// Wählt zwischen Mock und echtem Gerät, findet das Gerät (Bonjour oder manuelle Adresse), koppelt es
/// (PIN → Token im Schlüsselbund) und setzt den passenden `DeviceClient` in den `AppState`.
@MainActor
@Observable
final class ConnectionManager {
    private(set) var state: LinkState = .searching {
        didSet { if state != oldValue { AppLog.note(.connection, state.logWord) } }
    }
    /// Fehlermeldung der letzten Kopplung (leer, wenn alles gut).
    private(set) var pairError: String?
    private(set) var isPairing = false

    private let app: AppState
    private let tokens: TokenStore
    private let defaults: UserDefaults
    private let services: ConnectionServices
    private var connectTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var activeDevice: FoundDevice?
    private var disconnectedSince: Date?
    /// Letzte Suche blieb leer, das bisherige Gerät gilt aber weiter: Antwortet es wieder, ist die Meldung überholt.
    private var resumesOnContact = false

    /// Standardtext, wenn nichts gefunden wurde (die Einrichtung zeigt dann nur ihre Prüfliste).
    static let notFoundText = "Kein Herbs gefunden. Ist es eingeschaltet und im selben 2,4-GHz-WLAN? Sonst die Adresse manuell eintragen."

    private enum Key {
        static let mode = "connectionMode"
        static let manualHost = "manualHost"
        static let lastEndpoint = "lastDeviceEndpoint"
        /// Nur Debug: simuliert „gesperrt“, weil der Simulator Local Network Privacy nicht kennt.
        static let debugDenied = "debugLocalNetworkDenied"
    }

    init(app: AppState, tokens: TokenStore = TokenStore(), defaults: UserDefaults = .standard,
         services: ConnectionServices? = nil) {
        self.app = app
        self.tokens = tokens
        self.defaults = defaults
        self.services = services ?? ConnectionServices()
        if source == nil { state = .notSetUp }
    }

    private var storedSource: DeviceSource? {
        defaults.string(forKey: DeviceSource.storageKey).flatMap(DeviceSource.init)
    }

    /// Die geltende Quelle. Hier sitzt die Regel „kein Mock im Release“, nicht in der Oberfläche.
    private var source: DeviceSource? {
        ConnectionSettings.source(stored: storedSource,
                                  mode: AppMode(rawValue: defaults.string(forKey: AppMode.storageKey) ?? "") ?? .standard,
                                  knowsDevice: defaults.string(forKey: Key.lastEndpoint) != nil,
                                  debug: services.isDebugBuild)
    }

    private var mode: ConnectionMode {
        ConnectionMode(rawValue: defaults.string(forKey: Key.mode) ?? "") ?? .automatic
    }

    // MARK: Lebenszyklus

    /// Beim App-Start: gespeicherte Quelle anwenden und Überwachung starten.
    func start() {
        guard watchdog == nil else { return }
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.watchdogTick()
            }
        }
        sourceChanged()
    }

    /// Nach Wechsel zwischen simuliertem und echtem Gerät.
    func sourceChanged() {
        connectTask?.cancel()
        activeDevice = nil
        disconnectedSince = nil
        resumesOnContact = false
        let source = source
        // Nicht mehr erlaubte Auswahl aufräumen, damit die Einstellungen dasselbe zeigen, was hier gilt.
        if storedSource == .mock, source != .mock { defaults.set(source?.rawValue, forKey: DeviceSource.storageKey) }
        switch source {
        case nil:
            // Keine Suche vor der Einrichtung: Sie erklärt zuerst, wozu iOS nach dem lokalen Netzwerk fragt.
            state = .notSetUp
            app.replaceClient(OfflineDeviceClient(), cache: nil)
        case .mock:
            state = .mock
            app.replaceClient(services.makeMock(), cache: nil)
        case .device:
            app.replaceClient(OfflineDeviceClient(), cache: nil)
            connect()
        }
    }

    /// Entwicklermodus verlassen: Ein dort gewähltes simuliertes Gerät gilt danach nicht mehr.
    func modeChanged() {
        if case .mock = state, source != .mock { sourceChanged() }
    }

    /// (Neu) suchen und verbinden, z. B. nach Änderung der Adresse oder per Knopf.
    func connect() {
        guard source == .device else { return }
        connectTask?.cancel()
        resumesOnContact = false
        state = .searching
        connectTask = Task { await performConnect() }
    }

    /// Aus der Einrichtung: auf „Manuelle Adresse“ umstellen, ohne zu suchen.
    func preferManualAddress() {
        defaults.set(ConnectionMode.manual.rawValue, forKey: Key.mode)
    }

    /// App wird wieder aktiv: nach „gesperrt“ (zurück aus den iOS-Einstellungen) oder „nicht gefunden“ gleich neu
    /// versuchen. In allen anderen Zuständen läuft die Verbindung weiter.
    func retryWhenActive() {
        switch state {
        case .localNetworkDenied, .failed: connect()
        default: break
        }
    }

    // MARK: Suchen

    private func performConnect() async {
        guard !Task.isCancelled else { return }   // schon überholt, bevor es losging
        var found: [FoundDevice] = []
        #if DEBUG
        if defaults.bool(forKey: Key.debugDenied) { state = .localNetworkDenied; return }
        #endif

        if mode == .manual {
            let text = defaults.string(forKey: Key.manualHost) ?? ""
            guard let endpoint = DeviceEndpoint.parse(text) else {
                state = .failed("Bitte eine gültige Adresse eintragen, z. B. 192.168.1.42 oder hydro.local.")
                return
            }
            guard let device = await services.probe(endpoint, 3) else {
                let denied = Task.isCancelled ? false : await services.isDenied(endpoint)
                if !Task.isCancelled {
                    // Eine andere, falsche Adresse: Meldung stehen lassen, auch wenn das alte Gerät noch antwortet.
                    resumesOnContact = endpoint == activeDevice?.endpoint
                    if denied { state = .localNetworkDenied; return }
                    state = .failed("Unter \(endpoint.display) antwortet kein Herbs. Prüfe Adresse und WLAN (2,4 GHz, selbes Netz).")
                }
                return
            }
            found = [device]
        } else {
            // 1. zuletzt benutzte Adresse (schnell), 2. Bonjour, 3. `hydro.local` aus API.md
            if let last = defaults.string(forKey: Key.lastEndpoint).flatMap(DeviceEndpoint.parse),
               let device = await services.probe(last, 2) {
                found = [device]
            }
            var hint: String?
            var denied = false
            if found.isEmpty && !Task.isCancelled {
                let result = await services.discover()
                found = result.devices
                hint = result.hint
                denied = result.localNetworkDenied
            }
            if found.isEmpty && !Task.isCancelled,
               let device = await services.probe(.defaultHost, 3) {
                found = [device]
            }
            if found.isEmpty {
                if !Task.isCancelled {
                    resumesOnContact = true
                    if denied { state = .localNetworkDenied; return }
                    state = .failed(hint ?? Self.notFoundText)
                }
                return
            }
        }
        guard !Task.isCancelled else { return }

        // Bei mehreren Treffern: genau ein bereits gekoppeltes Gerät wird ohne Rückfrage genommen.
        let paired = found.filter { tokens.token(for: $0.id) != nil }
        if found.count == 1 {
            use(found[0])
        } else if paired.count == 1 {
            use(paired[0])
        } else {
            state = .choose(found)
        }
    }

    /// Nutzer wählt eines von mehreren gefundenen Geräten.
    func select(_ device: FoundDevice) { use(device) }

    private func use(_ device: FoundDevice) {
        guard device.info.apiVersion == DeviceInfo.supportedApiVersion else {
            state = .failed("App und Herbs passen nicht zusammen. Aktualisiere bitte beide.")
            return
        }
        defaults.set(device.endpoint.display, forKey: Key.lastEndpoint)
        if tokens.token(for: device.id) != nil || !device.info.pairingRequired {
            activate(device)
        } else {
            state = .needsPairing(device)
        }
    }

    private func activate(_ device: FoundDevice) {
        let sameDevice = activeDevice?.id == device.id
        let unchanged = sameDevice && activeDevice?.endpoint == device.endpoint
        activeDevice = device
        state = .connected(device)
        pairError = nil
        disconnectedSince = nil
        guard !unchanged else { return }
        let client = services.makeClient(device.endpoint, tokens.token(for: device.id))
        app.replaceClient(client, cache: services.cache(device.id), sameDevice: sameDevice)
    }

    // MARK: Koppeln

    /// `POST /pair` mit der PIN vom Gerät. Die PIN wird nicht gespeichert, nur das Token (Schlüsselbund).
    func pair(pin: String) async {
        guard case .needsPairing(let device) = state, !isPairing else { return }
        let trimmed = pin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { pairError = "Bitte die PIN eingeben."; return }
        isPairing = true
        pairError = nil
        defer { isPairing = false }
        /// Wurde beim Warten ein anderes Gerät gewählt, gehört die Antwort nicht mehr auf den Bildschirm.
        func stillWanted() -> Bool { state == .needsPairing(device) }
        let begin = ContinuousClock.now
        do {
            let client = services.makeClient(device.endpoint, nil)
            let response = try await client.pair(pin: trimmed, clientName: Self.clientName)
            let saved = tokens.save(response.token, for: device.id)
            AppLog.note(.connection, saved ? "gekoppelt" : "gekoppelt, Schlüsselbund lehnt ab", since: begin)
            guard stillWanted() else { return }
            guard saved else {
                pairError = "Der Zugang konnte nicht gespeichert werden. Versuche es noch einmal."
                return
            }
            activate(device)
        } catch let error as DeviceError {
            AppLog.problem(.connection, "Kopplung gescheitert", error, since: begin)
            guard stillWanted() else { return }
            var text = error.germanMessage
            if error.code == "too_many_attempts", let wait = error.apiDetails?["retry_after_s"]?.int {
                text += " Nächster Versuch in \(wait) s."
            }
            pairError = text
        } catch {
            AppLog.problem(.connection, "Kopplung gescheitert", error, since: begin)
            guard stillWanted() else { return }
            pairError = DeviceError.transport(error.localizedDescription).germanMessage
        }
    }

    /// Widerruft das Token am Gerät (`DELETE /pair`, falls erreichbar) und löscht es lokal.
    func unpair() async {
        guard case .connected(let device) = state else { return }
        try? await app.client.unpair()
        tokens.delete(deviceId: device.id)
        AppLog.note(.connection, "Kopplung gelöst")
        guard activeDevice == device else { return }
        activeDevice = nil
        app.replaceClient(OfflineDeviceClient(), cache: nil)
        if device.info.pairingRequired { state = .needsPairing(device) } else { activate(device) }
    }

    private static var clientName: String {
        // Kein Gerätename des Nutzers: nur die Plattform.
        #if os(macOS)
        "HydroApp (Mac)"
        #else
        "HydroApp (iPhone/iPad)"
        #endif
    }

    // MARK: Überwachung

    /// Alle 5 s: abgelaufenes Token erkennen, und bei längerem Ausfall neu suchen (das Gerät kann nach
    /// einem Neustart eine andere IP-Adresse haben).
    func watchdogTick() {
        guard source == .device else { return }
        if case .connected(let device) = state, app.lastError?.code == "unauthorized", device.info.pairingRequired {
            tokens.delete(deviceId: device.id)
            activeDevice = nil
            app.replaceClient(OfflineDeviceClient(), cache: nil)
            state = .needsPairing(device)
            return
        }
        // Das bisherige Gerät antwortet wieder: „nicht gefunden“ stimmt nicht mehr.
        if resumesOnContact, let device = activeDevice, app.connection != .disconnected {
            switch state {
            case .failed, .localNetworkDenied:
                resumesOnContact = false
                state = .connected(device)
            default: break
            }
        }
        switch state {
        case .connected, .failed:
            if app.connection == .disconnected {
                let since = disconnectedSince ?? services.now()
                disconnectedSince = since
                if services.now().timeIntervalSince(since) > 20 {
                    disconnectedSince = nil
                    connect()
                }
            } else {
                disconnectedSince = nil
            }
        default:
            disconnectedSince = nil
        }
    }
}

extension ConnectionManager {
    /// Gibt es ein echtes Gerät, das man im Hintergrund fragen könnte?
    var canReadOnce: Bool { source == .device && defaults.string(forKey: Key.lastEndpoint) != nil }

    /// Einmal Zustand und Einstellungen holen, für das Widget im Hintergrund (C83). Nur lesend und ohne Suche; `AppState` und die laufende
    /// Verbindung bleiben unberührt. `nil`, wenn unter der letzten Adresse kein gekoppeltes Herbs lesbar antwortet.
    func readOnce() async -> (DeviceState, DeviceSettings)? {
        guard canReadOnce, let endpoint = defaults.string(forKey: Key.lastEndpoint).flatMap(DeviceEndpoint.parse),
              let device = await services.probe(endpoint, 3), device.info.apiVersion == DeviceInfo.supportedApiVersion else { return nil }
        let token = tokens.token(for: device.id)
        guard token != nil || !device.info.pairingRequired else { return nil }
        let client = services.makeClient(device.endpoint, token)
        guard let state = try? await client.state() else { return nil }
        // Ohne Grenzwerte ließe sich der Zustand nicht bewerten: notfalls die letzten bekannten.
        let fresh = try? await client.settings()
        guard let settings = fresh ?? services.cache(device.id)?.load() else { return nil }
        // Inzwischen abgemeldet oder umgestellt: Der Stand gehört nicht mehr hierher.
        guard !Task.isCancelled, source == .device, device.info.pairingRequired == false || tokens.token(for: device.id) != nil else { return nil }
        return (state, settings)
    }
}

extension DeviceError {
    /// `details` eines API-Fehlers (z. B. `retry_after_s`).
    var apiDetails: [String: JSONValue]? {
        if case .api(_, let body) = self { body.error.details } else { nil }
    }
}
