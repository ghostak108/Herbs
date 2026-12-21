import Foundation
import Observation

/// Welches Gerät die App benutzt (`@AppStorage("deviceSource")`).
enum DeviceSource: String, CaseIterable, Identifiable {
    case mock, device

    var id: Self { self }

    var title: String {
        switch self {
        case .mock: "Simuliertes Gerät"
        case .device: "Echtes Gerät"
        }
    }
}

/// Wie weit die Verbindung zum echten Gerät ist (für die Anzeige in den Einstellungen).
enum LinkState: Equatable {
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
}

/// Wählt zwischen Mock und echtem Gerät, findet das Gerät (Bonjour oder manuelle Adresse), koppelt es
/// (PIN → Token im Schlüsselbund) und setzt den passenden `DeviceClient` in den `AppState`.
@MainActor
@Observable
final class ConnectionManager {
    private(set) var state: LinkState = .mock
    /// Fehlermeldung der letzten Kopplung (leer, wenn alles gut).
    private(set) var pairError: String?
    private(set) var isPairing = false

    private let app: AppState
    private let tokens: TokenStore
    private let defaults: UserDefaults
    private var connectTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var activeDevice: FoundDevice?
    private var disconnectedSince: Date?

    /// Standardtext, wenn nichts gefunden wurde (die Einrichtung zeigt dann nur ihre Prüfliste).
    static let notFoundText = "Kein Hydro-Gerät gefunden. Ist es eingeschaltet und im selben 2,4-GHz-WLAN? Sonst die Adresse manuell eintragen."

    private enum Key {
        static let source = "deviceSource"
        static let mode = "connectionMode"
        static let manualHost = "manualHost"
        static let lastEndpoint = "lastDeviceEndpoint"
        /// Nur Debug: simuliert „gesperrt“, weil der Simulator Local Network Privacy nicht kennt.
        static let debugDenied = "debugLocalNetworkDenied"
    }

    init(app: AppState, tokens: TokenStore = TokenStore(), defaults: UserDefaults = .standard) {
        self.app = app
        self.tokens = tokens
        self.defaults = defaults
    }

    private var source: DeviceSource {
        DeviceSource(rawValue: defaults.string(forKey: Key.source) ?? "") ?? .mock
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
        switch source {
        case .mock:
            state = .mock
            app.replaceClient(MockDeviceClient(autoDosingDemo: true), cache: nil)
        case .device:
            app.replaceClient(OfflineDeviceClient(), cache: nil)
            connect()
        }
    }

    /// (Neu) suchen und verbinden, z. B. nach Änderung der Adresse oder per Knopf.
    func connect() {
        guard source == .device else { return }
        connectTask?.cancel()
        state = .searching
        connectTask = Task { await performConnect() }
    }

    /// Aus der Hinweiskarte: auf „Manuelle Adresse“ umstellen, ohne zu suchen (die Adresse fehlt noch).
    func preferManualAddress() {
        defaults.set(ConnectionMode.manual.rawValue, forKey: Key.mode)
    }

    /// Zurück aus den iOS-Einstellungen: nur bei „gesperrt“ neu versuchen (sonst läuft die Verbindung weiter).
    func retryIfDenied() {
        if case .localNetworkDenied = state { connect() }
    }

    // MARK: Suchen

    private func performConnect() async {
        state = .searching
        var found: [FoundDevice] = []

        if mode == .manual {
            let text = defaults.string(forKey: Key.manualHost) ?? ""
            guard let endpoint = DeviceEndpoint.parse(text) else {
                state = .failed("Bitte eine gültige Adresse eintragen, z. B. 192.168.1.42 oder hydro.local.")
                return
            }
            guard let device = await DeviceDiscovery.probe(endpoint) else {
                if !Task.isCancelled {
                    state = .failed("Unter \(endpoint.display) antwortet kein Hydro-Gerät. Prüfe Adresse und WLAN (2,4 GHz, selbes Netz).")
                }
                return
            }
            found = [device]
        } else {
            #if DEBUG
            if defaults.bool(forKey: Key.debugDenied) { state = .localNetworkDenied; return }
            #endif
            // 1. zuletzt benutzte Adresse (schnell), 2. Bonjour, 3. `hydro.local` aus API.md
            if let last = defaults.string(forKey: Key.lastEndpoint).flatMap(DeviceEndpoint.parse),
               let device = await DeviceDiscovery.probe(last, timeout: 2) {
                found = [device]
            }
            var hint: String?
            var denied = false
            if found.isEmpty && !Task.isCancelled {
                let result = await DeviceDiscovery.discover()
                found = result.devices
                hint = result.hint
                denied = result.localNetworkDenied
            }
            if found.isEmpty && !Task.isCancelled,
               let device = await DeviceDiscovery.probe(.defaultHost, timeout: 3) {
                found = [device]
            }
            if found.isEmpty {
                if !Task.isCancelled {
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
            state = .failed("Das Gerät spricht API-Version \(device.info.apiVersion), diese App kennt Version \(DeviceInfo.supportedApiVersion). App oder Firmware aktualisieren.")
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
        let unchanged = activeDevice?.endpoint == device.endpoint && activeDevice?.id == device.id
        activeDevice = device
        state = .connected(device)
        pairError = nil
        disconnectedSince = nil
        guard !unchanged else { return }
        let token = tokens.token(for: device.id)
        let client = ESP32Client(endpoint: device.endpoint, tokenProvider: { token })
        app.replaceClient(client, cache: SettingsCache.forDevice(device.id))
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
        do {
            let client = ESP32Client(endpoint: device.endpoint)
            let response = try await client.pair(pin: trimmed, clientName: Self.clientName)
            guard tokens.save(response.token, for: device.id) else {
                pairError = "Das Token konnte nicht im Schlüsselbund gespeichert werden."
                return
            }
            activate(device)
        } catch let error as DeviceError {
            var text = error.germanMessage
            if error.code == "too_many_attempts", let wait = error.apiDetails?["retry_after_s"]?.int {
                text += " Nächster Versuch in \(wait) s."
            }
            pairError = text
        } catch {
            pairError = DeviceError.transport(error.localizedDescription).germanMessage
        }
    }

    /// Widerruft das Token am Gerät (`DELETE /pair`, falls erreichbar) und löscht es lokal.
    func unpair() async {
        guard case .connected(let device) = state else { return }
        try? await app.client.unpair()
        tokens.delete(deviceId: device.id)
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
    private func watchdogTick() {
        guard source == .device else { return }
        if case .connected(let device) = state, app.lastError?.code == "unauthorized", device.info.pairingRequired {
            tokens.delete(deviceId: device.id)
            activeDevice = nil
            app.replaceClient(OfflineDeviceClient(), cache: nil)
            state = .needsPairing(device)
            return
        }
        switch state {
        case .connected, .failed:
            if app.connection == .disconnected {
                let since = disconnectedSince ?? Date()
                disconnectedSince = since
                if Date().timeIntervalSince(since) > 20 {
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

extension DeviceError {
    /// `details` eines API-Fehlers (z. B. `retry_after_s`).
    var apiDetails: [String: JSONValue]? {
        if case .api(_, let body) = self { body.error.details } else { nil }
    }
}
