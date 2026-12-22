import SwiftUI

/// Unterseite „Verbindung“: Quelle, Gerät finden, Koppeln. Läuft auch ohne Geräteeinstellungen.
struct ConnectionPage: View {
    @Environment(SettingsModel.self) private var model
    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @AppStorage("connectionMode") private var connectionMode: ConnectionMode = .automatic
    @AppStorage("manualHost") private var manualHost = ""
    #if DEBUG
    @AppStorage("debugLocalNetworkDenied") private var debugDenied = false
    #endif
    @AppStorage(DeviceSource.storageKey) private var deviceSource = DeviceSource.preset
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard
    @AppStorage(SetupRules.doneKey) private var setupDone = false

    var body: some View {
        HerbsForm {
            connectionSection
        }
        .keyboardDoneButton()
        .settingsPage(SettingsPage.connection.title, model: model)
    }

    private var connectionSection: some View {
        Section {
            if ConnectionSettings.mockAllowed(appMode) {
                Picker("Quelle", selection: $deviceSource) {
                    ForEach(DeviceSource.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: deviceSource) { link?.sourceChanged() }
            }

            if link?.state == .notSetUp {
                Label("Noch kein Gerät eingerichtet.", systemImage: "leaf").font(.callout)
            } else if deviceSource == .device {
                Picker("Gerät finden", selection: $connectionMode) {
                    ForEach(ConnectionMode.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: connectionMode) { link?.connect() }
                if connectionMode == .manual {
                    TextField("IP-Adresse oder Name, z. B. 192.168.1.42", text: $manualHost)
                        .autocorrectionDisabled()
                        .onSubmit { link?.connect() }
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        #endif
                }
                #if DEBUG
                Toggle("Debug: „Lokales Netzwerk gesperrt“ simulieren", isOn: $debugDenied)
                    .onChange(of: debugDenied) { link?.connect() }
                #endif
                linkStatus
            }
            Button(setupDone ? "Einrichtung wiederholen" : "Einrichtung starten") { app.showSetup = true }
            Label("Herbs funkt nur im 2,4-GHz-WLAN. Telefon oder Mac müssen im selben Netz sein.", systemImage: "wifi")
                .font(.callout).foregroundStyle(.secondary)
        } header: {
            HerbsSectionTitle("Dein Herbs-Gerät")
        } footer: {
            Text(deviceSource == .mock
                 ? "Die App läuft gegen ein simuliertes Gerät. „Echtes Gerät“ sucht den ESP32 im lokalen Netz."
                 : "Der Zugang zu deinem Herbs liegt im Schlüsselbund. Die PIN wird nur zum Koppeln gesendet und nicht gespeichert.")
        }
    }

    @ViewBuilder
    private var linkStatus: some View {
        if let link {
            switch link.state {
            case .mock, .notSetUp:
                EmptyView()
            case .searching:
                HStack { ProgressView().controlSize(.small); Text("Suche das Gerät …") }
            case .choose, .needsPairing:
                Label("Dein Herbs wartet auf die Einrichtung (Auswahl oder PIN).", systemImage: "lock")
                    .font(.callout)
                Button("Einrichtung öffnen") { app.showSetup = true }
            case .connected(let device):
                Label("Verbunden mit \(device.info.deviceName) (Firmware \(device.info.firmwareVersion), \(device.endpoint.display))",
                      systemImage: "checkmark.circle")
                    .font(.callout)
                Button("Neu suchen") { link.connect() }
                if device.info.pairingRequired {
                    Button("Kopplung lösen", role: .destructive) { Task { await link.unpair() } }
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.orange)
                Button("Erneut versuchen") { link.connect() }
            case .localNetworkDenied:
                Label("Zugriff auf das lokale Netzwerk ist gesperrt. Erlaube ihn in den iOS-Einstellungen oder trage die Adresse deines Herbs manuell ein.",
                      systemImage: "network.slash")
                    .font(.callout).foregroundStyle(.orange)
                Button("Erneut versuchen") { link.connect() }
            }
        }
    }
}
