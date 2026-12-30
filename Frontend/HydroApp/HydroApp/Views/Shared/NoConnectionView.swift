import SwiftUI

/// Leerzustand ohne Gerätedaten: sagt, woran es liegt (Suche, Kopplung, Fehler), und bietet die nächsten Schritte an.
/// Dieselbe Bühne wie auf Start, nur grau und still (C55): gleiche App, gerade kein Kontakt.
struct NoConnectionView: View {
    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @Environment(LaunchRise.self) private var rise: LaunchRise?
    @Environment(\.openURL) private var openURL
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var helpTopic: HelpTopic?
    /// Letzter Fehlertext: Sein Platz bleibt frei, während erneut gesucht wird.
    @State private var lastFailure: String?

    enum Place {
        /// Start: Die Bühne läuft bis unter die Statusleiste.
        case stage
        /// Eigene Seite mit Titel.
        case page
        /// Innerhalb einer vorhandenen ScrollView.
        case inline
    }
    var place = Place.page

    var body: some View {
        Group {
            switch place {
            case .stage:
                GeometryReader { geo in
                    let top = geo.safeAreaInsets.top, large = typeSize.isAccessibilitySize
                    ScrollView {
                        VStack(spacing: 0) {
                            PlantHero(mood: .unknown, topInset: top, calm: true, rise: rise)
                                .frame(minHeight: top + (large ? 120 : 200), maxHeight: large ? top + 120 : .infinity)
                            information.padding(.horizontal, 24).padding(.bottom, 24).layoutPriority(1)
                        }
                        .frame(minHeight: geo.size.height + top, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .ignoresSafeArea(.container, edges: .top)
                }
            case .page:
                ScrollView { card.padding() }.scrollBounceBehavior(.basedOnSize)
            case .inline:
                card
            }
        }
        .helpSheet($helpTopic)
        .onChange(of: state, initial: true) { _, new in if case .failed(let text) = new { lastFailure = text } }
    }

    private var card: some View {
        VStack(spacing: 0) {
            PlantHero(mood: .unknown, covered: true, ground: HydroColors.card).frame(height: typeSize.isAccessibilitySize ? 120 : 200)
            information.padding(18)
        }
        .background(HydroColors.card)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private var information: some View {
        VStack(spacing: 10) {
            Text(title).font(.herbsHero).foregroundStyle(HydroColors.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                .accessibilityAddTraits(.isHeader)
            ZStack(alignment: .top) {
                // „Erneut suchen“ tauscht nur den Satz: Der längste gibt die Höhe vor, sonst rutschten Pflanze und Knöpfe.
                ForEach(reserved, id: \.self) { Text($0).hidden().accessibilityHidden(true) }
                Text(message)
            }
                .font(.hydroBody).foregroundStyle(HydroColors.inkSecondary)
                .dynamicTypeSize(...DynamicTypeSize.accessibility3)     // nie größer als der Titel (C63)
            VStack(spacing: 10) { actions }.padding(.top, 10)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity)
    }

    /// Nebenknopf: auf der Karte leise getönt, auf Papier weiß.
    private var quiet: PillButtonStyle.Kind { place == .stage ? .secondary : .soft }

    @ViewBuilder private var actions: some View {
        switch state {
        case .localNetworkDenied:
            // Eine feste Adresse hilft hier nicht: iOS sperrt jede Verbindung ins WLAN. Der Rest der App bleibt benutzbar.
            Button("Systemeinstellungen öffnen", action: openURL.systemSettings).buttonStyle(PillButtonStyle())
            Button("Erneut versuchen") { link?.connect() }.buttonStyle(PillButtonStyle(kind: quiet))
        case .notSetUp:
            Button("Einrichtung starten") { app.showSetup = true }.buttonStyle(PillButtonStyle())
        case .needsPairing, .choose:
            // PIN und Auswahl gibt es nur in der Einrichtung (C63).
            Button("Einrichtung öffnen") { app.showSetup = true }.buttonStyle(PillButtonStyle())
            Button("Erneut suchen") { link?.connect() }.buttonStyle(PillButtonStyle(kind: quiet))
        default:
            if let link, link.state != .mock {
                // Während der Suche derselbe Knopf, nur gesperrt: Der Platz bleibt, und nichts drängt zum Tippen.
                let searching = link.state == .searching
                Button { link.connect() } label: {
                    HStack(spacing: 10) {
                        if searching { ProgressView().tint(HydroColors.onAccent) }
                        Text(searching ? "Suche läuft …" : "Erneut suchen")
                    }
                }
                .buttonStyle(PillButtonStyle()).disabled(searching)
            }
            HStack(spacing: 10) {
                Button("Verbindung einstellen") { app.selection = .settings }.buttonStyle(PillButtonStyle(kind: quiet))
                Button { helpTopic = .offline } label: { Image(systemName: "questionmark") }
                    .buttonStyle(PillButtonStyle(kind: quiet, round: true))
                    .accessibilityLabel("Was tun?")
            }
        }
    }

    private var state: LinkState? { link?.state }

    private var reserved: [String] {
        switch state {
        case .searching, .failed: Array(Set([ConnectionManager.notFoundText, lastFailure ?? ""]))
        // „Verbinde …“ wird zu „Keine Verbindung“: Ohne den Platz rutschte die hängende Pflanze nach oben (C80).
        default: isFaulty ? [] : [Self.offlineText]
        }
    }

    private static let offlineText = "Dein Herbs antwortet nicht. Die App versucht es weiter. Prüfe, ob es eingeschaltet und im selben 2,4-GHz-WLAN ist."

    /// Verbunden, aber noch nie ein lesbarer Zustand: „antwortet nicht“ wäre falsch.
    private var isFaulty: Bool { app.connection == .faulty }

    private var title: String {
        switch state {
        case .notSetUp: "Noch kein Herbs eingerichtet"
        case .searching: "Suche dein Herbs …"
        case .needsPairing: "Kopplung nötig"
        case .choose: "Herbs auswählen"
        case .failed: "Herbs nicht gefunden"
        case .localNetworkDenied: "Lokales Netzwerk gesperrt"
        default: isFaulty ? "Werte nicht lesbar" : app.lastError == nil ? "Verbinde mit Herbs …" : "Keine Verbindung"
        }
    }

    private var message: String {
        switch state {
        case .notSetUp:
            "Die Einrichtung findet dein Herbs im WLAN und verbindet es mit der App. Danach siehst du hier seine Werte."
        case .searching:
            "Die App sucht dein Herbs in deinem WLAN."
        case .needsPairing:
            "Dein Herbs wurde gefunden. Gib in der Einrichtung die PIN ein."
        case .choose:
            "Es wurden mehrere Herbs gefunden. Wähle deins in der Einrichtung aus."
        case .failed(let text):
            text
        case .localNetworkDenied:
            LocalNetworkRules.deniedText
        default:
            isFaulty
                ? "Dein Herbs ist erreichbar, schickt aber keine lesbaren Werte. Die App fragt weiter nach. Bleibt das so, starte es neu und sieh nach, ob es ein Update gibt."
                    + (appMode == .developer ? "\n\n" + (app.lastError?.technicalMessage ?? "") : "")
                : app.lastError == nil
                ? "Die ersten Werte werden geladen."
                : Self.offlineText
        }
    }
}
