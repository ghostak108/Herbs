import SwiftUI

/// Leerzustand ohne Gerätedaten: sagt, woran es liegt (Suche, Kopplung, Fehler), und bietet die nächsten Schritte an.
struct NoConnectionView: View {
    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @Environment(\.openURL) private var openURL
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text(message)
        } actions: {
            switch state {
            case .localNetworkDenied:
                deniedActions
            case .notSetUp:
                Button { app.showSetup = true } label: { Text("Einrichtung starten").foregroundStyle(HydroColors.onAccent) }
                    .buttonStyle(.borderedProminent)
            default:
                if let link, link.state != .mock {
                    Button { link.connect() } label: { Text("Erneut suchen").foregroundStyle(HydroColors.onAccent) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Verbindung einstellen") { app.selection = .settings }
                    .buttonStyle(.bordered)
            }
        }
    }

    /// Verweigerung respektieren und eine Alternative bieten (App Review 5.1.1(iv)): iOS-Einstellungen oder Adresse von Hand.
    @ViewBuilder
    private var deniedActions: some View {
        #if os(iOS)
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: { Text("Einstellungen öffnen").foregroundStyle(HydroColors.onAccent) }
            .buttonStyle(.borderedProminent)
        #else
        Button {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { openURL(url) }
        } label: { Text("Einstellungen öffnen").foregroundStyle(HydroColors.onAccent) }
            .buttonStyle(.borderedProminent)
        #endif
        Button("Adresse selbst eintragen") {
            link?.preferManualAddress()
            app.selection = .settings
        }
        .buttonStyle(.bordered)
    }

    private var state: LinkState? { link?.state }
    /// Verbunden, aber noch nie ein lesbarer Zustand: „antwortet nicht“ wäre falsch.
    private var isFaulty: Bool { app.connection == .faulty }

    private var title: String {
        switch state {
        case .notSetUp: "Noch kein Gerät eingerichtet"
        case .searching: "Suche das Gerät …"
        case .needsPairing: "Kopplung nötig"
        case .choose: "Gerät auswählen"
        case .failed: "Gerät nicht gefunden"
        case .localNetworkDenied: "Lokales Netzwerk gesperrt"
        default: isFaulty ? "Werte nicht lesbar" : app.lastError == nil ? "Verbinde mit Gerät …" : "Keine Verbindung"
        }
    }

    private var symbol: String {
        switch state {
        case .notSetUp: "leaf"
        case .searching: "antenna.radiowaves.left.and.right"
        case .needsPairing: "lock.shield"
        case .choose: "list.bullet"
        case .failed: "wifi.exclamationmark"
        case .localNetworkDenied: "network.slash"
        default: isFaulty ? "exclamationmark.triangle" : app.lastError == nil ? "antenna.radiowaves.left.and.right" : "wifi.slash"
        }
    }

    private var message: String {
        switch state {
        case .notSetUp:
            "Die Einrichtung findet dein Herbs im WLAN und verbindet es mit der App. Danach siehst du hier seine Werte."
        case .searching:
            "Die App sucht das Hydroponik-Gerät im lokalen Netz."
        case .needsPairing:
            "Das Gerät wurde gefunden. Gib in den Einstellungen die PIN ein, um es zu koppeln."
        case .choose:
            "Es wurden mehrere Geräte gefunden. Wähle in den Einstellungen das richtige aus."
        case .failed(let text):
            text
        case .localNetworkDenied:
            "Dein Herbs liegt in deinem WLAN. Damit die App es dort finden kann, braucht sie die Erlaubnis „Lokales Netzwerk“. Erlaube sie in den Einstellungen, oder trage die Adresse deines Herbs selbst ein. Mit der Erlaubnis verbindet sich die App von allein."
        default:
            isFaulty
                ? "Dein Herbs ist erreichbar, schickt aber keine lesbaren Werte. Die App fragt weiter nach. Bleibt das so, starte es neu und sieh nach, ob es ein Update gibt."
                    + (appMode == .developer ? "\n\n" + (app.lastError?.germanMessage ?? "") : "")
                : app.lastError == nil
                ? "Der erste Zustand wird geladen."
                : "Das Gerät antwortet nicht. Es wird weiter versucht. Prüfe, ob es eingeschaltet und im selben 2,4-GHz-WLAN ist."
        }
    }
}
