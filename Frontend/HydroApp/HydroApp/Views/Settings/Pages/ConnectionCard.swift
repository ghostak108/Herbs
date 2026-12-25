import SwiftUI

/// Karte „Verbindung“ auf „Dein Herbs“: Zustand, ein Knopf für den nächsten Schritt, Quelle und Adresse. Läuft auch ohne Geräteeinstellungen.
struct ConnectionCard: View {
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
        let searches = link?.state != .notSetUp && deviceSource == .device
        HerbsCard(ornament: false) {
            VStack(alignment: .leading, spacing: 14) {
                StatusHeader(title: "Verbindung", status: .connection(link?.state, developer: appMode == .developer))
                if ConnectionSettings.mockAllowed(appMode) {
                    picker("Quelle", DeviceSource.allCases, $deviceSource, title: { $0 == .mock ? "Simuliert" : "Echtes Gerät" })
                        .onChange(of: deviceSource) { link?.sourceChanged() }
                }
                if searches {
                    picker("Gerät finden", ConnectionMode.allCases, $connectionMode, title: \.title)
                        .onChange(of: connectionMode) { link?.connect() }
                    if connectionMode == .manual { addressField }
                }
                AdaptiveStack(spacing: 10) {
                    if searches { stepButton }
                    Button(setupDone ? "Einrichtung wiederholen" : "Einrichtung starten") { app.showSetup = true }
                        .buttonStyle(PillButtonStyle(kind: .soft, compact: true))
                }
                if searches, case .connected(let device) = link?.state, device.info.pairingRequired {
                    Button("Kopplung lösen", role: .destructive) { Task { await link?.unpair() } }
                        .foregroundStyle(HydroColors.alert).frame(minHeight: 44)
                }
                #if DEBUG
                if searches {
                    HerbsToggleRow(isOn: $debugDenied) { Text("Debug: „Lokales Netzwerk gesperrt“ simulieren") }
                        .onChange(of: debugDenied) { link?.connect() }
                }
                #endif
                VStack(alignment: .leading, spacing: 6) {
                    Text("Herbs funkt nur im 2,4-GHz-WLAN. Telefon oder Mac müssen im selben Netz sein.")
                    Text(deviceSource == .mock
                         ? "Die App läuft gegen ein simuliertes Gerät. „Echtes Gerät“ sucht den ESP32 im lokalen Netz."
                         : "Dein Zugang bleibt sicher auf diesem Gerät. Die PIN wird nicht gespeichert.")
                }
                .font(.footnote).foregroundStyle(HydroColors.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Immer genau ein Knopf an derselben Stelle, damit beim Suchen nichts verrutscht.
    @ViewBuilder private var stepButton: some View {
        Group {
            switch link?.state {
            case .choose, .needsPairing: Button("Einrichtung öffnen") { app.showSetup = true }
            case .failed, .localNetworkDenied: Button("Erneut versuchen") { link?.connect() }
            case .connected: Button("Neu suchen") { link?.connect() }
            default: Button("Neu suchen") {}.disabled(true)
            }
        }
        .buttonStyle(PillButtonStyle(kind: .soft, compact: true))
    }

    private var addressField: some View {
        TextField("IP-Adresse oder Name, z. B. 192.168.1.42", text: $manualHost)
            .herbsField()
            .accessibilityLabel("IP-Adresse oder Name")
            .autocorrectionDisabled()
            .onSubmit { link?.connect() }
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
            #endif
            .keyboardDoneButton()
    }

    /// Beschriftung über der Auswahl: Daneben würde sie bei großer Schrift abgeschnitten.
    private func picker<T: Hashable>(_ label: String, _ options: [T], _ selection: Binding<T>, title: @escaping (T) -> String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline).foregroundStyle(HydroColors.inkSecondary).accessibilityHidden(true)
            PillPicker(label: label, options: options, selection: selection, title: title)
        }
    }
}
