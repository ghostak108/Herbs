import SwiftUI

/// Einstellungen: kurze Hauptliste mit einer Unterseite je Punkt (N1). Geräteeinstellungen werden per `PUT /settings`
/// ins Gerät geschrieben, lokale Einstellungen (nur diese App) liegen in `@AppStorage`. Alles Geräteseitige wird erst mit
/// „Sichern“ übertragen; alle Unterseiten teilen sich einen Entwurf (`SettingsModel`) und die Leiste unten.
/// Aufbau der Liste: `SettingsMenu`; Inhalt der Seiten: `Views/Settings/Pages/`.
struct SettingsView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        SettingsContent(app: app)
    }
}

private struct SettingsContent: View {
    @Environment(AppState.self) private var app
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @State private var model: SettingsModel
    @AppStorage("deviceSource") private var deviceSource: DeviceSource = .mock
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    init(app: AppState) {
        _model = State(initialValue: SettingsModel(app: app))
    }

    var body: some View {
        SettingsHome()
            .environment(model)
            .onAppear { normalizeSource() }
            .onChange(of: appMode) { _, _ in normalizeSource() }
            .onChange(of: app.settings) { _, _ in model.syncFromApp() }
    }

    private func normalizeSource() {
        guard !ConnectionSettings.mockAllowed(appMode), deviceSource == .mock else { return }
        deviceSource = .device
        link?.sourceChanged()
    }
}

/// Hauptliste: eine Zeile je Unterseite mit Symbol und Kurzfassung rechts.
private struct SettingsHome: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @Environment(ConnectionManager.self) private var link: ConnectionManager?
    @Environment(NotificationCoordinator.self) private var notifications: NotificationCoordinator?
    @AppStorage("deviceSource") private var deviceSource: DeviceSource = .mock
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        let dosing = app.settings?.dosing ?? model.draft?.dosing
        let fertilizer = dosing.map(SettingsRules.fertilizerState)?.displayName
        let pages = SettingsMenu.items(mode: appMode, hasSettings: model.draft != nil, hasFertilizer: fertilizer != nil)
        let summary = summary(dosing: dosing, fertilizer: fertilizer)
        HerbsForm {
            if model.draft == nil {
                // Ohne Gerätedaten (erste Kopplung, Gerät nicht erreichbar) bleiben Verbindung und Ansicht erreichbar.
                Section {
                    Label("Sobald das Gerät antwortet, erscheinen hier die Geräteeinstellungen.", systemImage: "gearshape")
                        .foregroundStyle(.secondary)
                }
            }
            SettingsStatusSection()
            Section {
                ForEach(pages) { page in
                    NavigationLink {
                        SettingsPageDestination(page: page, model: model)
                    } label: {
                        SettingsMenuRow(page: page, summary: SettingsMenu.summary(page, summary))
                    }
                }
            }
        }
        .settingsPage("Einstellungen", model: model, fadeIn: false)
    }

    private func summary(dosing: DosingSettings?, fertilizer: String?) -> SettingsMenu.Summary {
        let draft = model.draft
        return SettingsMenu.Summary(
            connection: connectionSummary,
            deviceName: draft?.deviceName ?? "",
            fertilizerName: fertilizer,
            notificationsOn: notifications?.prefs.enabled ?? false,
            metricCount: SettingsMenu.dataMetrics(sensors: app.state?.sensorStatus).count,
            calibrated: (dosing?.stepsPerMl ?? 0) > 0,
            scheduleRows: (draft?.schedules.circulation.count ?? 0) + (draft?.schedules.dosing.count ?? 0),
            developer: appMode == .developer)
    }

    private var connectionSummary: String {
        if deviceSource == .mock { return "Simuliert" }
        switch link?.state {
        case .connected: return "Verbunden"
        case .searching: return "Suche …"
        case .needsPairing: return "Koppeln"
        case .mock: return "Simuliert"
        default: return "Nicht verbunden"
        }
    }
}

private struct SettingsMenuRow: View {
    let page: SettingsPage
    let summary: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        AdaptiveStack(spacing: 2) {
            // Bei den Barrierefreiheitsstufen ohne Symbol: Das Wort bekommt die ganze Breite statt mitten im Wort („Verbin-dung“) umzubrechen.
            if typeSize.isAccessibilitySize {
                // Bei größter Schrift: title3, bis zu zwei Zeilen (sonst bricht „Benachrichtigen“ mitten im Wort um).
                Text(page.title).font(.title3).foregroundStyle(HydroColors.ink).lineLimit(2).minimumScaleFactor(0.7)
            } else {
                Label {
                    Text(page.title).foregroundStyle(HydroColors.ink)
                } icon: {
                    Image(systemName: page.symbol).foregroundStyle(HydroColors.green)
                }
            }
            Spacer(minLength: 8)
            // Die Kurzfassung bricht bei den Barrierefreiheitsstufen um, statt mit „…“ abgeschnitten zu werden.
            // Bei größter Schrift kleiner (subheadline) und einzeilig; sonst unverändert.
            Text(summary).font(typeSize.isAccessibilitySize ? .subheadline : nil).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(typeSize.isAccessibilitySize ? 0.7 : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Zeilen bis etwa 28 pt (accessibility1): so passt „Benachrichtigen“ in eine Zeile und Titel wie Wert bleiben unter dem Seitentitel.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityElement(children: .combine)
    }
}
