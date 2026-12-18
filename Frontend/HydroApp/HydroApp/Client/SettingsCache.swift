import Foundation

/// Lokale Kopie der Geräteeinstellungen (JSON-Datei), damit die App sie auch ohne Verbindung anzeigt.
/// Das Gerät bleibt die maßgebliche Quelle (API.md Abschnitt 8): die Kopie ist nur ein Zwischenspeicher
/// und enthält keine Geheimnisse (Token und PIN kommen in Phase 7 in den Schlüsselbund).
nonisolated struct SettingsCache: Sendable {
    let url: URL

    init(url: URL) { self.url = url }

    /// `Application Support/HydroApp/settings-cache.json` (im Sandbox-Container der App).
    static var standard: SettingsCache? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        return SettingsCache(url: base.appendingPathComponent("HydroApp", isDirectory: true)
            .appendingPathComponent("settings-cache.json"))
    }

    /// Eigene Datei je Gerät (`settings-cache-<device_id>.json`), damit Einstellungen eines anderen Geräts
    /// nie als Zwischenspeicher erscheinen.
    static func forDevice(_ deviceId: String) -> SettingsCache? {
        guard let base = standard?.url.deletingLastPathComponent() else { return nil }
        let safe = String(deviceId.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "-" ? Character($0) : "_" })
        return SettingsCache(url: base.appendingPathComponent("settings-cache-\(safe).json"))
    }

    func load() -> DeviceSettings? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? APICoding.decoder().decode(DeviceSettings.self, from: data)
    }

    /// Fehler beim Schreiben sind unkritisch (der Zwischenspeicher ist nur Komfort) und werden ignoriert.
    func save(_ settings: DeviceSettings) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try APICoding.encoder().encode(settings).write(to: url, options: .atomic)
        } catch {}
    }
}
