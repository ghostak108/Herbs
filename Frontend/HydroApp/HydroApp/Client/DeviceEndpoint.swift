import Foundation

/// Adresse eines Geräts im lokalen Netz (Host + Port, HTTP ohne TLS, API.md Abschnitt 1).
nonisolated struct DeviceEndpoint: Sendable, Hashable {
    var host: String
    var port: Int = 80

    /// Name aus API.md Abschnitt 1, wenn Bonjour nichts findet.
    static let defaultHost = DeviceEndpoint(host: "hydro.local")

    /// Kurzform für Anzeige und Speicherung (`192.168.1.42` oder `192.168.1.42:8080`).
    var display: String { port == 80 ? host : "\(host):\(port)" }

    func httpURL(path: String, query: [URLQueryItem] = []) -> URL {
        var c = URLComponents()
        c.scheme = "http"
        c.host = host
        if port != 80 { c.port = port }
        c.path = path
        if !query.isEmpty { c.queryItems = query }
        return c.url ?? URL(string: "http://\(host)")!
    }

    var webSocketURL: URL {
        var c = URLComponents()
        c.scheme = "ws"
        c.host = host
        if port != 80 { c.port = port }
        c.path = "/ws"
        return c.url ?? URL(string: "ws://\(host)/ws")!
    }

    /// Liest eine vom Nutzer getippte Adresse: `192.168.1.42`, `hydro.local`, `192.168.1.42:8080`,
    /// auch mit `http://` davor oder `/` dahinter. Ungültiges (leer, Leerzeichen, IPv6) ergibt `nil`.
    static func parse(_ input: String) -> DeviceEndpoint? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["http://", "ws://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if let slash = text.firstIndex(of: "/") { text = String(text[..<slash]) }
        guard !text.isEmpty else { return nil }

        var host = text
        var port = 80
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        if parts.count == 2 {
            guard let value = Int(parts[1]), (1...65_535).contains(value) else { return nil }
            host = String(parts[0])
            port = value
        } else if parts.count > 2 {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard !host.isEmpty, !host.hasPrefix("."), !host.hasPrefix("-"),
              host.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return DeviceEndpoint(host: host, port: port)
    }
}
