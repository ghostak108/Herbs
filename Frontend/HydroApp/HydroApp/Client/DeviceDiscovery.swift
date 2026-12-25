import Foundation
import Network
import Synchronization

/// Ein Gerät, das auf `GET /info` geantwortet hat.
nonisolated struct FoundDevice: Sendable, Equatable, Identifiable {
    let endpoint: DeviceEndpoint
    let info: DeviceInfo
    var id: String { info.deviceId }
}

nonisolated struct DiscoveryResult: Sendable {
    var devices: [FoundDevice]
    /// Hinweis für den Nutzer, wenn nichts gefunden wurde und der Grund bekannt ist.
    var hint: String?
    /// iOS meldet: Zugriff auf das lokale Netzwerk verweigert (R2). Nur gesetzt, wenn kein Gerät gefunden wurde.
    var localNetworkDenied = false
}

/// Bonjour-Suche (`_http._tcp`, API.md Abschnitt 1).
///
/// Im Netz melden sich viele Geräte als `_http._tcp` (Drucker, Router). Deshalb gilt ein Treffer erst, wenn
/// `GET /api/v1/info` ein gültiges `DeviceInfo` liefert. Die Adresse wird per `NWConnection` zu einer IPv4
/// aufgelöst und nicht über `hydro.local`, weil der Namensdienst im Netz blockiert sein kann, Bonjour-Browsing
/// aber trotzdem geht (oder umgekehrt).
nonisolated enum DeviceDiscovery {
    /// Sucht `timeout` Sekunden lang und prüft alle Treffer.
    static func discover(timeout: TimeInterval = 4) async -> DiscoveryResult {
        let box = BrowseBox()
        let browser = NWBrowser(for: .bonjour(type: "_http._tcp", domain: nil), using: .tcp)
        browser.stateUpdateHandler = { state in
            switch state {
            case .waiting(let error), .failed(let error):
                box.setBlocked(true)
                if LocalNetworkRules.isDenied(error: error) { box.setDenied(true) }
            case .ready: box.setBlocked(false); box.setDenied(false)
            default: break
            }
        }
        browser.browseResultsChangedHandler = { results, _ in box.setResults(results) }
        browser.start(queue: .global(qos: .userInitiated))
        try? await Task.sleep(for: .seconds(timeout))
        browser.cancel()

        let services = box.results
        var found: [FoundDevice] = []
        await withTaskGroup(of: FoundDevice?.self) { group in
            for service in services {
                group.addTask {
                    guard let endpoint = await resolve(service.endpoint, onDenied: { box.setDenied(true) }) else { return nil }
                    return await probe(endpoint)
                }
            }
            for await device in group { if let device { found.append(device) } }
        }

        // Ein Gerät kann über mehrere Dienste erscheinen: je `device_id` nur einmal.
        var unique: [String: FoundDevice] = [:]
        for device in found { unique[device.id] = device }
        let devices = unique.values.sorted { $0.info.deviceName < $1.info.deviceName }

        let denied = LocalNetworkRules.shouldShowDenied(signalSeen: box.denied, devicesFound: devices.count)
        var hint: String?
        if devices.isEmpty && box.blocked {
            hint = "Die automatische Suche klappt in diesem WLAN gerade nicht. Trage die Adresse deines Herbs von Hand ein."
        }
        return DiscoveryResult(devices: devices, hint: hint, localNetworkDenied: denied)
    }

    /// `GET /info` (kurze Wartezeit). `nil`, wenn dort kein Hydro-Gerät antwortet.
    static func probe(_ endpoint: DeviceEndpoint, timeout: TimeInterval = 3) async -> FoundDevice? {
        let client = ESP32Client(endpoint: endpoint, requestTimeout: timeout)
        guard let info = try? await client.info() else { return nil }
        return FoundDevice(endpoint: endpoint, info: info)
    }

    /// Meldet iOS für genau diese Adresse „Lokales Netzwerk verweigert“? `URLSession` sagt nur „nicht erreichbar“,
    /// den Grund kennt erst `NWConnection`. Nur fragen, wenn `probe` schon gescheitert ist.
    static func isDenied(_ endpoint: DeviceEndpoint) async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: endpoint.port)) else { return false }
        let box = BrowseBox()
        let reached = await resolve(.hostPort(host: NWEndpoint.Host(endpoint.host), port: port), timeout: 2,
                                    onDenied: { box.setDenied(true) })
        return LocalNetworkRules.shouldShowDenied(signalSeen: box.denied, devicesFound: reached == nil ? 0 : 1)
    }

    /// Löst einen Bonjour-Dienst zu IPv4 und Port auf.
    static func resolve(_ service: NWEndpoint, timeout: TimeInterval = 5,
                        onDenied: @escaping @Sendable () -> Void = {}) async -> DeviceEndpoint? {
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: service, using: parameters)
        let once = Once()
        return await withCheckedContinuation { (continuation: CheckedContinuation<DeviceEndpoint?, Never>) in
            @Sendable func finish(_ value: DeviceEndpoint?) {
                if once.first() {
                    connection.cancel()
                    continuation.resume(returning: value)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint,
                       let address = Self.hostString(host) {
                        finish(DeviceEndpoint(host: address, port: Int(port.rawValue)))
                    } else {
                        finish(nil)
                    }
                case .failed(let error):
                    if LocalNetworkRules.isDenied(error: error) { onDenied() }
                    finish(nil)
                case .waiting(let error):
                    // Kann auch die Rückfrage zum lokalen Netzwerk sein: bis zum Timeout warten, Sperre aber merken.
                    if LocalNetworkRules.isDenied(error: error, pathReason: connection.currentPath?.unsatisfiedReason) { onDenied() }
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(nil) }
        }
    }

    /// Nur IPv4 oder Name; ein Zonenanhang (`%en0`) wird abgeschnitten.
    private static func hostString(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address): return "\(address)".split(separator: "%").first.map(String.init)
        case .name(let name, _): return name
        default: return nil
        }
    }
}

private nonisolated final class BrowseBox: Sendable {
    private struct State {
        var found: Set<NWBrowser.Result> = []
        var isBlocked = false
        var isDenied = false
    }
    private let state = Mutex(State())

    func setResults(_ value: Set<NWBrowser.Result>) { state.withLock { $0.found = value } }
    func setBlocked(_ value: Bool) { state.withLock { $0.isBlocked = value } }
    func setDenied(_ value: Bool) { state.withLock { $0.isDenied = value } }
    var denied: Bool { state.withLock { $0.isDenied } }
    var results: Set<NWBrowser.Result> { state.withLock { $0.found } }
    var blocked: Bool { state.withLock { $0.isBlocked } }
}

/// Stellt sicher, dass eine Fortsetzung nur einmal läuft.
private nonisolated final class Once: Sendable {
    private let done = Mutex(false)
    func first() -> Bool {
        done.withLock { done in
            defer { done = true }
            return !done
        }
    }
}
