import SwiftUI

extension StatusHeader.Status {
    /// Verbindung für die Gerätekarte der Einstellungen. Grün nur mit frischen Werten (`DataStatus.current`), nie beim simulierten Gerät.
    static func device(_ link: LinkState?, data: DataStatus, fertilizer: String?) -> Self {
        let rest = fertilizer.map { " · \($0)" } ?? ""
        return switch link {
        case .connected where data == .current: .init(level: .good, word: "Verbunden", rest: rest)
        case .connected where data == .updating: .init(level: .neutral, word: "Wird aktualisiert", rest: rest)
        case .connected where data == .offline: .init(level: .notice, word: "Nicht verbunden", rest: rest)
        case .connected: .init(level: .notice, word: "Werte nicht aktuell", rest: rest)
        case .mock: .init(level: .neutral, word: "Simuliert", rest: rest)
        case .searching: .init(level: .neutral, word: "Suche …")
        case .choose, .needsPairing: .init(level: .notice, word: "Einrichtung offen")
        case .notSetUp: .init(level: .neutral, word: "Noch nicht eingerichtet")
        case .failed, .localNetworkDenied, nil: .init(level: .notice, word: "Nicht verbunden")
        }
    }

    /// Ausführlich für die Karte „Verbindung“.
    static func connection(_ link: LinkState?, developer: Bool) -> Self {
        switch link {
        case .connected(let device):
            .init(level: .good, word: "Verbunden", rest: " mit \(device.info.deviceName)"
                  + (developer ? " · Firmware \(device.info.firmwareVersion), \(device.endpoint.display)" : ""))
        case .mock: .init(level: .neutral, word: "Simuliert", rest: " · keine echten Werte")
        case .searching, nil: .init(level: .neutral, word: "Suche das Gerät …")
        case .choose: .init(level: .notice, word: "Einrichtung offen", rest: " · wähle dein Herbs aus")
        case .needsPairing: .init(level: .notice, word: "Einrichtung offen", rest: " · die PIN fehlt noch")
        case .notSetUp: .init(level: .neutral, word: "Noch kein Gerät eingerichtet")
        case .failed(let message): .init(level: .notice, word: "Nicht verbunden", rest: " · \(message)")
        case .localNetworkDenied: .init(level: .notice, word: "Zugriff fehlt", rest: " · \(LocalNetworkRules.deniedText)")
        }
    }
}
