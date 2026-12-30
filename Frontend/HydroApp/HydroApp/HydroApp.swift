import SwiftUI

@main struct HydroApp: App {
    @State private var appState: AppState
    @State private var link: ConnectionManager
    @State private var notifications = NotificationCoordinator(center: LocalNotificationCenter(), defaults: AppDefaults.store)
    @State private var herbs = HerbStore(defaults: AppDefaults.store)
    #if os(iOS)
    @State private var widget: WidgetSync
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AppLog.note(.start, "App gestartet")
        #if os(iOS)
        HerbsNavigationBar.apply()
        #endif
        // Startet ohne Gerät; `ConnectionManager.start()` entscheidet über echtes oder simuliertes Gerät.
        let state = AppState(client: OfflineDeviceClient())
        #if DEBUG
        if let tab = UITestMode.tab { state.selection = tab }
        #endif
        _appState = State(initialValue: state)
        let link = ConnectionManager(app: state, defaults: AppDefaults.store)
        _link = State(initialValue: link)
        #if os(iOS)
        _widget = State(initialValue: WidgetSync(app: state, link: link))
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(link)
                .environment(notifications)
                .environment(herbs)
                .defaultAppStorage(AppDefaults.store)
                .task {
                    link.start()
                    appState.start()
                }
                // Prüft Benachrichtigungen, fragt aber nie nach Erlaubnis (nur der Schalter in den Einstellungen).
                .task { await notifications.run(app: appState, link: link) }
                .modifier(PauseReminderSync(notifications: notifications, app: appState))
                #if os(iOS)
                .modifier(WidgetSyncing(sync: widget, app: appState, link: link))
                .onOpenURL(perform: openFromWidget)
                #endif
                // Hintergrund: Live-Kanal beenden. Wieder aktiv: sofort neu verbinden (R1).
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .background:
                        AppLog.note(.start, "Hintergrund")
                        #if os(iOS)
                        widget.update(leaving: true)
                        widget.scheduleRefresh()
                        #endif
                        appState.suspend()
                    case .active:
                        AppLog.note(.start, "aktiv")
                        appState.resume()
                        link.retryWhenActive()
                    default: break
                    }
                }
                #if os(macOS)
                .frame(minWidth: 760, minHeight: 560)
                #endif
        }
        #if os(iOS)
        .backgroundTask(.appRefresh(WidgetSync.taskID)) { await widget.refreshInBackground() }
        #endif
        #if os(macOS)
        .defaultSize(width: 1080, height: 760)
        .windowResizability(.contentMinSize)
        // Ein Gerät, ein Fenster: Ein zweites würde die Verbindung ein zweites Mal starten.
        .commands { CommandGroup(replacing: .newItem) {} }
        #endif
    }

    #if os(iOS)
    private func openFromWidget(_ url: URL) {
        guard let link = WidgetLink(url) else { return }
        let mode = AppMode(rawValue: AppDefaults.store.string(forKey: AppMode.storageKey) ?? "") ?? .standard
        appState.selection = link.section(for: mode)
        appState.homeJump = HomeJump(toValues: link == .values, at: .now)
    }
    #endif
}
