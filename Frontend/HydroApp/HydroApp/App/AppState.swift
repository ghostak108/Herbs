import Foundation
import Observation

/// Verbindungsstatus fürs Dashboard (API.md Abschnitt 7).
enum ConnectionStatus: Sendable {
    case live
    case restOnly
    /// Das Gerät antwortet, aber sein Zustand ist nicht lesbar oder bleibt aus. Eigener Fall statt `disconnected`:
    /// Neu suchen (`ConnectionManager`) hilft nicht, das Gerät ist ja da.
    case faulty
    case disconnected

    var title: String {
        switch self {
        case .live: "live"
        case .restOnly: "nur REST"
        case .faulty: "gestört"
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

    /// Der letzte Zustand ist älter als `staleAfter`.
    private(set) var isOutdated = false
    /// Nach der Rückkehr aus dem Hintergrund, bis die erste Abfrage beantwortet ist.
    private var isUpdating = false

    /// Einzige Antwort auf „Sind die Daten frisch?“ (Start, Dashboard, Verbindungsanzeige).
    var dataStatus: DataStatus {
        if isUpdating { return .updating }
        switch connection {
        case .disconnected: return .offline
        case .faulty: return .faulty
        case .live, .restOnly: return isOutdated ? .outdated : .current
        }
    }

    /// Alle Werte sind erfunden. Hängt am laufenden Client, nicht an der gespeicherten Auswahl.
    var isSimulated: Bool { client is MockDeviceClient }

    private let maxRecentEvents = 100
    private var cache: SettingsCache?
    private let fallbackInterval: Duration
    /// Ab diesem Alter gelten Werte als veraltet: 10 s Stille bis zum Abbruch (API.md Abschnitt 7) plus
    /// ein REST-Takt von 5 s. Gerechnet, nicht am Gerät gemessen.
    private let staleAfter: TimeInterval
    /// So viele unlesbare Zustände in Folge beenden „live“ (bei einem Zustand alle 2 s etwa 6 s).
    private static let maxUnreadable = 3
    private var unreadableInARow = 0
    /// Was noch vom Gerät geholt werden muss. Jeder Teil lädt für sich: Scheitert einer, kommen die anderen trotzdem.
    private var missing: Set<Part> = []
    private enum Part: CaseIterable { case info, settings, events }
    /// `generation`, für die gerade nachgeladen wird (verhindert doppelte Abfragen).
    private var catchingUp: Int?
    /// Zählt Gerätewechsel hoch: späte Antworten des alten Geräts werden verworfen.
    private var generation = 0
    /// Wie `generation`, zählt aber nur echte Gerätewechsel, nicht eine neue Adresse desselben Geräts.
    /// Entwürfe und Schreibvorgänge merken sich den Wert und verwerfen sich, wenn er sich geändert hat.
    private(set) var deviceEpoch = 0
    private var liveTask: Task<Void, Never>?
    private var fallbackTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?

    /// `cache`: lokaler Zwischenspeicher der Einstellungen (in Tests `nil`).
    /// `fallbackInterval`: Abstand des REST-Rückfalls, `staleAfter`: Höchstalter der Werte (beide in Tests kürzer).
    init(client: any DeviceClient, cache: SettingsCache? = nil, fallbackInterval: Duration = .seconds(5), staleAfter: TimeInterval = 15) {
        self.client = client
        self.cache = cache
        self.fallbackInterval = fallbackInterval
        self.staleAfter = staleAfter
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
    /// `sameDevice`: nur die Adresse ist neu (z. B. nach einem Neustart); ein offener Entwurf bleibt dann gültig.
    func replaceClient(_ newClient: any DeviceClient, cache newCache: SettingsCache?, sameDevice: Bool = false) {
        stop()
        generation += 1
        if !sameDevice { deviceEpoch += 1 }
        client = newClient
        cache = newCache
        connection = .disconnected
        deviceInfo = nil
        state = nil
        lastDataAt = nil
        isOutdated = false
        isUpdating = false
        unreadableInARow = 0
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
            // `stop()` bricht ab, wartet aber nicht: Ab hier könnte `client` schon das nächste Gerät sein.
            guard !Task.isCancelled else { return }
            for await update in self.client.liveUpdates() {
                guard !Task.isCancelled else { return }   // lag beim Abbruch noch bereit
                self.handle(update)
            }
        }
        // Rückfall: solange der Live-Kanal nicht steht, alle 5 s per REST nachsehen.
        fallbackTask = Task { [weak self, fallbackInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: fallbackInterval)
                guard !Task.isCancelled else { return }   // ein Abbruch beendet auch die Pause sofort
                guard let self else { return }
                if self.connection != .live { await self.refreshState() }
                // Was beim ersten Mal scheiterte, wird nachgeholt, sobald das Gerät wieder antwortet.
                if !Task.isCancelled, self.connection != .disconnected { await self.catchUp() }
            }
        }
    }

    func stop() {
        liveTask?.cancel()
        fallbackTask?.cancel()
        expiryTask?.cancel()
        liveTask = nil
        fallbackTask = nil
        expiryTask = nil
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
        // Im Hintergrund lief keine Frist. Kurz weg gewesen: Die Werte sind noch frisch, nichts flackert.
        if let last = lastDataAt {
            let age = Date().timeIntervalSince(last)
            if (0..<staleAfter).contains(age), !isOutdated {
                scheduleExpiry(after: staleAfter - age)
            } else {
                isOutdated = true
                isUpdating = true
            }
        }
        start()
    }

    // MARK: Laden

    /// Zustand zuerst (das Wichtigste), dann der Rest. Antwortet das Gerät gar nicht, wartet der Rest auf die Verbindung,
    /// statt den Start des Live-Kanals mit weiteren Wartezeiten aufzuhalten.
    func loadInitialData() async {
        let gen = generation
        missing = Set(Part.allCases)
        await refreshState()
        guard gen == generation, !Task.isCancelled, connection != .disconnected else { return }
        await catchUp()
    }

    /// Holt nach, was noch fehlt (`missing`): Info, Einstellungen, Ereignisse, jedes unabhängig vom anderen.
    /// Nur lesende Abfragen. Ist nichts offen, passiert nichts.
    private func catchUp() async {
        let gen = generation
        guard catchingUp != gen else { return }
        catchingUp = gen
        defer { if catchingUp == gen { catchingUp = nil } }
        for part in Part.allCases where missing.contains(part) {
            missing.remove(part)   // vorher: Kommt währenddessen ein neuer Bedarf dazu, bleibt er stehen
            do {
                try await load(part, gen)
                guard gen == generation else { return }
            } catch {
                guard gen == generation else { return }
                missing.insert(part)
                guard report(error, from: gen), lastError?.gotResponse == true else { return }
            }
        }
    }

    private func load(_ part: Part, _ gen: Int) async throws {
        switch part {
        case .info:
            let info = try await client.info()
            if gen == generation { deviceInfo = info }
        case .settings:
            let fresh = try await client.settings()
            guard gen == generation else { return }
            // Nur bei echter Abweichung übernehmen.
            if settingsFromCache || settings?.settingsRev != fresh.settingsRev { adoptSettings(fresh) }
        case .events:
            let now = Date()
            let loaded = try await client.events(from: now.addingTimeInterval(-7 * 86_400), to: now.addingTimeInterval(60), limit: maxRecentEvents)
            if gen == generation { recentEvents = DeviceEvent.merged(recentEvents, with: loaded, limit: maxRecentEvents) }
        }
    }

    /// Holt den Zustand per REST (Rückfall, wenn der Live-Kanal fehlt). Entscheidet auch, ob „gestört“ oder „getrennt“ gilt.
    func refreshState() async {
        let gen = generation
        do {
            let fresh = try await client.state()
            guard gen == generation else { return }
            accept(fresh)
            if connection != .live { connection = .restOnly }
        } catch {
            guard report(error, from: gen), connection != .live else { return }
            let reachable = await isSameDevice(behind: lastError)
            guard gen == generation, !Task.isCancelled, connection != .live else { return }
            isUpdating = false
            missing.insert(.events)
            connection = reachable ? .faulty : .disconnected
        }
    }

    /// Antwortet hinter einer unbrauchbaren Antwort wirklich unser Gerät? Nach einem Adresswechsel kann dort etwas ganz
    /// anderes stehen (z. B. ein Drucker mit Webseite): Dann muss „getrennt“ gelten, damit die App neu sucht.
    private func isSameDevice(behind error: DeviceError?) async -> Bool {
        guard let error, error.gotResponse, error.status != 401 else { return false }
        guard let info = try? await client.info() else { return false }
        return deviceInfo == nil || deviceInfo?.deviceId == info.deviceId
    }

    /// Übernimmt einen lesbaren Zustand (REST oder Live) und startet die Frist, nach der er als veraltet gilt.
    private func accept(_ fresh: DeviceState) {
        state = fresh
        lastDataAt = Date()
        lastError = nil
        isOutdated = false
        isUpdating = false
        scheduleExpiry(after: staleAfter)
    }

    private func scheduleExpiry(after seconds: TimeInterval) {
        expiryTask?.cancel()
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.isOutdated = true
            // Der Kanal steht, bringt aber keinen Zustand mehr: nicht länger „live“, REST klärt den Rest.
            if self.connection == .live { self.loseLive(because: nil) }
        }
    }

    /// Von „live“ auf „gestört“; die REST-Abfrage danach macht daraus „nur REST“, wenn sie lesbare Werte bringt.
    private func loseLive(because error: DeviceError?) {
        connection = .faulty
        lastError = error
        Task { await refreshState() }
    }

    /// Merkt sich einen Gerätefehler. `false`, wenn er nicht zählt: Antwort eines früheren Geräts oder Abbruch durch die
    /// App selbst (Hintergrund, Gerätewechsel), der nichts über das Gerät sagt.
    @discardableResult
    private func report(_ error: Error, from gen: Int) -> Bool {
        guard gen == generation, !(error is CancellationError) else { return false }
        lastError = error as? DeviceError ?? .transport(error.localizedDescription)
        return true
    }

    func reloadSettings() async {
        let gen = generation
        do {
            let fresh = try await client.settings()
            guard gen == generation else { return }
            adoptSettings(fresh)
        } catch {
            report(error, from: gen)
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
            // Der Gruß allein sagt nichts über die Werte: „live“ nur, wenn sie frisch und zuletzt lesbar waren.
            // Sonst entscheidet der erste Zustand, der alle 2 s kommt.
            if dataStatus == .current, unreadableInARow == 0 { connection = .live }
            // API.md Abschnitt 7: nach jedem (Wieder-)Verbinden abgleichen, dazu verpasste Ereignisse holen.
            missing.formUnion([.settings, .events])
            Task { await catchUp() }
        case .disconnected:
            // Ob REST noch geht, entscheidet der Rückfall (`restOnly` oder `disconnected`).
            if connection == .live { connection = .restOnly }
        case .state(let newState):
            accept(newState)
            unreadableInARow = 0
            connection = .live
        case .unreadableState(let error):
            unreadableInARow += 1
            if unreadableInARow >= Self.maxUnreadable, connection == .live { loseLive(because: error) }
        case .event(let event):
            recentEvents = DeviceEvent.merged(recentEvents, with: [event], limit: maxRecentEvents)
            if event.type == "settings_changed" {
                // Eigene Änderungen kommen als Ereignis mit bereits bekannter Revision zurück: dann nichts laden.
                if event.data["settings_rev"]?.int != settings?.settingsRev {
                    Task { await reloadSettings() }
                }
            }
        }
    }
}
