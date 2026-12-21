import Foundation
import Observation

/// Verbindungsstatus fürs Dashboard (API.md Abschnitt 7).
enum ConnectionStatus: Sendable {
    case live
    case restOnly
    case disconnected

    var title: String {
        switch self {
        case .live: "live"
        case .restOnly: "nur REST"
        case .disconnected: "getrennt"
        }
    }
}

/// Zentraler Zustand der App. Spricht das Gerät ausschließlich über `DeviceClient` an.
@MainActor
@Observable
final class AppState {
    private(set) var client: any DeviceClient

    var selection: AppSection = .dashboard
    /// Einrichtung (N3) erneut öffnen, z. B. aus den Einstellungen. `ContentView` zeigt sie und setzt es zurück.
    var showSetup = false
    private(set) var connection: ConnectionStatus = .disconnected
    private(set) var deviceInfo: DeviceInfo?
    private(set) var state: DeviceState?
    private(set) var settings: DeviceSettings?
    /// `true`, solange `settings` nur aus dem lokalen Zwischenspeicher stammt (noch nicht vom Gerät bestätigt).
    private(set) var settingsFromCache = false
    /// Neueste zuerst, höchstens `maxRecentEvents`.
    private(set) var recentEvents: [DeviceEvent] = []
    private(set) var lastError: DeviceError?
    /// Wann zuletzt ein Zustand vom Gerät ankam (REST oder Live): Grundlage für „Stand vor X Min“.
    private(set) var lastDataAt: Date?

    private let maxRecentEvents = 100
    private var cache: SettingsCache?
    /// Zählt Gerätewechsel hoch: späte Antworten des alten Geräts werden verworfen.
    private var generation = 0
    private var liveTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?

    /// `cache`: lokaler Zwischenspeicher der Einstellungen (in Tests `nil`).
    init(client: any DeviceClient, cache: SettingsCache? = nil) {
        self.client = client
        self.cache = cache
        loadFromCache()
    }

    private func loadFromCache() {
        if let cached = cache?.load() {
            settings = cached
            settingsFromCache = true
        }
    }

    /// Wechselt das Gerät (Mock ↔ echtes Gerät, anderes Gerät): stoppt den Live-Kanal, verwirft alle Werte
    /// des alten Geräts, lädt den Zwischenspeicher des neuen und startet neu.
    func replaceClient(_ newClient: any DeviceClient, cache newCache: SettingsCache?) {
        stop()
        generation += 1
        client = newClient
        cache = newCache
        connection = .disconnected
        deviceInfo = nil
        state = nil
        lastDataAt = nil
        settings = nil
        settingsFromCache = false
        recentEvents = []
        lastError = nil
        loadFromCache()
        start()
    }

    // MARK: Lebenszyklus

    /// Startet Live-Kanal und REST-Rückfall. Mehrfacher Aufruf ist harmlos.
    func start() {
        guard liveTask == nil else { return }
        liveTask = Task { [weak self] in
            guard let self else { return }
            await self.loadInitialData()
            for await update in self.client.liveUpdates() {
                self.handle(update)
            }
        }
        // Rückfall: solange der Live-Kanal nicht steht, alle 5 s per REST nachsehen.
        fallbackTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.connection != .live else { continue }
                await self.refreshState()
            }
        }
    }

    func stop() {
        liveTask?.cancel()
        fallbackTask?.cancel()
        liveTask = nil
        fallbackTask = nil
    }

    /// App geht in den Hintergrund: Live-Kanal und Rückfall sauber beenden (iOS beendet sie sonst ohnehin
    /// irgendwann und meldet es verspätet). Werte und Gerät bleiben erhalten. Es wird nichts nachgeholt.
    func suspend() { stop() }

    /// App wird wieder aktiv: sofort neu verbinden. Der Live-Kanal startet mit frischer Wartezeit
    /// (`ReconnectPolicy` beginnt bei 0), der Zustand wird einmal per REST nachgeladen (`loadInitialData`).
    /// Gleich bleibende Kopplung: derselbe Client, kein Steuerbefehl wird erneut gesendet.
    func resume() {
        guard liveTask == nil else { return }
        if connection == .live { connection = .restOnly }
        start()
    }

    // MARK: Laden

    func loadInitialData() async {
        let gen = generation
        do {
            let info = try await client.info()
            guard gen == generation else { return }
            deviceInfo = info
            await reloadSettings()
            await refreshState()
            let now = Date()
            let events = try await client.events(from: now.addingTimeInterval(-7 * 86_400), to: now.addingTimeInterval(60), limit: maxRecentEvents)
            guard gen == generation else { return }
            recentEvents = events
        } catch let error as DeviceError {
            lastError = error
        } catch {
            lastError = .transport(error.localizedDescription)
        }
    }

    /// Holt den Zustand per REST (Rückfall, wenn der Live-Kanal fehlt).
    func refreshState() async {
        let gen = generation
        do {
            let fresh = try await client.state()
            guard gen == generation else { return }
            state = fresh
            lastDataAt = Date()
            lastError = nil
            if connection == .disconnected { connection = .restOnly }
        } catch let error as DeviceError {
            lastError = error
            connection = .disconnected
        } catch {
            lastError = .transport(error.localizedDescription)
            connection = .disconnected
        }
    }

    func reloadSettings() async {
        let gen = generation
        do {
            let fresh = try await client.settings()
            guard gen == generation else { return }
            adoptSettings(fresh)
        } catch let error as DeviceError {
            lastError = error
        } catch {
            lastError = .transport(error.localizedDescription)
        }
    }

    /// Übernimmt einen vom Gerät bestätigten Einstellungsstand (nach `GET`, `PUT` oder `rev_conflict`)
    /// und schreibt ihn in den lokalen Zwischenspeicher.
    func adoptSettings(_ newSettings: DeviceSettings) {
        settings = newSettings
        settingsFromCache = false
        cache?.save(newSettings)
    }

    // MARK: Live-Meldungen

    private func handle(_ update: LiveUpdate) {
        switch update {
        case .connected:
            connection = .live
            // API.md Abschnitt 7: nach jedem (Wieder-)Verbinden einmal abgleichen.
            Task { await syncSettingsAfterConnect() }
        case .disconnected:
            // Ob REST noch geht, entscheidet der Rückfall (`restOnly` oder `disconnected`).
            if connection == .live { connection = .restOnly }
        case .state(let newState):
            state = newState
            lastDataAt = Date()
            connection = .live
        case .event(let event):
            recentEvents.insert(event, at: 0)
            if recentEvents.count > maxRecentEvents { recentEvents.removeLast(recentEvents.count - maxRecentEvents) }
            if event.type == "settings_changed" {
                // Eigene Änderungen kommen als Ereignis mit bereits bekannter Revision zurück: dann nichts laden.
                if event.data["settings_rev"]?.int != settings?.settingsRev {
                    Task { await reloadSettings() }
                }
            }
        }
    }

    /// Holt die Einstellungen nach dem Verbinden und übernimmt sie nur, wenn `settings_rev` abweicht
    /// oder der Stand bisher nur aus dem Zwischenspeicher stammt.
    private func syncSettingsAfterConnect() async {
        let gen = generation
        guard let fresh = try? await client.settings(), gen == generation else { return }
        if settingsFromCache || settings?.settingsRev != fresh.settingsRev {
            adoptSettings(fresh)
        }
    }
}
