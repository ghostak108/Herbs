import SwiftUI

/// Leerzustand ohne Gerätedaten: sagt, woran es liegt (Suche, Kopplung, Fehler), und bietet die nächsten Schritte an.
struct NoConnectionView: View {
    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            if let link, case .device = deviceSource(link) {
                Button("Erneut suchen") { link.connect() }
                    .buttonStyle(.borderedProminent)
            }
            Button("Verbindung einstellen") { app.selection = .settings }
                .buttonStyle(.bordered)
        }
    }

    private func deviceSource(_ link: ConnectionManager) -> DeviceSource {
        if case .mock = link.state { .mock } else { .device }
    }

    private var state: LinkState? { link?.state }

    private var title: String {
        switch state {
        case .searching: "Suche das Gerät …"
        case .needsPairing: "Kopplung nötig"
        case .choose: "Gerät auswählen"
        case .failed: "Gerät nicht gefunden"
        default: app.lastError == nil ? "Verbinde mit Gerät …" : "Keine Verbindung"
        }
    }

    private var symbol: String {
        switch state {
        case .searching: "antenna.radiowaves.left.and.right"
        case .needsPairing: "lock.shield"
        case .choose: "list.bullet"
        case .failed: "wifi.exclamationmark"
        default: app.lastError == nil ? "antenna.radiowaves.left.and.right" : "wifi.slash"
        }
    }

    private var message: String {
        switch state {
        case .searching:
            "Die App sucht das Hydroponik-Gerät im lokalen Netz."
        case .needsPairing:
            "Das Gerät wurde gefunden. Gib in den Einstellungen die PIN ein, um es zu koppeln."
        case .choose:
            "Es wurden mehrere Geräte gefunden. Wähle in den Einstellungen das richtige aus."
        case .failed(let text):
            text
        default:
            app.lastError == nil
                ? "Der erste Zustand wird geladen."
                : "Das Gerät antwortet nicht. Es wird weiter versucht. Prüfe, ob es eingeschaltet und im selben 2,4-GHz-WLAN ist."
        }
    }
}
