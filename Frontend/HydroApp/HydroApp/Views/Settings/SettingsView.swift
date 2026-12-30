import SwiftUI

/// Einstellungen (C63): Karte mit der Pflanze und dem Gerät, darunter eine kurze Liste mit einer Unterseite je Punkt.
/// Geräteeinstellungen werden per `PUT /settings` ins Gerät geschrieben, lokale Einstellungen (nur diese App) liegen in `@AppStorage`.
/// Alles Geräteseitige wird erst mit „Sichern“ übertragen; alle Unterseiten teilen sich einen Entwurf (`SettingsModel`) und die Leiste unten.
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
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    init(app: AppState) {
        _model = State(initialValue: SettingsModel(app: app))
    }

    var body: some View {
        SettingsHome()
            .environment(model)
            .onChange(of: appMode) { _, _ in link?.modeChanged() }
            .onChange(of: app.settings) { _, _ in model.syncFromApp() }
            .onChange(of: app.deviceEpoch) { _, _ in model.syncFromApp() }
    }
}

private struct SettingsHome: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @Environment(NotificationCoordinator.self) private var notifications: NotificationCoordinator?
    @Environment(HerbStore.self) private var herbs
    @AppStorage(AppMode.storageKey) private var appMode: AppMode = .standard

    var body: some View {
        let summary = summary
        SettingsCards(intro: "Dein Herbs und diese App.") {
            NavigationLink {
                SettingsPageDestination(page: .device, model: model)
            } label: {
                SettingsHeroCard()
            }
            .buttonStyle(.plain)
            RowCard(items: SettingsMenu.items(mode: appMode, hasSettings: model.draft != nil)) { page in
                NavigationLink {
                    SettingsPageDestination(page: page, model: model)
                } label: {
                    CardRow(title: page.title, symbol: page.symbol, value: SettingsMenu.summary(page, summary))
                }
                .buttonStyle(.plain)
            }
            // Ohne Gerätedaten (erste Kopplung, Gerät nicht erreichbar) fehlen Zeilen: sagen, warum.
            if model.draft == nil { SettingsFootnote("Sobald das Gerät antwortet, erscheinen hier die Geräteeinstellungen.") }
        }
        .settingsPage("Einstellungen", model: model, fadeIn: false)
    }

    private var summary: SettingsMenu.Summary {
        let draft = model.draft
        return SettingsMenu.Summary(
            notificationsOn: notifications?.prefs.enabled ?? false,
            calibrated: ((app.settings?.dosing ?? draft?.dosing)?.stepsPerMl ?? 0) > 0,
            scheduleRows: (draft?.schedules.circulation.count ?? 0) + (draft?.schedules.dosing.count ?? 0),
            herbs: herbs.herbs.count)
    }
}

/// Pflanze der Startseite in derselben Stimmung, Name, Verbindung und Dünger. Eigene Ansicht, weil sie am Live-Zustand hängt.
private struct SettingsHeroCard: View {
    @Environment(AppState.self) private var app
    @Environment(SettingsModel.self) private var model
    @Environment(ConnectionManager.self) private var link: ConnectionManager?

    var body: some View {
        let name = model.draft?.deviceName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fertilizer = (app.settings?.dosing ?? model.draft?.dosing).map(SettingsRules.fertilizerState)?.displayName
        HeroCard(mood: app.homeSummary?.mood ?? .unknown, height: 150) {
            VStack(alignment: .leading, spacing: 12) {
                StatusHeader(title: name.isEmpty ? SettingsPage.device.title : name,
                             status: .device(link?.state, data: app.dataStatus, fertilizer: fertilizer))
                HStack(spacing: 8) {
                    Text(fertilizer == nil ? "Name und Verbindung" : "Name, Verbindung, Dünger")
                        .font(.hydroLabel).foregroundStyle(HydroColors.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    CardChevron()
                }
                .frame(minHeight: 44)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
